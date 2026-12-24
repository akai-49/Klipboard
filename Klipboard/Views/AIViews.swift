import SwiftUI
import Translation

/// "AI" and "Translate" menus for an item, used in its context menu and below its preview.
struct AIMenus: View {
    let entry: PanelEntry
    @ObservedObject var ai: AIActions
    /// Asks the user for their own instruction.
    let onCustom: (PanelEntry) -> Void

    var body: some View {
        if let text = entry.text {
            if ai.isReady {
                Menu {
                    ForEach(AIAction.menu, id: \.title) { action in
                        Button(action.title) { ai.run(action, on: text, source: entry.title) }
                    }
                    Divider()
                    Button("Custom…") { onCustom(entry) }
                } label: {
                    Label("AI", systemImage: "sparkles")
                }
            }
            if !ai.languages.isEmpty {
                Menu {
                    ForEach(ai.languages, id: \.minimalIdentifier) { language in
                        Button(TranslationLanguages.name(of: language)) {
                            ai.run(.translate(language), on: text, source: entry.title)
                        }
                    }
                } label: {
                    Label("Translate", systemImage: "translate")
                }
            }
        }
    }
}

/// Takes the preview's place while an AI action runs, and shows what it made.
struct AIResultView: View {
    let request: AIActions.Request
    @ObservedObject var ai: AIActions
    let paste: () -> Void
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Label(request.action.title, systemImage: symbol).font(.headline).lineLimit(2)
                Text(request.source).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            content
            Divider()
            HStack {
                if ai.result != nil {
                    Button("Paste", action: paste).buttonStyle(.borderedProminent).help("Paste (↩)")
                    Button("Copy", action: copy).help("Copy (⌘C)")
                }
                Spacer()
                Button(ai.state == .working ? "Cancel" : "Close") { ai.close() }.help("Close (Esc)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .leading) { Divider() }
        .modifier(TranslationRunner(request: request, ai: ai))
        .id(request.id)
    }

    @ViewBuilder
    private var content: some View {
        switch ai.state {
        case .working:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done(let text):
            ScrollView {
                Text(text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            Text("Check the result before you use it. The original is unchanged.")
                .font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var symbol: String {
        if case .translate = request.action { return "translate" }
        return "sparkles"
    }
}

/// Translates through a view, so macOS can offer to download a missing language.
private struct TranslationRunner: ViewModifier {
    let request: AIActions.Request
    let ai: AIActions

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *), case .translate(let language) = request.action {
            content.translationTask(source: TranslationLanguages.source(of: request.text), target: language) { session in
                do {
                    let answer = try await session.translate(request.text)
                    ai.finish(request, with: .done(answer.targetText))
                } catch {
                    ai.finish(request, with: .failed(error.localizedDescription))
                }
            }
        } else {
            content
        }
    }
}
