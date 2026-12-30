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
