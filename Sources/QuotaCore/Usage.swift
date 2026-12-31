import Foundation

public struct QuotaWindow: Sendable, Equatable {
    public let remaining: Double
    public let reset: Date?
    public init(remaining: Double, reset: Date?) {
        self.remaining = min(100, max(0, remaining))
        self.reset = reset
    }
}

public struct OtherQuota: Sendable {
    public let label: String
    public let window: QuotaWindow?
    public let detail: String
}

public struct Usage: Sendable {
    public let other: [OtherQuota]
    public let plan: String?
    public let resetCredits: Int?
    public let session: QuotaWindow?
    public let weekly: QuotaWindow?
    public let blocked: Bool

    public init(session: QuotaWindow?, weekly: QuotaWindow?, blocked: Bool = false, other: [OtherQuota] = [], plan: String? = nil, resetCredits: Int? = nil) {
        self.other = other
        self.plan = plan
        self.resetCredits = resetCredits
        self.session = session
        self.weekly = weekly
        self.blocked = blocked
    }

    static func creditCount(in json: Object) -> Int? {
        let raw = json["resetCredits"] ?? json["rateLimitResetCredits"] ?? json["rate_limit_reset_credits"] ?? json["reset_credits"]
        let object = raw as? Object
        return validCreditCount(object?["availableCount"] ?? object?["available_count"] ?? raw)
    }

    static func validCreditCount(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let count = Int(exactly: number), count >= 0 else { return nil }
        return count
    }

    static func parse(_ data: Data, now: Date = Date()) throws -> Usage {
        typealias Object = [String: Any]
        guard let json = try JSONSerialization.jsonObject(with: data) as? Object,
              let limits = (json["rate_limit"] ?? json["rate_limits"]
                 ?? (json["rate_limits_by_limit_id"] as? Object)?["codex"]) as? Object
        else { throw Issue.format }
        func number(_ value: Any?) -> Double? {
            if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
            if let s = value as? String, let n = Double(s), n.isFinite { return n }
            return nil
        }
        var session: QuotaWindow?
        var weekly: QuotaWindow?
        for key in ["primary", "secondary"] {
            guard let raw = (limits[key + "_window"] ?? limits[key]) as? Object,
                  let used = number(raw["used_percent"] ?? raw["percent_used"]) else { continue }
            let timestamp = raw["reset_at"] ?? raw["resets_at"] ?? raw["resetAt"]
            var reset: Date?
            if let epoch = number(timestamp), epoch > 0 {
                reset = Date(timeIntervalSince1970: epoch > 1e11 ? epoch / 1000 : epoch)
            } else if let iso = timestamp as? String {
                reset = try? Date(iso, strategy: .iso8601)
            }
            if reset == nil, let seconds = number(raw["reset_after_seconds"]), seconds > 0 {
                reset = now.addingTimeInterval(seconds)
            }
            let window = QuotaWindow(remaining: 100 - used, reset: reset)
            switch number(raw["limit_window_seconds"]) {
            case 18000: session = window
            case 604800: weekly = window
            case nil: if key == "primary" { session = window } else { weekly = window }
            default: continue
            }
        }
        guard session != nil || weekly != nil else { throw Issue.format }
        let blocked = limits["allowed"] as? Bool == false || limits["limit_reached"] as? Bool == true
        let resetCredits = Self.creditCount(in: json)
        return Usage(session: session, weekly: weekly, blocked: blocked, resetCredits: resetCredits)
    }
}

public enum Issue: Error, Sendable, Equatable {
    case reconnect, timeout, tool
    case antigravityMissing, antigravityAccount, antigravityUsage
    case login, tooOften, format, network, server(Int), needsServer, unavailable
    public var message: String {
        switch self {
        case .antigravityMissing: "Pasang Antigravity CLI untuk melihat kuota Gemini."
        case .antigravityAccount: "Gunakan akun Google yang sama di Antigravity CLI."
        case .antigravityUsage: "Kuota Antigravity belum terbaca. Coba agy usage --json."
        case .reconnect: "Login belum selesai atau kedaluwarsa. Masuk lagi."
        case .timeout: "Waktu koneksi habis. Coba lagi."
        case .tool: "Periksa Node.js, npm, dan koneksi internet."
        case .needsServer: "Pilih API 9Router untuk membaca kuota"
        case .unavailable: "Provider tidak melaporkan kuota"
        case .login: "Cek login di 9Router"
        case .tooOften: "Terlalu sering, coba lagi nanti"
        case .format: "Format kuota tidak dikenal"
        case .network: "Koneksi gagal"
        case .server(let code): "Respons HTTP \(code)"
        }
    }
}

public struct Reading: Identifiable, Sendable {
    public let account: Account
    public var id: String { account.id }
    public let result: Result<Usage, Issue>
    public init(account: Account, result: Result<Usage, Issue>) {
        self.account = account
        self.result = result
    }
    public var usage: Usage? { try? result.get() }
    public var issue: Issue? {
        if case .failure(let error) = result { return error }
        return nil
    }
    public func ready(at date: Date) -> Bool {
        guard let usage, !usage.blocked, (account.limitedUntil ?? .distantPast) <= date else { return false }
        let timed = [usage.session, usage.weekly].compactMap { $0 }
        if !timed.isEmpty { return timed.allSatisfy { $0.remaining > 0 } }
        return usage.other.contains { ($0.window?.remaining ?? 0) > 0 || $0.detail == "Tanpa batas" }
    }
}

public struct ResetSummary {
    public let accounts: Int
    public let checked: Int
    public let available: Int
    public var status: String {
        if checked == 0 { return "Belum terbaca" }
        if checked < accounts {
            return available > 0 ? "Minimal \(available) tersedia" : "Data belum lengkap"
        }
        return available > 0 ? "\(available) tersedia" : "Belum tersedia"
    }

    public init(_ rows: [Reading]) {
        let relevant = rows.filter { $0.account.providerName == "OpenAI" }
        let counts = relevant.compactMap { $0.usage?.resetCredits }
        accounts = relevant.count
        checked = counts.count
        available = counts.reduce(0) { sum, count in
            let (total, overflow) = sum.addingReportingOverflow(count)
            return overflow ? Int.max : total
        }
    }
}

public struct Summary {
    public let session: Double?
    public let weekly: Double?
    public let ready: Int
    public let errors: Int
    public init(_ rows: [Reading], now: Date = Date()) {
        func average(_ key: KeyPath<Usage, QuotaWindow?>) -> Double? {
            let values = rows.compactMap { $0.usage?[keyPath: key]?.remaining }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        session = average(\.session)
        weekly = average(\.weekly)
        ready = rows.filter { $0.ready(at: now) }.count
        errors = rows.filter { $0.issue != nil && $0.issue != .unavailable && $0.issue != .needsServer }.count
    }
}
