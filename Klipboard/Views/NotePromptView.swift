import AppKit
import SwiftUI

@MainActor
final class NotePromptModel: ObservableObject {
    @Published var savedNote: SavedNote?
    @Published var noteText: String = ""
}

struct NotePromptView: View {
    @ObservedObject var model: NotePromptModel
    let onSave: (SavedNote) -> Void
    let onCancel: () -> Void

    @FocusState private var isNoteFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let note = model.savedNote {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: note.pageTitle ?? note.pageURL)
                        .font(.headline)
                        .lineLimit(2)
                    Text(verbatim: note.pageURL)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if !note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(verbatim: note.text)
                        .font(.body)
                        .lineLimit(5)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

            TextField("Add a note (optional)", text: $model.noteText)
                .textFieldStyle(.roundedBorder)
                .focused($isNoteFocused)
                .onSubmit {
                    save()
                }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    save()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440, height: 290)
        .onAppear {
            isNoteFocused = true
        }
        .onChange(of: model.savedNote?.id) {
            isNoteFocused = true
        }
    }

    private func save() {
        guard var note = model.savedNote else { return }
        let trimmed = model.noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        note.note = trimmed.isEmpty ? nil : trimmed
        onSave(note)
    }
}
