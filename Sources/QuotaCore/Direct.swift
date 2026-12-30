import Foundation

public enum Provider: String, Codable, CaseIterable, Sendable {
    case openai, gemini, claude
    public var title: String {
        switch self {
        case .openai: "OpenAI"
        case .gemini: "Google Gemini"
        case .claude: "Claude Code"
        }
    }
}

public struct Profile: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let provider: Provider
    public init(_ provider: Provider) { self.id = UUID(); self.provider = provider }
    public var key: String { id.uuidString }
    public var label: String { "\(provider.title) · \(key.prefix(4))" }
}

public enum Direct {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let root = home.appendingPathComponent("Library/Application Support/QuotaBar")
    private static let search = [
        home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",
        "/usr/bin", "/bin", "/usr/sbin", "/sbin"
    ]
    public static var hasRouter: Bool { FileManager.default.fileExists(atPath: Router.database.path) }
    private static func executable(_ name: String) -> String? {
        search.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    public static var hasNode: Bool { executable("node") != nil }

    private static func directory(_ profile: Profile) -> URL {
        root.appendingPathComponent("Profiles").appendingPathComponent(profile.key)
    }

    private static func helper() throws -> URL {
        if let url = Bundle.main.url(forResource: "provider", withExtension: "mjs") { return url }
        #if DEBUG
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/provider.mjs")
        if FileManager.default.fileExists(atPath: script.path) { return script }
        #endif
        throw Issue.tool
    }

    private static func invoke(_ profile: Profile, action: String) async throws -> Data {
        guard let node = executable("node") else { throw Issue.tool }
        let dir = directory(profile)
        let tools = root.appendingPathComponent("Tools")
        for path in [root, tools, dir] {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: node)
        process.currentDirectoryURL = dir
        process.arguments = [try helper().path, profile.provider.rawValue, action, tools.path]
        // Child processes must not inherit API keys, provider overrides or Node injection flags.
        var env = ["HOME": dir.path, "PATH": search.joined(separator: ":"), "LANG":"en_US.UTF-8",
                   "TMPDIR": FileManager.default.temporaryDirectory.path]
        env["QUOTABAR_OPENAI"] = executable("codex")
        if profile.provider == .gemini {
            let bundled = home.appendingPathComponent(".gemini/bin/agy").path
            env["QUOTABAR_AGY"] = executable("agy") ?? (FileManager.default.isExecutableFile(atPath: bundled) ? bundled : nil)
            env["QUOTABAR_AGY_HOME"] = home.path
        }
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = pipe
        try Task.checkCancellation()
        try process.run()
        return try await withTaskCancellationHandler {
            let bytes = try await Task.detached {
                let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
                process.waitUntilExit()
                return data
            }.value
            try Task.checkCancellation()
            return try payload(bytes)
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    static func payload(_ bytes: Data) throws -> Data {
        guard let line = String(decoding: bytes, as: UTF8.self).split(separator: "\n").last,
              line.hasPrefix("QUOTABAR ") else { throw Issue.tool }
        let data = Data(line.dropFirst("QUOTABAR ".count).utf8)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? Object else { throw Issue.format }
        if let error = object["error"] as? String {
            switch error {
            case "login": throw Issue.reconnect
            case "tooOften": throw Issue.tooOften
            case "timeout": throw Issue.timeout
            case "tool","missing","install": throw Issue.tool
            default: throw Issue.network
            }
        }
        return data
    }

    static func reading(_ profile: Profile, data: Data) throws -> Reading {
        guard let object = try JSONSerialization.jsonObject(with: data) as? Object,
              object["quotas"] is Object else { throw Issue.format }
        let email = object["email"] as? String
        let account = Account(id: profile.key, name: email ?? profile.label,
                              plan: object["plan"] as? String ?? "", provider: profile.provider.rawValue)
        if profile.provider == .gemini, let problem = object["issue"] as? String {
            let issue: Issue = switch problem {
            case "agyMissing": .antigravityMissing
            case "agyAccount": .antigravityAccount
            case "agyUsage": .antigravityUsage
            default: .unavailable
            }
            return Reading(account: account, result: .failure(issue))
        }
        let result: Result<Usage, Issue>
        do { result = .success(try Usage.router(data, provider: account.provider)) }
        catch let issue as Issue { result = .failure(issue) }
        return Reading(account: account, result: result)
    }

    public static func signIn(_ profile: Profile) async throws -> Reading {
        let data = try await invoke(profile, action: "login")
        return try reading(profile, data: data)
    }

    public static func fetch(_ profiles: [Profile]) async -> [Reading] {
        await Client.limitedMap(profiles) { profile in
            do {
                let data = try await invoke(profile, action: "read")
                return try reading(profile, data: data)
            } catch {
                let fallback = Account(id: profile.key, name: profile.label, plan: "", provider: profile.provider.rawValue)
                return Reading(account: fallback, result: .failure(error as? Issue ?? .network))
            }
        }
    }

    public static func remove(_ profile: Profile) async throws {
        let dir = directory(profile)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        if profile.provider != .gemini { _ = try? await invoke(profile, action: "logout") }
        try FileManager.default.removeItem(at: dir)
    }
}

/// Only presentation-safe fields cross into the connection list.
public struct ProfileIdentity: Sendable, Equatable {
    public let displayName: String?
    public let maskedEmail: String?

    public init(name: String?, email: String?) {
        let clean = name?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        let local = email?.split(separator: "@").first.map(String.init)
        if clean.isEmpty || clean.contains("@") || clean.lowercased() == local?.lowercased() {
            displayName = nil
        } else {
            displayName = String(clean.prefix(100))
        }
        maskedEmail = email.flatMap(Self.redact)
    }

    static func redact(_ address: String) -> String? {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
              !parts.contains(where: { $0.contains(where: \.isWhitespace) }) else { return nil }
        // Even short local parts must not reveal a complete address.
        let prefix = parts[0].prefix(min(4, parts[0].count - 1))
        return "\(prefix)••••@\(parts[1])"
    }

    private struct Login: Decodable {
        struct Tokens: Decodable { let id_token: String }
        let tokens: Tokens
    }
    private struct Fields: Decodable {
        let name: String?
        let email: String?
    }

    /// Display metadata only. Authentication and token validation belong to the official client.
    static func openAI(_ data: Data, currentEmail: String?) -> ProfileIdentity {
        let fallback = ProfileIdentity(name: nil, email: currentEmail)
        guard let login = try? JSONDecoder().decode(Login.self, from: data) else { return fallback }
        let pieces = login.tokens.id_token.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3 else { return fallback }
        var encoded = pieces[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let decoded = Data(base64Encoded: encoded),
              let fields = try? JSONDecoder().decode(Fields.self, from: decoded),
              let email = fields.email, Self.redact(email) != nil,
              currentEmail == nil || currentEmail?.lowercased() == email.lowercased() else { return fallback }
        return ProfileIdentity(name: fields.name, email: email)
    }
}

extension Direct {
    public static func identities(for profiles: [Profile], readings: [Reading]) async -> [UUID: ProfileIdentity] {
        var result: [UUID: ProfileIdentity] = [:]
        for profile in profiles {
            guard !Task.isCancelled else { break }
            let raw = readings.first { $0.id == profile.key }?.account.name
            let email = raw.flatMap { $0.contains("@") ? $0 : nil }
            if profile.provider == .openai,
               let data = try? Data(contentsOf: directory(profile).appendingPathComponent("auth.json")) {
                result[profile.id] = ProfileIdentity.openAI(data, currentEmail: email)
            } else {
                result[profile.id] = ProfileIdentity(name: nil, email: email)
            }
        }
        return result
    }
}
