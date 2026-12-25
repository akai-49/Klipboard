import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import Sparkle
import SwiftUI

@MainActor
final class AppCoordinator: NSObject, ObservableObject, NSWindowDelegate {
    let store = ClipboardStore()
    let snippets = SnippetStore()
    let viewModel: ClipboardViewModel
    let hotkey = GlobalHotkey()
    let updaterController: SPUStandardUpdaterController
    let updaterModel: UpdaterSettingsModel
    private var panel: FloatingPanel?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var notePromptWindow: NSWindow?
    private let notePromptModel = NotePromptModel()
    private var hasPromptedOnLaunch = false
    private var previousApp: NSRunningApplication?
    /// False when the panel was opened from Klipboard's own Settings, which should then stay in front.
    private var openedOverAnotherApp = false
    private var statusItem: NSStatusItem?
    private var panelKeyMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private var activeShortcuts: [KeyCombo?] = []
    private let noteInbox = NoteInbox()

    /// ANSI 1…9 key codes, in order.
    private static let digitKeyCodes: [UInt16] = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ].map { UInt16($0) }

    override init() {
        viewModel = ClipboardViewModel(store: store, snippets: snippets)
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        updaterController = controller
        updaterModel = UpdaterSettingsModel(updater: controller.updater)
        super.init()
        viewModel.onRestoreFocus = { [weak self] in
            self?.restorePreviousAppFocus()
        }
        viewModel.onAccessibilityNeeded = { [weak self] in
            self?.showWelcomeWindow(reason: .accessibilityNeeded)
        }
    }

    func start() {
        setupStatusItem()
        hotkey.onTrigger = { [weak self] action in self?.perform(action) }
        startHotkeys()

        // Any setting change (Settings window, pause toggle) re-applies here.
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySettings() }
            .store(in: &cancellables)

        viewModel.$pasteStack
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshStatusItem() }
            .store(in: &cancellables)

        // First run: enable launch-at-login and show the welcome window once. Later launches
        // (e.g. at login) stay silent in the menu bar unless accessibility is missing.
        let defaults = UserDefaults.standard
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isTestHost {
            let isFirstLaunch = !defaults.bool(forKey: "didFirstLaunch")
            if isFirstLaunch {
                defaults.set(true, forKey: "didFirstLaunch")
                Prefs.hasCompletedWelcome = false
                LaunchAtLogin.setEnabled(true)
                rebuildMenu()
            } else if WelcomeLogic.shouldMigrateExistingUser(
                didFirstLaunch: defaults.bool(forKey: "didFirstLaunch"),
                hasCompletedWelcomeObject: defaults.object(forKey: Prefs.Key.hasCompletedWelcome)
            ) {
                // Existing user upgrade: do not show onboarding
                Prefs.hasCompletedWelcome = true
            }

            if let reason = WelcomeLogic.launchAction(
                hasCompletedWelcome: Prefs.hasCompletedWelcome,
                isAccessibilityTrusted: AXIsProcessTrusted()
            ) {
                if !hasPromptedOnLaunch {
                    hasPromptedOnLaunch = true
                    showWelcomeWindow(reason: reason)
                }
            }
            // After launch finishes: a modal alert here would hold it up.
            DispatchQueue.main.async { self.reportDamagedFiles() }

            connectBrowsers()
            drainNoteInbox()
            noteInbox.watch { [weak self] in
                MainActor.assumeIsolated { self?.drainNoteInbox() }
            }
        }
    }

    /// Browsers start Klipboard from a saved path, which is wrong after the app is moved.
    private func connectBrowsers() {
        guard Prefs.browserNotes, let executable = Bundle.main.executableURL else { return }
        do {
            try BrowserConnector(home: FileManager.default.homeDirectoryForCurrentUser, executable: executable).connect()
        } catch {
            NSLog("Klipboard: could not connect browsers: \(error)")
        }
    }

    private func drainNoteInbox() {
        noteInbox.empty { savedNotes in
            for savedNote in savedNotes {
                if let item = savedNote.item {
                    viewModel.addWebNote(item)
                }
            }
            store.waitForHistorySave()
        }
    }

    private func reportDamagedFiles() {
        let files = [store.damagedFile, snippets.damagedFile].compactMap { $0 }
        guard !files.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Some of your saved clipboard data couldn't be read"
        alert.informativeText = "Klipboard started without it. The damaged file and your saved images were kept in case they can be recovered."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Show in Finder")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    private func startHotkeys() {
        activeShortcuts = HotkeyAction.allCases.map(Prefs.shortcut(for:))
        hotkey.start()
    }

    private func applySettings() {
        if HotkeyAction.allCases.map(Prefs.shortcut(for:)) != activeShortcuts {
            startHotkeys()
        }
        viewModel.applySettings()
        refreshStatusItem()
    }

    private func perform(_ action: HotkeyAction) {
        switch action {
        case .openPanel: togglePanel()
        case .pasteNext: viewModel.pasteNextFromStack()
        case .togglePasteStack: viewModel.togglePasteStack()
        case .togglePause: Prefs.isPaused.toggle()
        }
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        refreshStatusItem()
    }

    private func refreshStatusItem() {
        guard let button = statusItem?.button else { return }
        let paused = Prefs.isPaused
        let image = NSImage(
            systemSymbolName: paused ? "pause.circle" : "clipboard",
            accessibilityDescription: paused ? "Klipboard (paused)" : "Klipboard"
        )
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeft
        let stack = viewModel.pasteStack
        button.title = stack.isActive ? " \(stack.queue.count)" : ""
        let open = Prefs.shortcut(for: .openPanel).map { " (\($0.display))" } ?? ""
        button.toolTip = paused ? "Klipboard — recording paused" : "Klipboard\(open)"
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        menu.addItem(item("Open Clipboard History", #selector(handleOpenPanel), action: .openPanel))
        menu.addItem(.separator())

        let stack = viewModel.pasteStack
        let stackTitle = stack.isActive
            ? "Stop Paste Stack (\(stack.queue.count) to paste)"
            : "Start Paste Stack"
        menu.addItem(item(stackTitle, #selector(handleTogglePasteStack), action: .togglePasteStack))
        if stack.isActive {
            let next = item("Paste Next", #selector(handlePasteNext), action: .pasteNext)
            next.isEnabled = !stack.queue.isEmpty
            menu.addItem(next)
        }

        menu.addItem(item(
            Prefs.isPaused ? "Resume Klipboard" : "Pause Klipboard",
            #selector(handleTogglePause),
            action: .togglePause
        ))
        menu.addItem(item("Clear History", #selector(handleClearHistory)))
        menu.addItem(.separator())

        let updateItem = NSMenuItem(
            title: "Check for Updates",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        updateItem.target = updaterController
        menu.addItem(updateItem)

        let settings = item("Settings", #selector(handleOpenSettings))
        settings.keyEquivalent = ","
        settings.keyEquivalentModifierMask = [.command]
        menu.addItem(settings)

        menu.addItem(item("Permissions", #selector(handleOpenPermissions)))

        let loginItem = item("Launch at Login", #selector(handleToggleLaunchAtLogin))
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        let quitItem = item("Quit Klipboard", #selector(handleQuit))
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = [.command]
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    /// Menu item that shows the action's recorded shortcut, if any.
    private func item(_ title: String, _ selector: Selector, action: HotkeyAction? = nil) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        menuItem.target = self
        if let action, let combo = Prefs.shortcut(for: action), combo.key.count == 1 {
            menuItem.keyEquivalent = combo.key.lowercased()
            menuItem.keyEquivalentModifierMask = combo.flags
        }
        return menuItem
    }

    @objc private func handleOpenPanel() { showPanel() }
    @objc private func handleTogglePasteStack() { viewModel.togglePasteStack() }
    @objc private func handlePasteNext() { viewModel.pasteNextFromStack() }
    @objc private func handleTogglePause() { Prefs.isPaused.toggle() }

    @objc private func handleClearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This can't be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Keep pinned and favorite items"
        alert.suppressionButton?.state = .on
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        viewModel.clearHistory(keepPinnedAndFavorites: alert.suppressionButton?.state == .on)
    }

    @objc private func handleOpenSettings() {
        panel?.dismiss()
        if settingsWindow == nil {
            let view = SettingsView(
                updaterModel: updaterModel,
                store: store,
                snippets: snippets,
                onOpenWelcome: { [weak self] in
                    self?.showWelcomeWindow(reason: .accessibilityNeeded)
                },
                onRecordingChange: { [weak self] recording in
                    guard let self else { return }
                    if recording { self.hotkey.stop() } else { self.startHotkeys() }
                }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Klipboard Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func handleToggleLaunchAtLogin() {
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
        rebuildMenu()
    }

    @objc private func handleOpenPermissions() {
        showWelcomeWindow(reason: Prefs.hasCompletedWelcome ? .accessibilityNeeded : .firstLaunch)
    }

    func showWelcomeWindow(reason: WelcomePromptReason = .firstLaunch) {
        panel?.dismiss()
        if welcomeWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 280),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.delegate = self
            welcomeWindow = window
        }
        welcomeWindow?.title = reason == .firstLaunch ? "Welcome to Klipboard" : "Accessibility Permission"
        let view = WelcomeView(
            reason: reason,
            onDone: { [weak self] in
                self?.closeWelcomeWindow()
            },
            onLaunchAtLoginChanged: { [weak self] in
                self?.rebuildMenu()
            }
        )
        welcomeWindow?.contentViewController = NSHostingController(rootView: view)
        welcomeWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    private func closeWelcomeWindow() {
        Prefs.hasCompletedWelcome = true
        if AXIsProcessTrusted() {
            startHotkeys()
        }
        guard let window = welcomeWindow else { return }
        welcomeWindow = nil
        window.close()
        window.contentViewController = nil
    }

    func promptToSave(_ note: SavedNote) {
        panel?.dismiss()
        let isOpen = notePromptWindow?.isVisible == true
        // Keep the user's in-progress note if a second link arrives while they are typing.
        if !(isOpen && !notePromptModel.noteText.isEmpty) {
            notePromptModel.savedNote = note
            notePromptModel.noteText = ""
        }
        if notePromptWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 290),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.title = "Save Web Note"
            window.delegate = self
            let view = NotePromptView(
                model: notePromptModel,
                onSave: { [weak self] saved in
                    if let item = saved.item {
                        self?.viewModel.addWebNote(item)
                    }
                    self?.closeNotePromptWindow()
                },
                onCancel: { [weak self] in
                    self?.closeNotePromptWindow()
                }
            )
            window.contentViewController = NSHostingController(rootView: view)
            window.center()
            notePromptWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        notePromptWindow?.makeKeyAndOrderFront(nil)
    }

    private func closeNotePromptWindow() {
        notePromptModel.noteText = ""
        notePromptModel.savedNote = nil
        guard let window = notePromptWindow else { return }
        notePromptWindow = nil
        window.close()
        window.contentViewController = nil
    }

    // MARK: NSWindowDelegate

    nonisolated func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            if let window = notification.object as? NSWindow, window === self.welcomeWindow {
                Prefs.hasCompletedWelcome = true
                if AXIsProcessTrusted() {
                    self.startHotkeys()
                }
                self.welcomeWindow?.contentViewController = nil
                self.welcomeWindow = nil
            } else if let window = notification.object as? NSWindow, window === self.notePromptWindow {
                self.notePromptModel.noteText = ""
                self.notePromptModel.savedNote = nil
                self.notePromptWindow?.contentViewController = nil
                self.notePromptWindow = nil
            }
        }
    }

    @objc private func handleQuit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: Panel

    func togglePanel() {
        if let panel, panel.isVisible {
            closePanel()
            return
        }
        showPanel()
    }

    /// Closes the panel without pasting and goes back to where the user was.
    private func closePanel() {
        panel?.dismiss()
        if openedOverAnotherApp { restorePreviousAppFocus() }
    }

    func showPanel() {
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = frontmost
            openedOverAnotherApp = true
        } else {
            openedOverAnotherApp = false
        }
        if panel == nil {
            panel = FloatingPanel(content: ClipboardPanelView(viewModel: viewModel, dismiss: { [weak self] in
                self?.panel?.dismiss()
            }))
            panel?.onDismiss = { [weak self] in
                self?.viewModel.finishDelete()
                self?.viewModel.ai.close()
            }
            installPanelKeyMonitor()
        }
        viewModel.selectedIndex = 0
        viewModel.ai.refresh()
        panel?.showCentered()
    }

    /// Keys the search field would otherwise swallow: Return (± plain-text modifier),
    /// quick paste digits, ⌘←/⌘→ for filters, ⌘⌫ delete, ⌘Z undo delete, ⌘C copy.
    private func installPanelKeyMonitor() {
        panelKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            return self.handlePanelKey(event, in: panel) ? nil : event
        }
    }

    private func handlePanelKey(_ event: NSEvent, in panel: FloatingPanel) -> Bool {
        // Leave keys alone while an input method is composing text.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        let flags = event.modifierFlags.intersection(KeyCombo.relevantFlags)
        let dismiss: () -> Void = { [weak self] in self?.panel?.dismiss() }

        if viewModel.ai.request != nil { return handleAIResultKey(event, flags: flags, in: panel, dismiss: dismiss) }

        switch Int(event.keyCode) {
        case kVK_Escape:
            closePanel()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let entry = viewModel.selectedEntry else { return true }
            viewModel.paste(entry, plainText: flags.contains(Prefs.plainTextModifier.flag), dismiss: dismiss)
            return true
        case kVK_LeftArrow where flags == .command, kVK_RightArrow where flags == .command:
            let all = ClipFilter.allCases
            let index = all.firstIndex(of: viewModel.filter) ?? 0
            let step = event.keyCode == UInt16(kVK_LeftArrow) ? -1 : 1
            viewModel.filter = all[(index + step + all.count) % all.count]
            return true
        case kVK_Delete where flags == .command:
            // Only the last delete can be undone, so holding the key must not run down the list.
            if !event.isARepeat, let entry = viewModel.selectedEntry { viewModel.delete(entry) }
            return true
        default:
            break
        }

        if flags == .command {
            // `characters` stays Latin while ⌘ is held, whatever the keyboard layout.
            switch event.characters?.lowercased() {
            case "z":
                return viewModel.undoDelete()
            case "c" where !Self.hasSelectedText(panel.firstResponder):
                if let entry = viewModel.selectedEntry { viewModel.copy(entry, dismiss: dismiss) }
                return true
            default:
                break
            }
        }

        if let digit = Self.digitKeyCodes.firstIndex(of: event.keyCode),
           flags == Prefs.quickPasteModifier.flag {
            if let entry = viewModel.entries[safe: digit] {
                viewModel.paste(entry, plainText: false, dismiss: dismiss)
            }
            return true
        }
        return false
    }

    /// While an AI result is open, Return and ⌘C use it instead of the item, and Esc closes only it.
    private func handleAIResultKey(
        _ event: NSEvent, flags: NSEvent.ModifierFlags, in panel: FloatingPanel, dismiss: () -> Void
    ) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            viewModel.pasteAIResult(dismiss: dismiss)
            return true
        case kVK_Escape:
            viewModel.ai.close()
            return true
        default:
            break
        }
        if flags == .command, event.characters?.lowercased() == "c", !Self.hasSelectedText(panel.firstResponder) {
            viewModel.copyAIResult(dismiss: dismiss)
            return true
        }
        // Any other key goes back to the list, except shortcuts such as ⌘A for the result's text.
        if !flags.contains(.command) { viewModel.ai.close() }
        return false
    }

    /// Whether ⌘C should copy text selected in the search field or preview instead of the item.
    static func hasSelectedText(_ responder: NSResponder?) -> Bool {
        if let editor = responder as? NSTextView { return editor.selectedRange().length > 0 }
        // SwiftUI's selectable text claims a selection after any click, so ask for the text itself.
        guard let source = responder?.validRequestor(forSendType: .string, returnType: nil) as? NSServicesMenuRequestor
        else { return false }
        let scratch = NSPasteboard.withUniqueName()
        defer { scratch.releaseGlobally() }
        guard source.writeSelection?(to: scratch, types: [.string]) == true else { return false }
        return scratch.string(forType: .string)?.isEmpty == false
    }

    @discardableResult
    private func restorePreviousAppFocus() -> NSRunningApplication? {
        // Hiding hands activation back immediately; activate() alone is async and can lag.
        NSApp.hide(nil)
        previousApp?.activate()
        return previousApp
    }
}
