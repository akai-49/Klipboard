import SwiftUI

struct AISettings: View {
    @AppStorage(Prefs.Key.aiActions) private var aiActions = true
    @AppStorage(Prefs.Key.autoTitles) private var autoTitles = true
    @State private var problem: String?

    var body: some View {
        Form {
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle")
                }
            }
            Section("Apple Intelligence") {
                Toggle("Show AI actions", isOn: $aiActions)
                note("Fix grammar, rewrite, shorten or summarize an item from its right-click menu. AI can make mistakes, so you always see the result before it is pasted.")
                Toggle("Title items automatically", isOn: $autoTitles)
                note("Gives long text and images a short title, and saves topic words so search can find items by meaning. Turning this off removes them.")
            }
            .disabled(problem != nil)
            Section("Privacy") {
                note("Apple Intelligence features run on this Mac. Nothing is sent to other AI apps unless you turn that on in Connect. Translation may ask to download a language from Apple first.")
            }
        }
        .formStyle(.grouped)
        .onAppear { problem = TextModel.onDevice.problem() }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}
