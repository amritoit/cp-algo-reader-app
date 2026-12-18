import SwiftUI

struct StudyNoteEditorSheet: View {
    let title: String
    let subtitle: String
    @State var noteText: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)

                TextEditor(text: $noteText)
                    .font(.body)
                    .padding(8)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.quaternary, lineWidth: 1)
                    )
                    .padding(.horizontal)
                    .overlay(alignment: .topLeading) {
                        if noteText.isEmpty {
                            Text("Write complexity notes, edge cases, or templates for quick offline review…")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 28)
                                .padding(.top, 16)
                                .allowsHitTesting(false)
                        }
                    }

                Spacer(minLength: 0)
            }
            .navigationTitle("Study Note")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(noteText.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 340)
        #endif
    }
}
