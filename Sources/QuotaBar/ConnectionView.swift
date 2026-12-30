import SwiftUI
import QuotaCore

struct ConnectionView: View {
    @ObservedObject var model: Model
    private enum Source { case direct, database, api }
    @State private var source: Source = .api
    @State private var removal: Profile?
    @AppStorage("hideConnectionNames") private var hideNames = false
    private var useAPI: Bool { source == .api }
    @State private var address = ""
    @State private var password = ""
    @State private var allowHTTP = false

    init(model: Model) {
        self.model = model
        _source = State(initialValue: model.direct || model.directMessage != nil ? .direct : .api)
        _address = State(initialValue: model.server?.base.absoluteString ?? "http://127.0.0.1:20128")
    }

    private var remoteHTTP: Bool {
        guard useAPI, let url = try? Server.endpoint(address) else { return false }
        return Server.isRemoteHTTP(url)
    }

    private var canConnect: Bool {
        !model.loading && !model.connecting && (!useAPI || !address.isEmpty) && (!remoteHTTP || allowHTTP)
    }

    private func back() {
        model.page = model.page == .connectionFromSettings ? .settings : .dashboard
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { back() } label: {
                    Image(systemName: "chevron.left").frame(width: 22, height: 22)
                }.buttonStyle(.plain).help("Kembali").keyboardShortcut(.cancelAction)
                Text("Koneksi akun").font(.system(size: 16, weight: .bold))
            }
            Picker("Sumber", selection: $source) {
                Text("Langsung").tag(Source.direct)
                Text("Database lokal").tag(Source.database)
                Text("API 9Router").tag(Source.api)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity).disabled(model.connecting)
            if source == .direct {
                directForm
            } else if useAPI {
                VStack(alignment: .leading, spacing: 8) {
                    Text("URL dashboard").fontWeight(.medium)
                    TextField("https://router.example.com", text: $address)
                        .textFieldStyle(.roundedBorder).onChange(of: address) { _, _ in
                            password = ""
                            allowHTTP = false
                            model.connectionError = nil
                            model.resizePanel?()
                        }
                    Button("Gunakan 9Router di Mac ini") { address = "http://127.0.0.1:20128" }
                        .buttonStyle(.link).font(.callout)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if remoteHTTP {
                        Label("HTTP tidak terenkripsi. Orang lain di jaringan bisa membaca sandi dan cookie sesi.", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Toggle("Izinkan HTTP untuk server ini", isOn: $allowHTTP)
                            .toggleStyle(.checkbox).padding(.bottom, 4)
                    }
                    SecureField("Sandi dashboard jika diperlukan", text: $password)
                        .textFieldStyle(.roundedBorder).onSubmit { connect() }
                    Text("Utamakan HTTPS. Sesi berakhir saat aplikasi ditutup atau sesi kedaluwarsa.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Membaca akun aktif dari database di Mac ini. Kuota langsung tersedia untuk OpenAI. Gunakan API 9Router untuk provider lain.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if source == .direct, let message = model.directMessage {
                HStack {
                    if model.connecting { ProgressView().controlSize(.small) }
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let message = model.connectionError {
                Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.callout)
            }
            if model.connecting || model.loading || source != .direct || (!model.direct && !model.profiles.isEmpty) {
                HStack {
                    if (model.connecting && !model.canCancel) || model.loading {
                        ProgressView().controlSize(.small)
                        Text("Memeriksa koneksi…").font(.callout)
                    }
                    Spacer()
                    if model.canCancel {
                        Button("Batalkan login") { model.cancelLogin() }
                    } else if source != .direct || !model.direct && !model.profiles.isEmpty {
                        Button(source == .direct ? "Tampilkan akun" : "Hubungkan") { connect() }
                            .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                            .disabled(!canConnect)
                    }
                }
            }
        }
        .padding(20).frame(width: 428).disabled(model.connecting && !model.canCancel)
        .task(id: source) {
            if source == .direct { await model.loadIdentities() }
        }
        .onChange(of: source) { _, _ in
            removal = nil
            password = ""
            allowHTTP = false
            model.connectionError = nil
            model.resizePanel?()
        }
    }

    @ViewBuilder private var directForm: some View {
        if !model.profiles.isEmpty {
            VStack(spacing: 8) {
                HStack {
                    Text("Akun terhubung").fontWeight(.semibold)
                    Text("\(model.profiles.count)").font(.caption.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.08), in: Capsule())
                    Spacer()
                    Button { hideNames.toggle() } label: {
                        Image(systemName: hideNames ? "eye.slash" : "eye").frame(width: 24, height: 20)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(hideNames ? "Tampilkan nama akun" : "Sembunyikan nama akun")
                        .accessibilityLabel(hideNames ? "Tampilkan nama akun" : "Sembunyikan nama akun")
                }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(model.profiles.enumerated()), id: \.element.id) { index, profile in
                            accountRow(profile, index: index)
                                .frame(height: 67)
                                .overlay(alignment: .bottom) {
                                    if index + 1 < model.profiles.count { Divider().padding(.leading, 54) }
                                }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(model.profiles.count) * 67, 201))
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                .disabled(model.loading || model.connecting)
            }
        }
        VStack(alignment: .leading, spacing: 9) {
            Text("Tambah akun").fontWeight(.semibold)
            HStack(spacing: 8) {
                ForEach(Provider.allCases, id: \.rawValue) { provider in
                    Button { model.signIn(provider) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: provider.symbol).foregroundStyle(provider.tint)
                            Text(provider.shortTitle).font(.system(size: 12, weight: .medium))
                            Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Masuk dengan " + provider.title)
                    .accessibilityLabel("Masuk dengan " + provider.title)
                    .disabled(!Direct.hasNode || model.loading || model.connecting)
                }
            }
            if !Direct.hasNode {
                Link("Pasang Node.js 22+ dan npm", destination: URL(string: "https://nodejs.org/en/download")!)
            }
            Text("Login lewat browser. Alat resmi diunduh via npm saat diperlukan. Gemini memakai Code Assist atau Antigravity CLI.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func accountRow(_ profile: Profile, index: Int) -> some View {
        let provider = profile.provider
        let identity = model.identities[profile.id]
        let reading = model.direct ? model.rows.first { $0.id == profile.key } : nil
        let plan = reading?.account.plan ?? ""
        let name = hideNames ? nil : identity?.displayName
        let title = name ?? "Akun \(index + 1)"
        let subtitle = identity?.maskedEmail ?? "Email belum tersedia"
        let initials = name?.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return HStack(spacing: 10) {
            ZStack {
                Circle().fill(provider.tint.opacity(0.13))
                if let initials {
                    Text(initials).font(.system(size: 12, weight: .semibold, design: .rounded))
                } else {
                    Image(systemName: provider.symbol)
                }
            }.foregroundStyle(provider.tint).frame(width: 34, height: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail).help(title)
                Text(verbatim: subtitle).font(.system(size: 11.5)).lineLimit(1)
                    .minimumScaleFactor(0.85).truncationMode(.middle).help(subtitle)
                HStack(spacing: 4) {
                    Text(provider.title)
                    if !plan.isEmpty {
                        Text("·")
                        Text(plan.capitalized)
                    }
                    if reading?.issue == .reconnect {
                        Text("·")
                        Text("Sesi berakhir").foregroundStyle(.orange)
                    }
                }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if removal == profile {
                VStack(alignment: .trailing, spacing: 5) {
                    Text("Hapus profil lokal?").font(.caption)
                    HStack(spacing: 4) {
                        Button("Batal") { removal = nil }
                        Button("Hapus", role: .destructive) {
                            removal = nil
                            model.disconnect(profile)
                        }
                    }.controlSize(.small)
                }
            } else {
                if reading?.issue == .reconnect {
                    Button("Masuk lagi") { model.signIn(provider, existing: profile) }
                        .controlSize(.small).disabled(!Direct.hasNode)
                        .help("Sesi tidak berlaku. Masuk lagi dengan akun ini.")
                } else if reading?.usage != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("Terhubung").foregroundStyle(.secondary)
                    }.font(.system(size: 11, weight: .medium)).fixedSize()
                } else if let issue = reading?.issue {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        .help(issue.message).accessibilityLabel(issue.message)
                }
                Button { removal = profile } label: {
                    Image(systemName: "trash").frame(width: 21, height: 24)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Hapus profil lokal").accessibilityLabel("Hapus profil " + title)
            }
        }.padding(.horizontal, 11)
    }

    private func connect() {
        guard canConnect else { return }
        if source == .direct { model.selectDirect(); return }
        model.configure(address: useAPI ? address : nil, password: password)
        password = ""
    }
}

private extension Provider {
    var shortTitle: String {
        switch self {
        case .openai: "OpenAI"
        case .gemini: "Gemini"
        case .claude: "Claude"
        }
    }
    var symbol: String {
        switch self {
        case .openai: "circle.hexagongrid.fill"
        case .gemini: "sparkle"
        case .claude: "sun.max.fill"
        }
    }
    var tint: Color {
        switch self {
        case .openai: .teal
        case .gemini: .blue
        case .claude: .orange
        }
    }
}
