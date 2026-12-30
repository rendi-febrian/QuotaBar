import SwiftUI
import QuotaCore

struct ConnectionView: View {
    @ObservedObject var model: Model
    @State private var useAPI = true
    @State private var address = ""
    @State private var password = ""

    @State private var allowHTTP = false

    private var remoteHTTP: Bool {
        guard useAPI, let url = try? Server.endpoint(address) else { return false }
        return Server.isRemoteHTTP(url)
    }

    private var canConnect: Bool {
        !model.loading && !model.connecting && (!useAPI || !address.isEmpty) && (!remoteHTTP || allowHTTP)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Koneksi 9Router", systemImage: "network").font(.headline)
            Picker("Sumber", selection: $useAPI) {
                Text("Database lokal").tag(false)
                Text("API 9Router").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if useAPI {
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
            if let message = model.connectionError {
                Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.callout)
            }
            HStack {
                if model.connecting || model.loading {
                    ProgressView().controlSize(.small)
                    Text("Memeriksa koneksi…").font(.callout)
                }
                Spacer()
                Button("Batal") { model.editing = false }.keyboardShortcut(.cancelAction)
                Button("Hubungkan") { connect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConnect)
            }
        }
        .padding(20).frame(width: 428).disabled(model.connecting)
        .onAppear { address = model.server?.base.absoluteString ?? "http://127.0.0.1:20128" }
        .onChange(of: useAPI) { _, _ in
            password = ""
            allowHTTP = false
            model.connectionError = nil
            model.resizePanel?()
        }
    }

    private func connect() {
        guard canConnect else { return }
        model.configure(address: useAPI ? address : nil, password: password)
        password = ""
    }
}
