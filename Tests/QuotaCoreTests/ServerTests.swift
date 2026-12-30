import XCTest
@testable import QuotaCore

final class ServerTests: XCTestCase {
    func testAddress() throws {
        for url in ["ftp://example.org", "http://host:65536", "https://user:password@example.org", "file:///tmp/test",
                    "https://example.org?token=x", "http://example.org/#fragment", "http://127.0.0.1@example.org"] {
            XCTAssertThrowsError(try Server(url))
        }
        XCTAssertEqual(try Server("https://example.org/prefix/dashboard/").base.absoluteString, "https://example.org/prefix")
        XCTAssertEqual(try Server("http://localhost:20128").base.host, "localhost")
    }

    func testHTTPWarning() throws {
        for address in ["http://192.168.1.2:20128/dashboard", "http://router.example.org",
                        "HTTP://localhost.example.org", "http://[fd00::1]:20128"] {
            XCTAssertTrue(Server.isRemoteHTTP(try Server(address).base), address)
        }
        for address in ["http://localhost:20128", "http://127.0.0.1", "http://[::1]", "https://router.example.org"] {
            XCTAssertFalse(Server.isRemoteHTTP(try Server(address).base), address)
        }
    }

    func testAccounts() throws {
        let data = Data(#"""
        {"connections":[
          {"id":"1","provider":"claude","priority":2,"email":"abc"},
          {"id":"2","provider":"codex","priority":1,"isActive":true,"name":"xyz"},
          {"id":"3","provider":"gemini","isActive":false},
          {"id":"4","provider":"github","isActive":0},
          {"id":"5","provider":"custom","isActive":1},
          {"id":"../auth","provider":"other"}]}
        """#.utf8)
        let rows = try Server.accounts(data)
        XCTAssertEqual(rows.map(\.providerName), ["OpenAI", "Anthropic", "custom"])
        XCTAssertEqual(rows[1].name, "abc")
    }

    func testServerWindows() throws {
        let usage = try Usage.router(Data(#"""
        {"plan":"pro","quotas":{"session (5h)":{"remainingPercentage":91,"resetAt":"2026-12-30T07:00:00.000Z"},
        "weekly (7d)":{"used":25,"total":100},"weekly sonnet":{"remaining":50,"total":200}}}
        """#.utf8), provider: "claude")
        XCTAssertEqual(usage.session?.remaining, 91)
        XCTAssertNotNil(usage.session?.reset)
        XCTAssertEqual(usage.weekly?.remaining, 75)
        XCTAssertEqual(usage.other.first?.window?.remaining, 25)
        XCTAssertEqual(usage.plan, "pro")
    }

    func testProviderSpecific() throws {
        let usage = try Usage.router(Data(#"""
        {"quotas":{"chat":{"used":60,"total":200},"completions":{"unlimited":true},"other":{"total":0,"used":0}}}
        """#.utf8), provider: "github")
        XCTAssertNil(usage.session)
        XCTAssertNil(usage.weekly)
        XCTAssertEqual(usage.other.count, 2)
        XCTAssertEqual(usage.other.first?.window?.remaining, 70)
        XCTAssertEqual(usage.other.last?.detail, "Tanpa batas")
        XCTAssertThrowsError(try Usage.router(Data(#"{"message":"Usage not available"}"#.utf8), provider: "custom"))
    }

    @MainActor
    func testServerSession() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        let port = Pipe()
        process.standardOutput = port
        process.arguments = ["-u", "-c", #"""
import json, http.server
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def reply(self,status,data,login=False):
        self.send_response(status)
        self.send_header("Content-Type","application/json")
        if login: self.send_header("Set-Cookie","session=test; HttpOnly; Path=/; SameSite=Lax")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())
    def do_POST(self):
        data=json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path=="/test/api/auth/login" and data=={"password":"fixture"}:
            self.reply(200,{"success":True},True)
        else: self.reply(401,{})
    def do_GET(self):
        if self.headers.get("Cookie")!="session=test": self.reply(401,{})
        elif self.path=="/test/api/providers":
            self.reply(200,{"connections":[{"id":"a","provider":"codex"},{"id":"b","provider":"claude"},{"id":"c","provider":"github"},{"id":"d","provider":"gemini"}]})
        elif self.path=="/test/api/usage/a":
            self.reply(200,{"quotas":{"session":{"used":18,"total":100},"weekly":{"remaining":95,"total":100}}})
        elif self.path=="/test/api/usage/b":
            self.reply(200,{"quotas":{"session (5h)":{"remainingPercentage":70}}})
        elif self.path=="/test/api/usage/c": self.reply(200,{"quotas":{"chat":{"used":25,"total":50}}})
        else: self.reply(429,{})
server=http.server.HTTPServer(("127.0.0.1",0),Handler)
print(server.server_port)
server.serve_forever()
"""#]
        try process.run()
        defer { process.terminate(); process.waitUntilExit() }
        let number = String(decoding: port.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let address = "http://127.0.0.1:\(number)/test"
        let server = try Server(address)
        let rows = try await server.fetch(password: "fixture")
        XCTAssertEqual(rows.map { $0.account.providerName }, ["OpenAI", "Anthropic", "GitHub Copilot", "Google Gemini"])
        XCTAssertEqual(Summary(rows).session, 76)
        XCTAssertEqual(Summary(rows).weekly, 95)
        XCTAssertEqual(rows[2].usage?.other.first?.window?.remaining, 50)
        XCTAssertEqual(rows[3].issue, .tooOften)
        let reloaded = try await server.fetch()
        XCTAssertEqual(reloaded.count, 4)
        do {
            _ = try await Server(address).fetch()
            XCTFail("Cookie leaked between sessions")
        } catch ServerError.login {}
    }
}
