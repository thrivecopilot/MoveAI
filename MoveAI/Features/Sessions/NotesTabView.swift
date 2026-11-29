//
//  NotesTabView.swift
//  MoveAI
//
//  Notes tab: session notes edit/view.
//

import SwiftUI

struct NotesTabView: View {
    @Environment(\.colorScheme) private var colorScheme

    @Binding var notes: String
    @Binding var isEditing: Bool
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    CoachEyebrow(text: "Session Log")
                    Text("Notes")
                        .font(CoachTheme.Typography.title)
                        .accessibilityIdentifier(AccessibilityID.Notes.header)
                }
                Spacer()
                Button(isEditing ? "Save" : "Edit") {
                    if isEditing {
                        onSave()
                        CoachHaptics.success()
                    } else {
                        CoachHaptics.selection()
                    }
                    withAnimation(CoachTheme.Motion.quick) {
                        isEditing.toggle()
                    }
                }
                .font(CoachTheme.Typography.meta.weight(.bold))
                .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                .accessibilityIdentifier(AccessibilityID.Notes.editButton)
            }

            if isEditing {
                TextField("Log cues, load, RPE, or how this set felt…", text: $notes, axis: .vertical)
                    .font(CoachTheme.Typography.body)
                    .lineLimit(4...8)
                    .padding(12)
                    .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(CoachTheme.Palette.accent.opacity(0.45), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier(AccessibilityID.Notes.textField)
            } else {
                Text(notes.isEmpty ? "No notes added yet. Tap Edit to record weight, cues, or how this set felt." : notes)
                    .font(CoachTheme.Typography.body)
                    .foregroundColor(notes.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier(AccessibilityID.Notes.notesText)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Notes.root)
    }
}

#if DEBUG
#Preview("Notes tab") {
    NotesTabView(
        notes: .constant("Preview notes for this session."),
        isEditing: .constant(false),
        onSave: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Notes tab (editing)") {
    NotesTabView(
        notes: .constant(""),
        isEditing: .constant(true),
        onSave: {}
    )
    .preferredColorScheme(.dark)
}
#endif
