import SwiftUI

/// "14:30  Standup", with edit and delete on hover, or an inline editor for
/// the time and title.
struct MeetingRowView: View {
    let meeting: Meeting
    let isPast: Bool
    let isEditing: Bool
    let onBeginEdit: () -> Void
    /// Return false to keep the editor open (e.g. empty title rejected).
    let onCommit: (_ title: String, _ time: Date) -> Bool
    let onCancel: () -> Void
    let onDelete: () -> Void

    @State private var rowHovered = false
    @State private var deleteHovered = false
    @State private var titleDraft = ""
    @State private var timeDraft = Date()
    @FocusState private var titleFocused: Bool

    var body: some View {
        Group {
            if isEditing { editor } else { display }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(rowHovered && !isEditing ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { rowHovered = $0 }
    }

    private var display: some View {
        HStack(spacing: 10) {
            Text(meeting.start, format: .dateTime.hour().minute())
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(meeting.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(meeting.title)
                .frame(maxWidth: .infinity, alignment: .leading)
            if rowHovered {
                Button(action: onBeginEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Edit")
                .accessibilityLabel("Edit “\(meeting.title)”")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 13))
                        .dangerHover(deleteHovered)
                }
                .buttonStyle(.plain)
                .onHover { deleteHovered = $0 }
                .help("Delete")
                .accessibilityLabel("Delete “\(meeting.title)”")
            }
        }
        .opacity(isPast ? Theme.pastMeetingOpacity : 1)
        .onTapGesture(count: 2, perform: onBeginEdit)
        .contextMenu {
            Button("Edit", action: onBeginEdit)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    private var editor: some View {
        HStack(spacing: 6) {
            TimeEntryField(time: $timeDraft, onTabOut: { refocus($titleFocused) })
            TextField("Title", text: $titleDraft)
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .onSubmit(commit)
                .onExitCommand(perform: onCancel)
            Button(action: commit) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .help("Save (↩)")
            .accessibilityLabel("Save meeting")
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Cancel (esc)")
            .accessibilityLabel("Cancel edit")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.accentColor.opacity(0.55), lineWidth: 1))
        .padding(.horizontal, -6)
        .onAppear {
            titleDraft = meeting.title
            timeDraft = meeting.start
            titleFocused = true
        }
    }

    private func commit() {
        if !onCommit(titleDraft, timeDraft) { titleFocused = true }
    }
}
