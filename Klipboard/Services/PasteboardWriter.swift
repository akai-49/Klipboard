import AppKit

enum PasteboardWriter {
    /// Writes the item back to the pasteboard, preserving its native type unless `plainText`
    /// asks for text only (no fonts or colours). Images and files have no plain form.
    static func write(_ item: ClipItem, plainText: Bool = false, to pasteboard: NSPasteboard = .general) {
        if plainText, item.type.hasPlainText, let text = item.text {
            writeString(text, to: pasteboard)
            return
        }
        pasteboard.clearContents()
        switch item.type {
        case .text, .url:
            pasteboard.setString(item.text ?? "", forType: .string)
        case .rtf:
            if let data = item.payload {
                pasteboard.setData(data, forType: .rtf)
            }
            if let html = item.html {
                pasteboard.setData(html, forType: .html)
            }
            if let text = item.text {
                pasteboard.setString(text, forType: .string)
            }
        case .image:
            if let data = item.payload {
                if let bitmap = NSBitmapImageRep(data: data) {
                    // Only images saved by old versions can be something other than PNG.
                    let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
                    if let pngData = isPNG ? data : bitmap.representation(using: .png, properties: [:]) {
                        pasteboard.setData(pngData, forType: .png)
                    }
                    if let tiffData = bitmap.tiffRepresentation {
                        pasteboard.setData(tiffData, forType: .tiff)
                    }
                } else {
                    pasteboard.setData(data, forType: .png)
                }
            }
        case .file:
            let urls = item.pasteableFileURLs()
            if !urls.isEmpty {
                pasteboard.writeObjects(urls.map { $0 as NSURL })
                // Terminals only paste text, so a file alone pastes nothing there.
                if let paths = shellPaths(of: urls) {
                    pasteboard.setString(paths, forType: .string)
                }
            }
        case .color:
            if let data = item.payload {
                pasteboard.setData(data, forType: .init("com.apple.pasteboard.color"))
            }
            if let text = item.text {
                pasteboard.setString(text, forType: .string)
            }
        }
    }

    /// The paths as Terminal types them when files are dropped on it. Nil if one holds a line break
    /// or another control character, which a terminal could run.
    private static func shellPaths(of urls: [URL]) -> String? {
        let paths = urls.map(\.path)
        guard !paths.contains(where: { $0.rangeOfCharacter(from: .controlCharacters.union(.newlines)) != nil }) else { return nil }
        let plain = CharacterSet.alphanumerics.union(.init(charactersIn: "/._-+@%:,="))
        return paths.map { path in
            path.unicodeScalars.map { plain.contains($0) || !$0.isASCII ? String($0) : "\\\($0)" }.joined()
        }.joined(separator: " ")
    }

    static func writeString(_ string: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    /// Synthetic key events are silently dropped without Accessibility permission.
    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Waits (up to ~1s) for `app` to become active and the shortcut's modifier keys to be
    /// released, then sends ⌘V. A still-held ⌃⌥ would otherwise turn it into ⌃⌥⌘V.
    static func paste(into app: NSRunningApplication?, attempts: Int = 50) {
        let ready = (app == nil || app?.isActive == true) && !modifiersHeld
        if ready || attempts == 0 {
            // Small grace period so the app's key window is ready for input.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { simulatePaste() }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            paste(into: app, attempts: attempts - 1)
        }
    }

    private static var modifiersHeld: Bool {
        !CGEventSource.flagsState(.hidSystemState)
            .intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty
    }

    /// Simulates ⌘V so the copied item lands in whatever app was frontmost.
    static func simulatePaste() {
        // combinedSessionState + explicit flags so a still-held ⌥ (from ⌥V) doesn't leak in.
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true) // 'v'
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }
}
