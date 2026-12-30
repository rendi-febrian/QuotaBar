import Foundation
import SQLite3

public struct Account: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let provider: String
    public var providerName: String {
        switch provider.lowercased() {
        case "codex", "openai", "chatgpt": "OpenAI"
        case "claude", "anthropic", "claude-code": "Anthropic"
        case "gemini", "gemini-cli", "google": "Google Gemini"
        case "antigravity": "Google Antigravity"
        case "github", "github-copilot", "copilot": "GitHub Copilot"
        case "openrouter": "OpenRouter"
        case "grok", "xai": "xAI"
        case "deepseek": "DeepSeek"
        case "kiro": "Kiro"
        case "ollama", "ollama-cloud": "Ollama"
        case "minimax": "MiniMax"
        case "zai", "glm": "Z.ai"
        case "": "Lainnya"
        default: provider.replacingOccurrences(of: "codex", with: "OpenAI", options: .caseInsensitive)
        }
    }
    public let plan: String
    public let lastUsed: String?
    public let limitedUntil: Date?

    public init(id: String, name: String, plan: String, provider: String = "", lastUsed: String? = nil, limitedUntil: Date? = nil) {
        self.id = id
        self.name = name
        self.plan = plan
        self.provider = provider
        self.lastUsed = lastUsed
        self.limitedUntil = limitedUntil
    }
}

// Never retained by the presentation layer.
struct Connection: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let account: Account
    let token: String
    let workspace: String?
    var description: String { "Connection(redacted)" }
    var debugDescription: String { description }
}

public enum RouterError: Error, Sendable {
    case unavailable, incompatible, busy
}

enum Router {
    static let database = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".9router/db/data.sqlite")

    static func connections(at url: URL = database) throws -> [Connection] {
        var db: OpaquePointer?
        let result = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard result == SQLITE_OK else { throw RouterError.unavailable }
        sqlite3_busy_timeout(db, 1500)
        let sql = """
            SELECT id, coalesce(nullif(name,''), nullif(email,''), 'Akun'),
                   json_extract(data,'$.providerSpecificData.chatgptPlanType'),
                   json_extract(data,'$.lastUsedAt'), json_extract(data,'$.rateLimitedUntil'),
                   CASE WHEN provider = 'codex' THEN json_extract(data,'$.accessToken') END,
                   json_extract(data,'$.providerSpecificData.chatgptAccountId'), provider
            FROM providerConnections
            WHERE isActive = 1
            ORDER BY priority ASC, id ASC
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw sqlite3_errcode(db) == SQLITE_BUSY ? RouterError.busy : RouterError.incompatible
        }
        defer { sqlite3_finalize(statement) }
        func string(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        var connections: [Connection] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let id = string(0) else { throw RouterError.incompatible }
                let until = string(4).flatMap { fractional.date(from: $0) ?? standard.date(from: $0) }
                let account = Account(id: id, name: string(1) ?? "Akun", plan: string(2) ?? "",
                                      provider: string(7) ?? "",
                                      lastUsed: string(3), limitedUntil: until)
                connections.append(Connection(account: account, token: string(5) ?? "", workspace: string(6)))
            case SQLITE_DONE: return connections
            case SQLITE_BUSY, SQLITE_LOCKED: throw RouterError.busy
            default: throw RouterError.incompatible
            }
        }
    }
}
