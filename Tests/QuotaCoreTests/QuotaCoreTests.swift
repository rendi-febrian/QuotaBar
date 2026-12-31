import XCTest
import SQLite3
@testable import QuotaCore

final class QuotaCoreTests: XCTestCase {
    func testPair() throws {
        let data = Data(#"""
            {"rate_limit":{"allowed":true,
                "primary_window":{"used_percent":13,"limit_window_seconds":18000,"reset_at":1798618501},
                "secondary_window":{"used_percent":2,"limit_window_seconds":604800,"reset_at":1799205301}}}
            """#.utf8)
        let result = try Usage.parse(data)
        XCTAssertEqual(result.session?.remaining, 87)
        XCTAssertEqual(result.weekly?.remaining, 98)
        XCTAssertEqual(result.session?.reset?.timeIntervalSince1970, 1798618501)
        XCTAssertEqual(result.weekly?.reset?.timeIntervalSince1970, 1799205301)
    }

    func testWeeklyOnly() throws {
        let data = Data(#"""
            {"rate_limit":{"primary_window":{"used_percent":42,"limit_window_seconds":604800,"reset_after_seconds":33},"secondary_window":null}}
            """#.utf8)
        let now = Date()
        let result = try Usage.parse(data, now: now)
        XCTAssertNil(result.session)
        XCTAssertEqual(result.weekly, QuotaWindow(remaining: 58, reset: now.addingTimeInterval(33)))
    }

    func testNoFalseQuota() {
        for json in ["{}", #"{"rate_limit":{"primary_window":{"used_percent":false}}}"#,
                     #"{"rate_limit":{"primary_window":{"used_percent":23,"limit_window_seconds":600}}}"#] {
            XCTAssertThrowsError(try Usage.parse(Data(json.utf8)))
        }
    }

    func testVariants() throws {
        let data = Data(#"""
            {"rate_limits_by_limit_id":{"codex":{"allowed":false,
                "primary":{"percent_used":101,"reset_at":1798618501000},
                "secondary":{"used_percent":"-1"}}}}
            """#.utf8)
        let result = try Usage.parse(data)
        XCTAssertTrue(result.blocked)
        XCTAssertEqual(result.session?.remaining, 0)
        XCTAssertEqual(result.session?.reset?.timeIntervalSince1970, 1798618501)
        XCTAssertEqual(result.weekly?.remaining, 100)
    }

    func testResetCreditCountVariants() throws {
        let snake = Data(#"{"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}},"rate_limit_reset_credits":{"available_count":2}}"#.utf8)
        XCTAssertEqual(try Usage.parse(snake).resetCredits, 2)
        let camel = Data(#"{"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}},"resetCredits":{"availableCount":1}}"#.utf8)
        XCTAssertEqual(try Usage.parse(camel).resetCredits, 1)
    }

    func testResetCoverage() {
        let account = Account(id: "a", name: "A", plan: "plus", provider: "openai")
        func reading(_ count: Int?) -> Reading {
            Reading(account: account, result: .success(Usage(session: nil, weekly: nil, resetCredits: count)))
        }
        let failed = Reading(account: account, result: .failure(.network))
        let other = Reading(account: Account(id: "b", name: "B", plan: "", provider: "gemini"), result: .failure(.network))
        XCTAssertEqual(ResetSummary([reading(0), other]).status, "Belum tersedia")
        XCTAssertEqual(ResetSummary([reading(nil), failed]).status, "Belum terbaca")
        XCTAssertEqual(ResetSummary([reading(0), failed]).status, "Data belum lengkap")
        XCTAssertEqual(ResetSummary([reading(2), failed]).status, "Minimal 2 tersedia")
        XCTAssertEqual(ResetSummary([reading(1), reading(2)]).status, "3 tersedia")
        XCTAssertEqual(ResetSummary([other]).accounts, 0)
        for raw in ["false", "true", "-1", "0.5", "null"] {
            let data = Data("{\"resetCredits\":\(raw),\"quotas\":{\"5h\":{\"remainingPercentage\":66}}}".utf8)
            XCTAssertNil(try? Usage.router(data, provider: "openai").resetCredits)
        }
    }

    func testPartialFailureAndLimits() {
        let a = Account(id: "a", name: "A", plan: "team")
        let b = Account(id: "b", name: "B", plan: "team", limitedUntil: .distantFuture)
        let session = QuotaWindow(remaining: 90, reset: nil)
        let weekly = QuotaWindow(remaining: 0, reset: nil)
        let rows = [
            Reading(account: a, result: .failure(.login)),
            Reading(account: b, result: .success(Usage(session: session, weekly: nil))),
            Reading(account: a, result: .success(Usage(session: session, weekly: weekly))),
            Reading(account: a, result: .success(Usage(session: nil, weekly: session))),
        ]
        let summary = Summary(rows)
        XCTAssertEqual(summary.ready, 1)
        XCTAssertEqual(summary.errors, 1)
        XCTAssertEqual(summary.session, 90)
        XCTAssertEqual(summary.weekly, 45)
        XCTAssertNil(Summary([]).weekly)
    }

    func testDatabase() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try Router.connections(at: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
            CREATE TABLE providerConnections(id, provider, name, email, priority, isActive, data);
            INSERT INTO providerConnections VALUES
            ('b', 'codex', '', 'second', 2, 1, '{"accessToken":"example"}'),
            ('x', 'codex', '', 'disabled', 3, 0, '{}'),
            ('y', 'claude', '', 'other', 4, 1, '{"accessToken":"not-for-openai"}'),
            ('a', 'codex', 'first', '', 1, 1, '{"providerSpecificData":{"chatgptPlanType":"plus"}}');
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let before = try Data(contentsOf: url)
        let connections = try Router.connections(at: url)
        XCTAssertEqual(connections.map { $0.account.name }, ["first", "second", "other"])
        XCTAssertEqual(connections.map { $0.account.providerName }, ["OpenAI", "OpenAI", "Anthropic"])
        XCTAssertEqual(connections.last?.token, "")
        XCTAssertEqual(connections.first?.account.plan, "plus")
        XCTAssertFalse(String(reflecting: connections).contains("example"))
        XCTAssertEqual(try Data(contentsOf: url), before)
    }
}
