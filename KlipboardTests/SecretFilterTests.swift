import Foundation
import XCTest
@testable import Klipboard

final class SecretFilterTests: XCTestCase {
    private func shared(_ text: String, name: String? = nil, note: String? = nil) -> Bool {
        SecretFilter.canShare(ClipItem(type: .text, text: text, customName: name, note: note))
    }

    func testPasswordsWithoutASeparatorAreHidden() {
        for text in [
            "my password hunter2 for the wifi", "password - hunter two", "Password → hunter two", "pin 4821 for the door",
            "DB_PASSWORD_PROD=abc def", "passwords: one two three", "log in with tr0ub4dor&3 please",
        ] {
            XCTAssertFalse(shared(text), text)
        }
    }

    func testShortLoginsAreHidden() {
        for text in ["bob hunter2", "bob@example.com\nhunter2", "admin / letmein99"] {
            XCTAssertFalse(shared(text), text)
        }
        let quote = ClipItem.webNote(text: "hunter2", note: nil, pageURL: "https://a.com", pageTitle: "A", browser: nil)!
        XCTAssertFalse(SecretFilter.canShare(quote))
    }

    func testItemsTheUserLabelledAreHidden() {
        XCTAssertFalse(shared("correct horse battery staple", name: "Gmail password"))
        XCTAssertFalse(shared("correct horse battery staple", note: "wifi passcode"))
        XCTAssertTrue(shared("correct horse battery staple", name: "Comic about horses"))
    }

    func testOrdinaryTextWithNumbersIsShared() {
        for text in [
            "Write to bob42@example.com about the invoice for December", "The new iPhone17 costs more than the old one did",
            "Passwords should be long and never reused anywhere", "Meet at 10:30, room 204", "She passed the exam on Monday", "Passengers: three adults and one child",
        ] {
            XCTAssertTrue(shared(text), text)
        }
    }

    func testSingleWordsAreHidden() {
        let words = ["hunter2", "Sunshine", "482913", "P@ssw0rd!", "correcthorse"]
        for word in words {
            let item = ClipItem(type: .text, text: word)
            XCTAssertFalse(SecretFilter.canShare(item), "Expected single word '\(word)' to be hidden")
        }
    }

    func testLabelledPasswordsAreHidden() {
        let samples = [
            "Password\nhunter2",
            "DB_PASSWORD=abc",
            "\"clientSecret\": \"xyz123\"",
            "My passphrase is open sesame",
            "PIN: 4829",
            "otp = 918273",
            "cvv: 731",
            "api key: somevalue",
            "contraseña: miclave",
            "mot de passe: secret123",
            "Your verification code is 482913",
            "482913 is your one-time code",
        ]
        for sample in samples {
            let item = ClipItem(type: .text, text: sample)
            XCTAssertFalse(SecretFilter.canShare(item), "Expected labelled secret '\(sample)' to be hidden")
        }
    }

    func testKnownKeysAreHidden() {
        let keys = [
            "gh" + "p_" + String(repeating: "a1", count: 18),
            "s" + "k_live_" + String(repeating: "b2", count: 12),
            "AK" + "IA" + "IOSFODNN7EXAMPLE",
            "eyJ" + "hbGciOiJIUzI1NiJ9." + "eyJzdWIiOiIxMjM0NTY3ODkwIn0." + "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c",
            "-----BEGIN " + "RSA PRIVATE KEY-----\nMIIEowIBAAK",
            "https://alice:" + "s3cr3t@example.com/path",
            "https://example.com/cb?access_token=" + "abc123def",
            "Authorization: Bear" + "er " + String(repeating: "x9", count: 10),
            "xox" + "b-" + String(repeating: "1234", count: 4),
        ]
        for key in keys {
            let item = ClipItem(type: .text, text: "Value: \(key)")
            XCTAssertFalse(SecretFilter.canShare(item), "Expected known key to be hidden")
        }
    }

    func testPasswordInsideASentenceIsHidden() {
        let item = ClipItem(type: .text, text: "log in with Tr0ub4dor&3 please")
        XCTAssertFalse(SecretFilter.canShare(item))
    }

    func testCardNumberIsHidden() {
        let spaced = ClipItem(type: .text, text: "Card: 4111 1111 1111 1111")
        XCTAssertFalse(SecretFilter.canShare(spaced))

        let dashed = ClipItem(type: .text, text: "Card: 4111-1111-1111-1111")
        XCTAssertFalse(SecretFilter.canShare(dashed))
    }

    func testNormalTextIsShared() throws {
        let sentences = [
            "The meeting is at 10:30 on Friday",
            "How to reset your password in three steps",
            "Order 48213 ships on 12 December 2026",
            "https://developer.apple.com/documentation/foundation",
            "let formatted = formatDate(createdAt, style: .short)",
            "Remember to pick up groceries on the way home",
            "The quick brown fox jumps over the lazy dog",
            "Basic setup for the local development server",
        ]
        for sentence in sentences {
            let item = ClipItem(type: .text, text: sentence)
            XCTAssertTrue(SecretFilter.canShare(item), "Expected normal text '\(sentence)' to be shared")
        }

        let webNote = try XCTUnwrap(ClipItem.webNote(
            text: "Serendipity",
            note: nil,
            pageURL: "https://example.com/words",
            pageTitle: "Word of the day",
            browser: "Safari"
        ))
        XCTAssertTrue(SecretFilter.canShare(webNote))
    }

    func testLongTextIsFast() {
        let longText = String(repeating: "hello world ", count: 8_334)
        let item = ClipItem(type: .text, text: longText)

        let start = CFAbsoluteTimeGetCurrent()
        let result = SecretFilter.canShare(item)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertTrue(result)
        XCTAssertLessThan(elapsed, 1.0)
    }

    func testMarkedItemsAreHidden() {
        let item = ClipItem(type: .text, text: "The meeting is at 10:30 on Friday")
        XCTAssertTrue(SecretFilter.canShare(item))

        item.isPrivate = true
        XCTAssertFalse(SecretFilter.canShare(item))
    }
}
