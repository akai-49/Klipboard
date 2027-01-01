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

    func testCopiedTablesAndSpecialSpacesAreHidden() {
        for text in [
            "Username\tbob smith\nPassword\thunter two", "Password:\u{00A0}hunter two", "Password\u{FF1A} hunter two",
            "pass\u{200B}word: hunter two",
        ] {
            XCTAssertFalse(shared(text), text)
        }
    }

    func testMessageCodesAreHidden() {
        for text in [
            "Your OTP for payment of Rs 500 is 482913", "482913 is your one-time passcode for Example Bank",
            "Use 4829 as the PIN to open the door today", "Your 2FA code for Example: 482 913",
        ] {
            XCTAssertFalse(shared(text), text)
        }
    }

    func testRecoveryPhrasesAndOtherKeysAreHidden() {
        let phrase = "apple river stone cloud garden window table lamp ocean forest candle bridge"
        XCTAssertFalse(shared(phrase))
        XCTAssertFalse(shared((phrase + " " + phrase).replacingOccurrences(of: " ", with: "\n")))
        for text in ["Wi-Fi key: green house", "backup codes: alpha beta", "seed phrase = one two", "passkey: one two"] {
            XCTAssertFalse(shared(text), text)
        }
    }

    func testSecretLinksAreHidden() {
        for link in [
            "https://hooks.slack" + ".com/services/T00/B00/abcdef", "https://discord" + ".com/api/webhooks/123/abcdef",
            "https://files.example.com/a.pdf?X-Amz-Signature=abc123", "https://example.com/reset?reset_token=abc",
            "https://example.com/share/1aB2cD3eF4gH5iJ6kL7mN8oP9qR0", "See https://example.com/s/1aB2cD3eF4gH5iJ6kL7mN8oP9qR0 for the file",
        ] {
            XCTAssertFalse(shared(link), link)
        }
        // A search page has long tracking codes in its address; a note from it must still be found.
        let note = ClipItem.webNote(
            text: "Game theory is the study of decisions", note: "good topic",
            pageURL: "https://www.google.com/search?q=game&mstk=AUtExfB9c1Lkdpp2pcPgRDDZlAvDJ0klGlwT2Yz", pageTitle: "game", browser: nil
        )!
        XCTAssertTrue(SecretFilter.canShare(note))
    }

    func testSecretsInCommandsAndAddressesAreHidden() {
        for text in [
            "use redis://:hunterlong@cache.example.com for cache", "connect with mongodb+srv://bob:hunterlong@c0.example.net/test please",
            "mail goes to smtp://bob:hunterlong@mail.example.com today ok", "PGPASSWORD=hunterlong psql -h db app",
            "run with DBPASSWORD=hunterlong in the env", "set mypassword=hunterlong in the file", "export GITHUBTOKEN=hunterlong before it runs",
            "mysql --user root --password hunterlong app", "deploy --token hunterlong --force now", "curl -u admin:hunterlong https://api.example.com/v1",
            "curl --user 'admin:hunterlong' https://api.example.com/v1", "mysql -u root -phunterlong app now",
            "sshpass -p hunterlong ssh bob@example.com now", "machine example.com login bob password hunterlong",
        ] {
            XCTAssertFalse(shared(text), text)
        }
    }

    func testMoreKnownKeysAreHidden() {
        for key in [
            "S" + "G." + String(repeating: "abCD", count: 5) + "." + String(repeating: "efGH", count: 10),
            "AGE-SECRET" + "-KEY-1" + String(repeating: "Q", count: 40),
            "123456789" + ":AA" + String(repeating: "bcDE", count: 8),
            "wJalrXUtnFEMI/K7MDENG" + "/bPxRfiCYEXAMPLEKEY",
        ] {
            XCTAssertFalse(shared("here is the key \(key) for it"), key)
        }
    }

    func testOrdinaryCommandsAndAddressesAreShared() {
        for text in [
            "git clone git@github.com:someone/project.git now", "open http://localhost:3000/users/@bob in the browser",
            "now clone ssh://git@example.com:22/project.git over here", "sort -u names.txt and save it", "run mysql --port 3306 on the server",
            "She forgot her password yesterday", "read docs/Guides/Getting-Started/Installation.md first", "the ratio is 3:4 at home",
        ] {
            XCTAssertTrue(shared(text), text)
        }
    }

    func testOrdinaryTextWithNumbersIsShared() {
        for text in [
            "Write to bob42@example.com about the invoice for December", "The new iPhone17 costs more than the old one did",
            "Passwords should be long and never reused anywhere", "Meet at 10:30, room 204", "She passed the exam on Monday", "Passengers: three adults and one child",
            "Please pin the 2026 calendar poster to the wall", "https://example.com/blog/how-to-grow-tomatoes-in-2026",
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
