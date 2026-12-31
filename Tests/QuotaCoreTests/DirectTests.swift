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

    func testAdditionalOpenAIResetWindow() throws {
        let data = Data(#"{"email":"demo@example.org","quotas":{"60 menit":{"remainingPercentage":60,"resetAt":"2026-12-31T14:28:00Z"}},"resetCredits":2}"#.utf8)
        let reading = try Direct.reading(Profile(.openai), data: data)
        XCTAssertEqual(reading.usage?.other.first?.label, "60 menit")
        XCTAssertEqual(reading.usage?.other.first?.window?.remaining, 60)
        XCTAssertNotNil(reading.usage?.other.first?.window?.reset)
        XCTAssertEqual(reading.usage?.resetCredits, 2)
    }

    func testGeminiWeeklyUsage() throws {
        let profile = Profile(.gemini)
        let bytes = Data(#"{"email":"example@example.org","quotas":{"7d":{"remainingPercentage":0,"resetAt":"2026-12-31T14:28:00Z"}}}"#.utf8)
        let row = try Direct.reading(profile, data: bytes)
        XCTAssertEqual(row.usage?.weekly?.remaining, 0)
        XCTAssertNotNil(row.usage?.weekly?.reset)
        XCTAssertNil(row.usage?.session)
        XCTAssertNil(row.issue)
        let count = try Direct.reading(profile, data: Data(#"{"quotas":{"Gemini":{"remaining":0}}}"#.utf8))
        XCTAssertEqual(count.usage?.other.first?.detail, "Sisa 0")
        for (code, expected) in ["agyMissing": Issue.antigravityMissing, "agyAccount": .antigravityAccount, "agyUsage": .antigravityUsage] {
            let payload = try JSONSerialization.data(withJSONObject: ["email":"example@example.org","quotas":[:],"issue":code])
            let missing = try Direct.reading(profile, data: payload)
            XCTAssertEqual(missing.issue, expected)
            XCTAssertEqual(missing.account.name, "example@example.org")
        }
    }

    func testUnexpectedOutput() {
        XCTAssertThrowsError(try Direct.payload(Data("non-JSON notice".utf8)))
        XCTAssertThrowsError(try Direct.payload(Data(#"QUOTABAR {"error":"login"}"#.utf8))) {
            XCTAssertEqual($0 as? Issue, .reconnect)
        }
    }

    func testNonAuthFailuresDoNotRequireLogin() throws {
        for (code, expected) in ["tooOften": Issue.tooOften, "timeout": .timeout, "network": .network, "tool": .tool] {
            XCTAssertThrowsError(try Direct.payload(Data("QUOTABAR {\"error\":\"\(code)\"}".utf8))) {
                XCTAssertEqual($0 as? Issue, expected)
            }
        }
        let data = Data(#"{"quotas":{"5h":{"remainingPercentage":0}}}"#.utf8)
        let row = try Direct.reading(Profile(.openai), data: data)
        XCTAssertFalse(row.ready(at: Date()))
        XCTAssertNil(row.issue)
    }

    func testRedactedEmail() {
        XCTAssertEqual(ProfileIdentity.redact("dimas+work@sub.example.org"), "dima••••@sub.example.org")
        XCTAssertEqual(ProfileIdentity.redact("abcd@example.org"), "abc••••@example.org")
        XCTAssertEqual(ProfileIdentity.redact("a@example.org"), "••••@example.org")
        XCTAssertEqual(ProfileIdentity.redact("東京物語子@Example.org"), "東京物語••••@Example.org")
        for invalid in ["abc", "foo@@example.org", "a b@somewhere", "@host", "local@"] {
            XCTAssertNil(ProfileIdentity.redact(invalid))
        }
    }

    func testLocalProfileMetadataIsOnlyForDisplay() throws {
        let payload = Data(#"{"email":"amelia@example.org","name":"Amelia Putri"}"#.utf8)
            .base64EncodedString().replacingOccurrences(of: "=", with: "")
        let data = try JSONSerialization.data(withJSONObject: ["tokens":["id_token":"header.\(payload).test"]])
        let info = ProfileIdentity.openAI(data, currentEmail: nil)
        XCTAssertEqual(info.displayName, "Amelia Putri")
        XCTAssertEqual(info.maskedEmail, "amel••••@example.org")
        let changed = ProfileIdentity.openAI(data, currentEmail: "bobbi@example.org")
        XCTAssertNil(changed.displayName)
        XCTAssertEqual(changed.maskedEmail, "bobb••••@example.org")
        XCTAssertNil(ProfileIdentity(name: "amelia@example.org", email: "amelia@example.org").displayName)
        XCTAssertNil(ProfileIdentity(name: "Amelia", email: "amelia@example.org").displayName)
        XCTAssertNil(ProfileIdentity.openAI(Data(), currentEmail: nil).displayName)
    }
}
