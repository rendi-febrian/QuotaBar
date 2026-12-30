import SwiftUI
import QuotaCore
import ServiceManagement

@MainActor
final class Model: ObservableObject {
    @Published var server = UserDefaults.standard.string(forKey: "server").flatMap { try? Server($0) }
    @Published var direct = UserDefaults.standard.object(forKey: "direct") as? Bool
        ?? (UserDefaults.standard.string(forKey: "server") == nil && !Direct.hasRouter)
    init(previewProfiles: [Profile]? = nil) {
        profiles = previewProfiles ?? (try? JSONDecoder().decode([Profile].self,
            from: UserDefaults.standard.data(forKey: "profiles") ?? Data())) ?? []
    }

    @Published var identities: [UUID: ProfileIdentity] = [:]
    @Published var profiles: [Profile] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles") }
    }
    @Published var directMessage: String?
    private var loginTask: Task<Void, Never>?
    var canCancel: Bool { loginTask != nil }
    enum Page { case dashboard, settings, connection, connectionFromSettings }
    @Published var page = Page.dashboard { didSet { resizePanel?() } }
    @Published var connecting = false
    @Published var connectionError: String?
    @Published var rows: [Reading] = []
    @Published var updated: Date?
    @Published var loading = false
    @Published var error: String?
    @Published var loginMessage: String?
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var now = Date()
    @Published var masked = UserDefaults.standard.bool(forKey: "masked") {
        didSet { UserDefaults.standard.set(masked, forKey: "masked") }
    }
    @Published var interval = UserDefaults.standard.integer(forKey: "minutes") == 0
        ? 5 : UserDefaults.standard.integer(forKey: "minutes") {
        didSet { UserDefaults.standard.set(interval, forKey: "minutes") }
    }
    @Published var metric = UserDefaults.standard.string(forKey: "metric") ?? "session" {
        didSet {
            UserDefaults.standard.set(metric, forKey: "metric")
            updateBar?()
        }
    }

    var resizePanel: (() -> Void)?
    var updateBar: (() -> Void)?
    var summary: Summary { Summary(rows, now: now) }
    private var lastAttempt: Date?
    private var nextReset: Date? {
        guard let updated else { return nil }
        return rows.flatMap { row -> [Date?] in
            [row.usage?.session?.reset, row.usage?.weekly?.reset] + (row.usage?.other.map { $0.window?.reset } ?? [])
        }
            .compactMap { $0 }.filter { $0 > updated }.min()
    }

    func loadIdentities() async {
        let snapshot = profiles
        let info = await Direct.identities(for: snapshot, readings: direct ? rows : [])
        guard !Task.isCancelled, profiles == snapshot else { return }
        for (id, value) in info where value.maskedEmail != nil {
            identities[id] = value
        }
    }

    func tick(open: Bool) {
        let date = Date()
        if open { now = date }
        guard page == .dashboard, !connecting else { return }
        let elapsed = date.timeIntervalSince(lastAttempt ?? .distantPast)
        if elapsed >= Double(interval * 60) || (elapsed >= 30 && (nextReset ?? .distantFuture) <= date) {
            refresh()
        }
    }

    private func useDirect() {
        direct = true
        UserDefaults.standard.set(true, forKey: "direct")
        error = nil
        updated = Date()
        lastAttempt = updated
        now = Date()
    }

    func selectDirect() {
        guard !loading, !connecting else { return }
        if !direct { rows = [] }
        useDirect()
        page = .dashboard
        updateBar?()
        refresh()
    }

    func signIn(_ provider: Provider, existing: Profile? = nil) {
        guard !connecting, !loading else { return }
        let profile = existing ?? Profile(provider)
        connecting = true
        directMessage = "Menyiapkan \(provider.title). Lanjutkan login di browser."
        connectionError = nil
        loginTask = Task {
            defer {
                loginTask = nil
                connecting = false
                resizePanel?()
                updateBar?()
            }
            do {
                let row = try await Direct.signIn(profile)
                identities[profile.id] = nil
                if existing == nil { profiles.append(profile) }
                let prior = direct ? rows : await Direct.fetch(profiles.filter { $0 != profile })
                rows = profiles.compactMap { item in
                    item == profile ? row : prior.first { $0.id == item.key }
                }
                useDirect()
                await loadIdentities()
                directMessage = nil
                page = .dashboard
            } catch {
                if existing == nil { try? await Direct.remove(profile) }
                directMessage = Task.isCancelled ? nil : (error as? Issue ?? .network).message
            }
        }
        resizePanel?()
    }

    func cancelLogin() { loginTask?.cancel() }

    func disconnect(_ profile: Profile) {
        guard !connecting, !loading else { return }
        connecting = true
        directMessage = nil
        Task {
            defer {
                connecting = false
                resizePanel?()
                updateBar?()
            }
            do {
                try await Direct.remove(profile)
                profiles.removeAll { $0 == profile }
                identities[profile.id] = nil
                if direct { rows.removeAll { $0.id == profile.key } }
            } catch { directMessage = "Profil tidak bisa dihapus." }
        }
    }

    func configure(address: String?, password: String) {
        guard !loading, !connecting else { return }
        connecting = true
        connectionError = nil
        Task {
            defer {
                connecting = false
                resizePanel?()
            }
            do {
                let candidate = try address.map { try Server($0) }
                let result: [Reading]
                if let candidate { result = try await candidate.fetch(password: password) }
                else { result = try await Client.fetch() }
                direct = false
                directMessage = nil
                UserDefaults.standard.set(false, forKey: "direct")
                server = candidate
                UserDefaults.standard.set(candidate?.base.absoluteString, forKey: "server")
                rows = result
                updated = Date()
                lastAttempt = updated
                now = Date()
                error = nil
                page = .dashboard
                updateBar?()
            } catch let reason as ServerError {
                connectionError = reason == .login && !password.isEmpty
                    ? "Login gagal. Periksa sandi dashboard." : reason.message
            } catch { connectionError = "Database lokal tidak bisa dibaca." }
        }
    }

    func refresh() {
        guard !loading, !connecting else { return }
        lastAttempt = Date()
        loading = true
        Task {
            do {
                if direct {
                    rows = await Direct.fetch(profiles)
                    await loadIdentities()
                }
                else if let server { rows = try await server.fetch() }
                else { rows = try await Client.fetch() }
                updated = Date()
                error = nil
            } catch {
                switch error {
                case let reason as ServerError: self.error = reason.message
                case RouterError.unavailable: self.error = "Database 9Router belum bisa dibuka."
                case RouterError.busy: self.error = "Database 9Router sedang sibuk."
                default: self.error = "Data 9Router tidak bisa dibaca."
                }
            }
            now = Date()
            loading = false
            updateBar?()
        }
    }

    func toggleLogin() {
        Task {
            let service = SMAppService.mainApp
            do {
                if service.status == .enabled { try await service.unregister() }
                else if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                else { try service.register() }
                loginMessage = service.status == .requiresApproval ? "Izinkan QuotaBar di Login Items." : nil
            } catch { loginMessage = "Periksa izin di Login Items macOS." }
            login = service.status == .enabled
            resizePanel?()
        }
    }
}

func percent(_ value: Double?) -> String {
    guard let value else { return "–" }
    if value > 0 && value < 1 { return "<1%" }
    return "\(Int(value.rounded()))%"
}
