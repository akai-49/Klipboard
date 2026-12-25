import SwiftUI

struct ConnectSettings: View {
    @AppStorage(Prefs.Key.browserNotes) private var browserNotes = false
    @AppStorage(Prefs.Key.aiAccess) private var aiAccess = false
    @AppStorage(Prefs.Key.aiReadHistory) private var aiReadHistory = false
    @AppStorage(Prefs.Key.aiAddNotes) private var aiAddNotes = false

    @State private var installedBrowsers: [String] = []
    @State private var browserError: String?
    @State private var revertingBrowserNotes = false
    @State private var appStates: [AIApp: AIConnector.State] = [:]
    @State private var appErrors: [AIApp: String] = [:]

    private var executableURL: URL {
        Bundle.main.executableURL ?? URL(fileURLWithPath: ProcessInfo.processInfo.arguments[0])
    }

    private var browserConnector: BrowserConnector {
        BrowserConnector(home: FileManager.default.homeDirectoryForCurrentUser, executable: executableURL)
    }

    private var aiConnector: AIConnector {
        AIConnector(home: FileManager.default.homeDirectoryForCurrentUser, executable: executableURL)
    }

    var body: some View {
        Form {
            browserSection
            aiAccessSection
            aiAppsSection
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
    }

    private var browserSection: some View {
        Section("Browser notes") {
            Toggle("Save notes from browsers", isOn: $browserNotes)
                .onChange(of: browserNotes) {
                    if browserNotes {
                        do {
                            try browserConnector.connect()
                            browserError = nil
                        } catch {
                            browserError = error.localizedDescription
                            revertingBrowserNotes = true
                            browserNotes = false
                        }
                    } else if revertingBrowserNotes {
                        revertingBrowserNotes = false
                    } else {
                        browserConnector.disconnect()
                    }
                }

            if let browserError {
                Text(browserError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if installedBrowsers.isEmpty {
                note("No supported browsers found.")
            } else {
                note("Browsers found: \(installedBrowsers.joined(separator: ", "))")
            }

            HStack(spacing: 12) {
                if let url = URL(string: "https://klipboard-beryl.vercel.app/#browser") {
                    Link("Get the extension", destination: url)
                }
                Spacer()
                Button("Copy Safari Bookmark") {
                    PasteboardWriter.writeString(NoteLink.bookmark)
                }
            }
        }
    }

    private var aiAccessSection: some View {
        Section("AI access") {
            Toggle("Let AI apps read my notes", isOn: $aiAccess)
                .onChange(of: aiAccess) {
                    if !aiAccess {
                        aiReadHistory = false
                        aiAddNotes = false
                    }
                }
            Toggle("Also let them read my clipboard history", isOn: $aiReadHistory)
                .disabled(!aiAccess)
            Toggle("Let them add notes", isOn: $aiAddNotes)
                .disabled(!aiAccess)

            note("When an AI app reads a note, that text goes to the company behind the app, such as Anthropic, OpenAI or Google. Klipboard hides single words and anything that looks like a password, code or key. It can't recognize every password, so keep clipboard history off if you copy sensitive text.")
        }
    }

    private var aiAppsSection: some View {
        let foundApps = AIApp.allCases.filter { (appStates[$0] ?? .notFound) != .notFound }

        return Section {
            if foundApps.isEmpty {
                note("No supported AI apps found.")
            } else {
                ForEach(foundApps) { app in
                    appRow(for: app, state: appStates[app] ?? .notFound)
                }
            }
        } header: {
            Text("AI apps")
        } footer: {
            note("After connecting, quit the app with ⌘Q, then open it again. Closing its window is not enough.")
        }
    }

    private func appRow(for app: AIApp, state: AIConnector.State) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(app.title)
                Spacer()
                switch state {
                case .off:
                    Button("Connect") { connect(app) }
                        .disabled(!aiAccess)
                case .connected:
                    Button("Disconnect") { disconnect(app) }
                case .moved:
                    Button("Reconnect") { connect(app) }
                        .disabled(!aiAccess)
                    Button("Disconnect") { disconnect(app) }
                case .manual:
                    Button("Copy Steps") {
                        PasteboardWriter.writeString(aiConnector.manualSteps(app))
                    }
                case .notFound:
                    EmptyView()
                }
            }

            if let error = appErrors[app] {
                HStack(spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Spacer()
                    Button("Copy Steps") {
                        PasteboardWriter.writeString(aiConnector.manualSteps(app))
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func refresh() {
        installedBrowsers = browserConnector.installed
        var states: [AIApp: AIConnector.State] = [:]
        for app in AIApp.allCases {
            states[app] = aiConnector.state(app)
        }
        appStates = states
    }

    private func connect(_ app: AIApp) {
        do {
            try aiConnector.connect(app)
            appErrors[app] = nil
        } catch {
            appErrors[app] = error.localizedDescription
        }
        appStates[app] = aiConnector.state(app)
    }

    private func disconnect(_ app: AIApp) {
        do {
            try aiConnector.disconnect(app)
            appErrors[app] = nil
        } catch {
            appErrors[app] = error.localizedDescription
        }
        appStates[app] = aiConnector.state(app)
    }
}
