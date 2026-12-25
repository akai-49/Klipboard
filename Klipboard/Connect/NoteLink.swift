import Foundation

/// Parses `klipboard://note` links and provides the Safari bookmarklet.
/// Not offered yet: untested in Safari. To turn it on, add the bookmark button to Settings → Connect
/// and the `klipboard` URL scheme to project.yml and build-release.sh.
enum NoteLink {
    static let bookmark =
        "javascript:(()=>{location.href='klipboard://note?url='+encodeURIComponent(location.href)+'&title='+encodeURIComponent(document.title)+'&text='+encodeURIComponent(String(getSelection()).slice(0,20000))})()"

    static func note(from url: URL) -> SavedNote? {
        guard url.scheme?.lowercased() == "klipboard",
              url.host?.lowercased() == "note",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        func value(_ name: String) -> String? {
            queryItems.first { $0.name == name }?.value
        }

        guard let pageURLString = value("url"),
              let pageURL = URL(string: pageURLString),
              let scheme = pageURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !(pageURL.host ?? "").isEmpty else {
            return nil
        }

        let rawTitle = value("title")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let pageTitle = (rawTitle?.isEmpty == false) ? rawTitle : nil
        let rawText = value("text") ?? ""
        let trimmedText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedText.isEmpty || pageTitle != nil else {
            return nil
        }

        return SavedNote(
            text: String(rawText.prefix(Prefs.maxTextLength)),
            note: nil,
            pageURL: pageURLString,
            pageTitle: pageTitle,
            browser: nil
        )
    }
}
