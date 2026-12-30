import SwiftUI
import QuotaCore
import ServiceManagement

@MainActor
final class Model: ObservableObject {
    @Published var server = UserDefaults.standard.string(forKey: "server").flatMap { try? Server($0) }
    @Published var editing = false { didSet { resizePanel?() } }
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

    func tick(open: Bool) {
        let date = Date()
        if open { now = date }
        guard !editing, !connecting else { return }
        let elapsed = date.timeIntervalSince(lastAttempt ?? .distantPast)
        if elapsed >= Double(interval * 60) || (elapsed >= 30 && (nextReset ?? .distantFuture) <= date) {
            refresh()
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
                server = candidate
                UserDefaults.standard.set(candidate?.base.absoluteString, forKey: "server")
                rows = result
                updated = Date()
                lastAttempt = updated
                now = Date()
                error = nil
                editing = false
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
                if let server { rows = try await server.fetch() }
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
