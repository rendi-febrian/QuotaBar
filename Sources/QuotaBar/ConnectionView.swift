import SwiftUI
import QuotaCore

struct ConnectionView: View {
    @ObservedObject var model: Model
    private enum Source { case direct, database, api }
    @State private var source: Source = .api
    @State private var removal: Profile?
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
            }.pickerStyle(.segmented).labelsHidden().disabled(model.connecting)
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
            HStack {
                if (model.connecting && !model.canCancel) || model.loading {
                    ProgressView().controlSize(.small)
                    Text("Memeriksa koneksi…").font(.callout)
                }
                Spacer()
                if model.canCancel {
                    Button("Batalkan login") { model.cancelLogin() }
                } else {
                    Button("Kembali") { back() }
                    if source != .direct || !model.direct && !model.profiles.isEmpty {
                        Button(source == .direct ? "Tampilkan akun" : "Hubungkan") { connect() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(!canConnect)
                    }
                }
            }
        }
        .padding(20).frame(width: 428).disabled(model.connecting && !model.canCancel)
        .onChange(of: source) { _, _ in
            password = ""
            allowHTTP = false
            model.connectionError = nil
            model.resizePanel?()
        }
    }

    @ViewBuilder private var directForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tambah akun").fontWeight(.semibold)
            ForEach(Provider.allCases, id: \.rawValue) { provider in
                HStack {
                    Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
                    Text(provider.title)
                    Spacer()
                    Button("Masuk…") { model.signIn(provider) }
                        .disabled(!Direct.hasNode || model.loading || model.connecting)
                }.frame(height: 24)
            }
            if !Direct.hasNode {
                Link("Pasang Node.js 22+ dan npm", destination: URL(string: "https://nodejs.org/en/download")!)
            }
            Text("Masuk lewat browser. Saat pertama dipakai, QuotaBar dapat mengunduh alat resmi provider lewat npm. Gemini memerlukan akses Code Assist.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if !model.profiles.isEmpty {
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.profiles) { profile in
                        HStack {
                            if removal == profile {
                                Text("Hapus profil lokal?").font(.callout)
                                Spacer()
                                Button("Batal") { removal = nil }
                                Button("Hapus", role: .destructive) {
                                    removal = nil
                                    model.disconnect(profile)
                                }
                            } else {
                                let name = model.rows.first { $0.id == profile.key }?.account.name
                                Text(model.masked ? profile.label : name ?? profile.label)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button("Masuk lagi") { model.signIn(profile.provider, existing: profile) }
                                Button { removal = profile } label: { Image(systemName: "trash") }
                                    .help("Hapus profil lokal")
                            }
                        }.frame(height: 32).controlSize(.small)
                    }
                }
            }.frame(height: min(128, CGFloat(model.profiles.count * 32)))
                .disabled(model.loading || model.connecting)
        }
    }

    private func connect() {
        guard canConnect else { return }
        if source == .direct { model.selectDirect(); return }
        model.configure(address: useAPI ? address : nil, password: password)
        password = ""
    }
}
