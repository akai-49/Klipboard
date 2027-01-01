import Foundation

/// Filters clipboard items and web notes before sharing them with AI apps.
enum SecretFilter {
    private static let privateKeyRegex = compile(#"-----BEGIN [^\r\n]{0,40}PRIVATE KEY"#)
    private static let knownKeyRegex = compile(
        #"(?:^|[^A-Za-z0-9_])(?:sk-[A-Za-z0-9_-]{10,}|(?:sk|rk)_live_[A-Za-z0-9]{10,}|gh[pousr]_[A-Za-z0-9_]{10,}|github_pat_[A-Za-z0-9_]{10,}|glpat-[A-Za-z0-9_-]{10,}|xox[bpas]-[A-Za-z0-9-]{10,}|(?:AKIA|ASIA)[A-Za-z0-9]{16}(?![A-Za-z0-9])|AIza[A-Za-z0-9_-]{16,}|ya29\.[A-Za-z0-9_.-]{16,}|npm_[A-Za-z0-9]{10,}|hf_[A-Za-z0-9]{10,}|SG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}|AGE-SECRET-KEY-1[A-Z0-9]{10,}|\d{8,10}:[A-Za-z0-9_-]{30,}|eyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,})"#
    )
    /// An AWS secret key: 40 characters with capitals, small letters and digits.
    private static let awsSecretRegex = compile(
        #"(?<![A-Za-z0-9/+=])(?=[a-z0-9/+]{0,39}[A-Z])(?=[A-Z0-9/+]{0,39}[a-z])(?=[A-Za-z/+]{0,39}[0-9])[A-Za-z0-9/+]{40}(?![A-Za-z0-9/+=])"#
    )
    /// "https://name:password@host", and the same for databases, mail and other servers.
    private static let urlCredentialsRegex = compile(#"[a-z][a-z0-9+.-]{0,30}://[^\s/:@]*:[^\s/@]+@"#, options: .caseInsensitive)
    /// Passwords typed in commands: "--password x", "curl -u name:x", "mysql -px", "login name password x".
    private static let commandSecretRegexes = [
        compile(#"(?:^|\s)--?(?:[a-z]{1,20}-)?(?:password|passwd|pass|passphrase|token|secret|api-?key)[ \t]+[^\s-]"#, options: .caseInsensitive),
        compile(#"(?:^|\s)(?:-u|--user|--proxy-user)[ \t]*["']?[^\s:"']+:[^\s"']"#),
        compile(#"\b(?:mysql|mysqldump|mysqladmin|mariadb|sshpass)\b[^\n]{0,200}?\s-p[ \t]*["']?[^\s"']"#),
        compile(#"\blogin\s+\S{1,100}\s+password\s+\S"#, options: .caseInsensitive),
    ]
    private static let urlParamRegex = compile(
        #"[?&#](?:[A-Za-z0-9_.-]{0,40}[_.-])?(?:token|apikey|key|password|pwd|secret|sig|signature|auth|code|session|sessionid|sid|jwt)=[^&\s#]+"#,
        options: .caseInsensitive
    )
    /// Addresses that let anyone who has them post messages.
    private static let webhookRegex = compile(
        #"(?:hooks\.slack\.com/|discord(?:app)?\.com/api/webhooks/|webhook\.office\.com/)"#, options: .caseInsensitive
    )
    private static let authHeaderRegex = compile(
        #"(?:^|[^A-Za-z0-9])(?:Bearer|Basic)[ \t]+\S{16,}"#,
        options: .caseInsensitive
    )
    private static let labelledSecretRegex = compile(
        #"(?:(?:^|[^A-Za-z0-9])(?i:password|passwd|pwd|passcode|passphrase|pass|pin|otp|cvv|secret|token|api[\s_-]?key|access[\s_-]?key|private[\s_-]?key|client[\s_-]?secret|credentials|passkey|(?:wi-?fi|network|recovery|backup|encryption|security|license)[\s_-](?:key|code|phrase)|seed[\s_-]phrase|contraseña|passwort|mot[\s_-]+de[\s_-]+passe|senha)|[a-z](?:Password|Passwd|Pwd|Passcode|Passphrase|Pass|PIN|Pin|OTP|Otp|CVV|Cvv|Secret|Token|ApiKey|AccessKey|PrivateKey|ClientSecret|Credentials)|[A-Za-z0-9](?:PASSWORD|PASSWD|PWD|PASSPHRASE|SECRET|TOKEN|APIKEY|password|passwd|passphrase))(?:s|[_-][A-Za-z0-9_-]{0,20})?["']?(?:[ \t]*(?:[:=→|\t]|=>|->|[-–—][ \t])[ \t]*(?:\r?\n[ \t]*)?|[ \t]+(?i:is)[ \t]+|[ \t]*\r?\n[ \t]*)["']?[^\s"']+"#
    )
    /// "password hunter2": no separator, but the next word has a digit.
    private static let labelThenDigitsRegex = compile(
        #"(?i)(?:^|[^A-Za-z0-9])(?:password|passwd|pwd|passcode|passphrase|pin|otp|cvv)[ \t]+[^\s\d]{0,64}\d"#
    )
    private static let labelRegex = compile(
        #"(?i)(?:^|[^a-z])(?:password|passwd|pwd|passcode|passphrase|pin|otp|cvv|secret|token|credentials?|login|api[ _-]?key|contraseña|passwort|senha)(?![a-z])"#
    )
    private static let emailRegex = compile(#"^[^\s@]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$"#)
    private static let codeName = #"(?:\b(?:otp|2fa|passcode)\b|\bone[- ]time\b|\b(?:verification|security|login|access|backup|recovery) codes?\b)"#
    private static let codeNumber = #"(?<!\d)\d{3,4}[ -]?\d{1,4}(?!\d)"#
    private static let codeAfterNameRegex = compile("(?i)" + codeName + #"[\s\S]{0,60}?"# + codeNumber)
    private static let codeBeforeNameRegex = compile("(?i)" + codeNumber + #"[\s\S]{0,60}?"# + codeName)
    /// "Use 4829 as the PIN": closer together, because "pin" is also an ordinary word.
    private static let numberThenPinRegex = compile(#"(?i)(?<!\d)\d{4,8}(?!\d)[^.\n]{0,12}\bpin\b"#)
    private static let cardCandidateRegex = compile(#"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)"#)

    private static let trailingPunctuation: Set<Character> = [".", ",", ":", ";"]
    private static let specialPasswordChars: Set<Character> = ["!", "@", "#", "$", "%", "^", "&", "*", "?", "~", "+"]
    private static let forbiddenPasswordChars: Set<Character> = ["(", ")", "[", "]", "{", "}", "<", ">", "\"", "'", "=", ";", "/"]

    static func canShare(_ item: ClipItem) -> Bool {
        if item.isPrivate == true {
            return false
        }

        if !item.isWebNote,
           let trimmedText = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedText.isEmpty,
           !trimmedText.contains(where: \.isWhitespace) {
            // Single words are nearly always passwords, codes, or PINs unless they are plain HTTP(S) links.
            guard isHTTPURL(trimmedText) else {
                return false
            }
        }

        // The label and the password can be in different fields: an item renamed "Gmail password".
        if [item.customName, item.note].contains(where: { $0.map { hasMatch(labelRegex, in: $0) } ?? false }) {
            return false
        }
        let text = normalized(item.text ?? "")
        if isShortLogin(text) || isRecoveryPhrase(text) { return false }
        // Not for web notes: search pages have long tracking codes in their address.
        if !item.isWebNote, hasPrivateLink(text) { return false }

        let fields = [item.text, item.note, item.customName, item.autoTitle, item.pageTitle, item.pageURL]
        for field in fields {
            guard let field, !field.isEmpty else { continue }
            if containsSecret(normalized(field)) {
                return false
            }
        }

        return true
    }

    /// Up to three words, one of them mixing letters and digits, such as a name and its password.
    private static func isShortLogin(_ text: String) -> Bool {
        let words = text.split(maxSplits: 3, whereSeparator: \.isWhitespace)
        guard words.count <= 3 else { return false }
        return words.contains { word in
            word.count >= 6 && word.contains(where: \.isLetter) && word.contains(where: \.isNumber)
                && !isHTTPURL(String(word)) && !hasMatch(emailRegex, in: String(word))
        }
    }

    /// Copied web pages and tables use other spaces and invisible characters that would hide a label.
    private static func normalized(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x200B...0x200F, 0x2060, 0xFEFF, 0x00AD: continue
            case 0xFF1A: result.unicodeScalars.append(":")
            case 0x09, 0x0A, 0x0D: result.unicodeScalars.append(scalar)
            default: result.unicodeScalars.append(scalar.properties.isWhitespace ? " " : scalar)
            }
        }
        return result
    }

    /// A crypto wallet's recovery phrase: 12 to 24 short lowercase words and nothing else.
    private static func isRecoveryPhrase(_ text: String) -> Bool {
        let words = text.split(maxSplits: 24, whereSeparator: \.isWhitespace)
        return [12, 15, 18, 21, 24].contains(words.count)
            && words.allSatisfy { (3...8).contains($0.count) && $0.allSatisfy { ("a"..."z").contains($0) } }
    }

    /// A link with a long random part, such as a shared file: whoever has the link can open it.
    private static func hasPrivateLink(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).contains { word in
            word.contains("://") && word.split(whereSeparator: { "/?&=#.:".contains($0) }).contains {
                $0.count >= 24 && !$0.contains("-") && isRandomKeyWord($0)
            }
        }
    }

    private static func containsSecret(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)

        if hasMatch(privateKeyRegex, in: text, range: range)
            || hasMatch(knownKeyRegex, in: text, range: range)
            || hasMatch(awsSecretRegex, in: text, range: range)
            || hasMatch(urlCredentialsRegex, in: text, range: range)
            || commandSecretRegexes.contains(where: { hasMatch($0, in: text, range: range) })
            || hasMatch(urlParamRegex, in: text, range: range)
            || hasMatch(webhookRegex, in: text, range: range)
            || hasMatch(authHeaderRegex, in: text, range: range)
            || hasMatch(labelledSecretRegex, in: text, range: range)
            || hasMatch(labelThenDigitsRegex, in: text, range: range)
            || hasMatch(codeAfterNameRegex, in: text, range: range)
            || hasMatch(numberThenPinRegex, in: text, range: range)
            || hasMatch(codeBeforeNameRegex, in: text, range: range) {
            return true
        }

        if containsSecretToken(text) {
            return true
        }

        return containsLuhnCardNumber(in: text, range: range)
    }

    private static func containsSecretToken(_ text: String) -> Bool {
        for rawWord in text.split(whereSeparator: \.isWhitespace) {
            var word = rawWord
            while let last = word.last, trailingPunctuation.contains(last) {
                word = word.dropLast()
            }
            let count = word.count
            if count >= 8 && count <= 128 && isMixedPasswordWord(word) {
                return true
            }
            if count >= 24 && isRandomKeyWord(word) {
                return true
            }
        }
        return false
    }

    private static func isMixedPasswordWord(_ word: Substring) -> Bool {
        var hasLetter = false
        var hasDigit = false
        var hasSpecial = false

        for ch in word {
            if forbiddenPasswordChars.contains(ch) {
                return false
            }
            if ch.isLetter { hasLetter = true }
            if ch.isNumber { hasDigit = true }
            if specialPasswordChars.contains(ch) { hasSpecial = true }
        }

        return hasLetter && hasDigit && hasSpecial && !hasMatch(emailRegex, in: String(word))
    }

    private static func isRandomKeyWord(_ word: Substring) -> Bool {
        var hasLetter = false
        var digitCount = 0

        for ch in word {
            guard ch.isASCII else { return false }
            if ch.isLetter {
                hasLetter = true
            } else if ch.isNumber {
                digitCount += 1
            } else if ch != "-" && ch != "_" {
                return false
            }
        }

        return hasLetter && digitCount >= 3
    }

    private static func containsLuhnCardNumber(in text: String, range: NSRange) -> Bool {
        let matches = cardCandidateRegex.matches(in: text, range: range)
        for match in matches {
            guard let swiftRange = Range(match.range, in: text) else { continue }
            let digits = text[swiftRange].compactMap { ch -> Int? in
                guard ch.isASCII, let value = ch.wholeNumberValue else { return nil }
                return value
            }
            guard (13...19).contains(digits.count), passesLuhn(digits) else { continue }
            return true
        }
        return false
    }

    private static func passesLuhn(_ digits: [Int]) -> Bool {
        var sum = 0
        var shouldDouble = false
        for digit in digits.reversed() {
            var value = digit
            if shouldDouble {
                value *= 2
                if value > 9 {
                    value -= 9
                }
            }
            sum += value
            shouldDouble.toggle()
        }
        return sum % 10 == 0
    }

    private static func isHTTPURL(_ candidate: String) -> Bool {
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !(components.host ?? "").isEmpty else {
            return false
        }
        return true
    }

    private static func hasMatch(_ regex: NSRegularExpression, in text: String, range: NSRange) -> Bool {
        regex.firstMatch(in: text, range: range) != nil
    }

    private static func hasMatch(_ regex: NSRegularExpression, in text: String) -> Bool {
        hasMatch(regex, in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func compile(
        _ pattern: String,
        options: NSRegularExpression.Options = []
    ) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            fatalError("Invalid SecretFilter regex: \(error)")
        }
    }
}
