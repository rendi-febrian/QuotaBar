import Foundation

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public enum Client {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 3
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    public static func fetch() async throws -> [Reading] {
        // Close the SQLite handle before any network I/O.
        let connections = try Router.connections()
        return await limitedMap(connections) { connection in
            guard connection.account.provider == "codex" else {
                return Reading(account: connection.account, result: .failure(.needsServer))
            }
            return Reading(account: connection.account, result: await read(connection))
        }
    }

    static func limitedMap<T: Sendable>(_ elements: [T], operation: @escaping @Sendable (T) async -> Reading) async -> [Reading] {
        await withTaskGroup(of: (Int, Reading).self) { group in
            var rows: [(Int, Reading)] = []
            for (index, element) in elements.enumerated() {
                if index >= 3, let row = await group.next() { rows.append(row) }
                group.addTask { (index, await operation(element)) }
            }
            for await row in group { rows.append(row) }
            return rows.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func read(_ connection: Connection) async -> Result<Usage, Issue> {
        guard !connection.token.isEmpty, !connection.token.contains(where: \.isWhitespace) else {
            return .failure(.login)
        }
        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.setValue("Bearer " + connection.token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let workspace = connection.workspace, !workspace.isEmpty, !workspace.contains(where: \.isWhitespace) {
            request.setValue(workspace, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failure(.network) }
            switch http.statusCode {
            case 200:
                guard let usage = try? Usage.parse(data) else { return .failure(.format) }
                let count = await readResetCredits(token: connection.token, workspace: connection.workspace)
                guard let count else { return .success(usage) }
                return .success(Usage(session: usage.session, weekly: usage.weekly,
                                      blocked: usage.blocked, other: usage.other,
                                      plan: usage.plan, resetCredits: count))
            case 401, 403: return .failure(.login)
            case 429: return .failure(.tooOften)
            default: return .failure(.server(http.statusCode))
            }
        } catch { return .failure(.network) }
    }

    private static func readResetCredits(token: String, workspace: String?) async -> Int? {
        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits")!)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("codex-1", forHTTPHeaderField: "OpenAI-Beta")
        request.setValue("codex_cli_rs", forHTTPHeaderField: "originator")
        if let workspace, !workspace.isEmpty, !workspace.contains(where: \.isWhitespace) {
            request.setValue(workspace, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? Object else { return nil }
        let value = json["available_count"] ?? json["availableCount"]
        guard let number = value as? NSNumber, number.intValue >= 0 else { return nil }
        return number.intValue
    }
}
