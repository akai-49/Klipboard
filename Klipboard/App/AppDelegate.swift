import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private var hasFinishedLaunching = false
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeEditMenu()
        coordinator.start()
        hasFinishedLaunching = true
        let urls = pendingURLs
        pendingURLs.removeAll()
        handleOpenURLs(urls)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if hasFinishedLaunching {
            handleOpenURLs(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    private func handleOpenURLs(_ urls: [URL]) {
        for url in urls {
            if let note = NoteLink.note(from: url) {
                coordinator.promptToSave(note)
            }
        }
    }

    /// Saving happens in the background; without this, quitting right after a change could lose it.
    func applicationWillTerminate(_ notification: Notification) {
        coordinator.store.waitForDisk()
    }

    /// Accessory apps have no visible menu bar, but text fields still need its
    /// key equivalents for ⌘C/⌘V/⌘A/⌘Z (search field, Settings, snippet editor).
    private static func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let root = NSMenuItem()
        root.submenu = edit
        let menu = NSMenu()
        menu.addItem(NSMenuItem()) // app menu slot
        menu.addItem(root)
        return menu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator.showPanel()
        return true
    }
}
