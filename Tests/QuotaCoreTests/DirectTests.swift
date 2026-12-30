import XCTest
@testable import QuotaCore

final class DirectTests: XCTestCase {
    func testProfileStorage() throws {
        let first = Profile(.openai)
        let second = Profile(.openai)
        XCTAssertNotEqual(first.key, second.key)
        let json = try JSONEncoder().encode(first)
        let record = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? Object)
        XCTAssertEqual(Set(record.keys), ["id", "provider"])
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: json), first)
    }

    func testDirectQuota() throws {
        let bytes = Data(#"""
        Tool notice
        QUOTABAR {"email":"demo@example.org","plan":"plus","quotas":{"5h":{"remainingPercentage":73},"7d":{"remainingPercentage":90}}}
        """#.utf8)
        let reading = try Direct.reading(Profile(.openai), data: Direct.payload(bytes))
        XCTAssertEqual(reading.account.providerName, "OpenAI")
        XCTAssertEqual(reading.usage?.session?.remaining, 73)
        XCTAssertEqual(reading.usage?.weekly?.remaining, 90)
        let google = try Direct.reading(Profile(.gemini), data: Data(#"{"quotas":{"Gemini":{"remainingPercentage":32}}}"#.utf8))
        XCTAssertEqual(google.usage?.other.first?.window?.remaining, 32)
        let unavailable = try Direct.reading(Profile(.claude), data: Data(#"{"quotas":{}}"#.utf8))
        XCTAssertEqual(unavailable.issue, .unavailable)
    }

    func testUnexpectedOutput() {
        XCTAssertThrowsError(try Direct.payload(Data("non-JSON notice".utf8)))
        XCTAssertThrowsError(try Direct.payload(Data(#"QUOTABAR {"error":"login"}"#.utf8))) {
            XCTAssertEqual($0 as? Issue, .reconnect)
        }
    }
}
