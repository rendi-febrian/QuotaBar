import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: Model
    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Button { model.page = .dashboard } label: {
                    Image(systemName: "chevron.left").frame(width: 22, height: 22)
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).help("Kembali")
                Text("Pengaturan").font(.system(size: 16, weight: .bold))
            }
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    model.connectionError = nil
                    model.page = .connectionFromSettings
                } label: {
                    HStack {
                        Label("Koneksi akun", systemImage: "person.2")
                        Spacer()
                        Text(model.direct ? "Langsung" : model.server?.base.host ?? "9Router lokal")
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
                HStack {
                    Label("Samarkan akun di dashboard", systemImage: "eye.slash")
                    Spacer()
                    Toggle("Samarkan akun di dashboard", isOn: $model.masked).labelsHidden()
                }
                HStack {
                    Label("Buka saat login", systemImage: "power")
                    Spacer()
                    Toggle("Buka saat login", isOn: Binding(get: { model.login }, set: { _ in model.toggleLogin() }))
                        .labelsHidden()
                }
                if let message = model.loginMessage {
                    Text(message).font(.callout).foregroundStyle(.orange)
                }
            }.toggleStyle(.switch).controlSize(.small).padding(14).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 7) {
                Text("Tampilan menu bar").fontWeight(.medium)
                Picker("Tampilan menu bar", selection: $model.metric) {
                    Text("Sisa 5 jam").tag("session")
                    Text("Sisa 7 hari").tag("weekly")
                    Text("Ikon saja").tag("icon")
                }.pickerStyle(.segmented).labelsHidden()
                Text("Perbarui setiap").fontWeight(.medium).padding(.top, 6)
                Picker("Perbarui setiap", selection: $model.interval) {
                    ForEach([1, 5, 10, 15, 30], id: \.self) { Text("\($0) mnt").tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Divider()
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("QuotaBar").fontWeight(.semibold)
                        let version = info["CFBundleShortVersionString"] as? String ?? "Dev"
                        Text("Versi \(version)").foregroundStyle(.secondary)
                    }
                    Text("Pemantau kuota AI di menu bar macOS")
                    Text(info["NSHumanReadableCopyright"] as? String ?? "© 2026 Rendi Febrian")
                        .foregroundStyle(.secondary)
                }.font(.callout)
                Spacer()
                Link("GitHub", destination: URL(string: "https://github.com/rendi-febrian/QuotaBar")!)
                    .font(.callout)
            }
            Button { NSApp.terminate(nil) } label: {
                Label("Keluar dari QuotaBar", systemImage: "power")
            }.keyboardShortcut("q").buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(18).frame(width: 428)
    }
}
