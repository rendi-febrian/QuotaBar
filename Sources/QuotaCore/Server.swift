import Foundation

public enum ServerError: Error, Sendable, Equatable {
    case address, login, forbidden, throttled, invalid, network, http(Int)
    public var message: String {
        switch self {
        case .address: "Masukkan URL HTTP atau HTTPS tanpa kredensial, kueri, atau fragmen."
        case .login: "Masuk lewat Koneksi 9Router."
        case .forbidden: "Akses ditolak. Periksa izin dashboard."
        case .throttled: "Terlalu banyak permintaan. Coba lagi nanti."
        case .invalid: "Periksa URL utama dashboard 9Router."
        case .network: "Server 9Router tidak terjangkau."
        case .http(let status): "9Router merespons HTTP \(status)."
        }
    }
}

typealias Object = [String: Any]

public final class Server: Sendable {
    public let base: URL
    private let session: URLSession

    public static func endpoint(_ address: String) throws -> URL {
        guard var parts = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              (1...65535).contains(parts.port ?? 80)
        else { throw ServerError.address }
        parts.scheme = scheme
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path.hasSuffix("/dashboard") { parts.path.removeLast("/dashboard".count) }
        guard let url = parts.url else { throw ServerError.address }
        return url
    }

    public static func isRemoteHTTP(_ url: URL) -> Bool {
        url.scheme == "http" && !["localhost", "127.0.0.1", "[::1]", "::1"].contains(url.host?.lowercased() ?? "")
    }

    public init(_ address: String) throws {
        base = try Self.endpoint(address)
        // Isolated cookie jar for one router. No password or session is written to disk.
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 35
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    private func request(_ route: String, password: String? = nil) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent("api/" + route))
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let password {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["password": password])
        }
        let data: Data
        let reply: URLResponse
        do { (data, reply) = try await session.data(for: req) }
        catch { throw ServerError.network }
        guard let http = reply as? HTTPURLResponse else { throw ServerError.invalid }
        switch http.statusCode {
        case 200: return data
        case 401: throw ServerError.login
        case 403: throw ServerError.forbidden
        case 429: throw ServerError.throttled
        case 300...399, 404: throw ServerError.invalid
        default: throw ServerError.http(http.statusCode)
        }
    }

    public func fetch(password: String = "") async throws -> [Reading] {
        if !password.isEmpty {
            let data = try await request("auth/login", password: password)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
                  json["success"] as? Bool == true else { throw ServerError.login }
        }
        let accounts = try Self.accounts(try await request("providers"))
        return await Client.limitedMap(accounts) { account in
            do {
                let data = try await self.request("usage/" + account.id)
                return Reading(account: account, result: .success(try Usage.router(data, provider: account.provider)))
            } catch {
                let issue: Issue
                switch error {
                case let reason as Issue: issue = reason
                case ServerError.login, ServerError.forbidden: issue = .login
                case ServerError.throttled: issue = .tooOften
                case ServerError.http(let code): issue = .server(code)
                case ServerError.network: issue = .network
                default: issue = .format
                }
                return Reading(account: account, result: .failure(issue))
            }
        }
    }

    static func accounts(_ data: Data) throws -> [Account] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
              let list = json["connections"] as? [Object] else { throw ServerError.invalid }
        var seen = Set<String>()
        var rows: [(Int,Account)] = []
        for item in list {
            guard item["isActive"] as? Bool != false, item["isActive"] as? Int != 0,
                  let id = item["id"] as? String, !id.isEmpty,
                  id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
                  seen.insert(id).inserted, let provider = item["provider"] as? String else { continue }
            let name = ["name","email","displayName"].compactMap { item[$0] as? String }.first { !$0.isEmpty }
            let profile = item["providerSpecificData"] as? Object
            let plan = profile?["chatgptPlanType"] as? String ?? item["plan"] as? String ?? ""
            let account = Account(id: id, name: name ?? "Akun \(rows.count + 1)", plan: plan,
                                  provider: provider, lastUsed: item["lastUsedAt"] as? String,
                                  limitedUntil: routerDate(item["rateLimitedUntil"]))
            rows.append((item["priority"] as? Int ?? Int.max, account))
        }
        return rows.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

private func numeric(_ input: Any?) -> Double? {
    if let n = input as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite { return n.doubleValue }
    if let s = input as? String, let n = Double(s), n.isFinite { return n }
    return nil
}

private func routerDate(_ input: Any?) -> Date? {
    if let epoch = numeric(input), epoch > 0, epoch < 1e14 {
        return Date(timeIntervalSince1970: epoch > 1e11 ? epoch / 1000 : epoch)
    }
    guard let iso = input as? String else { return nil }
    return (try? Date(iso, strategy: .iso8601)) ?? (try? Date(iso, strategy: .iso8601.time(includingFractionalSeconds: true)))
}

extension Usage {
    public static func router(_ data: Data, provider: String) throws -> Usage {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object else { throw Issue.format }
        guard let quotas = json["quotas"] as? Object, !quotas.isEmpty else {
            let message = (json["message"] as? String ?? "").lowercased()
            if message.contains("401") || message.contains("expired") { throw Issue.login }
            if message.contains("429") { throw Issue.tooOften }
            throw Issue.unavailable
        }
        var session: QuotaWindow?
        var weekly: QuotaWindow?
        var other: [OtherQuota] = []
        for key in quotas.keys.sorted() {
            guard let item = quotas[key] as? Object else { continue }
            let reset = routerDate(item["resetAt"] ?? item["resets_at"] ?? json["resetDate"])
            let used = numeric(item["used"])
            let remaining = numeric(item["remaining"])
            let label = ((item["displayName"] as? String) ?? key.replacingOccurrences(of: "_", with: " "))
                .replacingOccurrences(of: "codex", with: "OpenAI", options: .caseInsensitive)
            if item["unlimited"] as? Bool == true {
                let amount = key.contains("USD") ? used.map { $0.formatted() } : nil
                other.append(OtherQuota(label: label, window: nil, detail: amount ?? "Tanpa batas"))
                continue
            }
            var ratio = numeric(item["remainingPercentage"])
            if ratio == nil, let total = numeric(item["total"]), total > 0,
               let balance = remaining ?? used.map({ total - $0 }) { ratio = 100 * balance / total }
            guard let ratio, ratio.isFinite else {
                if let remaining, remaining >= 0 {
                    other.append(OtherQuota(label: label, window: nil, detail: "Sisa " + remaining.formatted()))
                }
                continue
            }
            let window = QuotaWindow(remaining: ratio, reset: reset)
            switch key.lowercased() {
            case "session (5h)", "five_hour", "5h": session = window
            case "session" where provider == "codex": session = window
            case "weekly", "weekly (7d)", "seven_day", "7d": weekly = window
            default: other.append(OtherQuota(label: label, window: window, detail: ""))
            }
        }
        guard session != nil || weekly != nil || !other.isEmpty else { throw Issue.unavailable }
        let plan = json["plan"] as? String
        let resetRaw = json["resetCredits"] ?? json["rateLimitResetCredits"] ?? json["rate_limit_reset_credits"] ?? json["reset_credits"]
        let resetCredits: Int? = if let number = resetRaw as? NSNumber {
            max(0, number.intValue)
        } else if let object = resetRaw as? Object,
                  let number = (object["availableCount"] ?? object["available_count"]) as? NSNumber {
            max(0, number.intValue)
        } else { nil }
        return Usage(session: session, weekly: weekly, blocked: json["limitReached"] as? Bool == true,
                     other: other, plan: plan?.lowercased() == "unknown" ? nil : plan, resetCredits: resetCredits)
    }
}
