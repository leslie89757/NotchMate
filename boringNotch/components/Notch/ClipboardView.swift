import SwiftUI

/// Side panel that lists recent clipboard text; click an entry to put it back on the clipboard.
struct ClipboardView: View {
    @ObservedObject private var history = ClipboardHistory.shared

    @State private var actionTarget: ClipboardHistory.Entry?

    var body: some View {
        ZStack {
            content
            if let entry = actionTarget {
                actionOverlay(for: entry)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "doc.on.clipboard")
                    .foregroundStyle(.secondary)
                Text("Clipboard")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !history.entries.isEmpty {
                    Button {
                        history.clear()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear")
                }
            }

            if history.entries.isEmpty {
                Text("Copied text shows up here")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 4) {
                        ForEach(history.entries) { entry in
                            row(entry)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ entry: ClipboardHistory.Entry) -> some View {
        HStack(spacing: 4) {
            Button {
                history.copy(entry)
            } label: {
                HStack(spacing: 5) {
                    Text(entry.text.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 2)
                    if history.lastCopiedID == entry.id {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                actionTarget = entry
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("AI")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    private func actionOverlay(for entry: ClipboardHistory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                actionChip(.summarize, entry)
                actionChip(.translateToChinese, entry)
                actionChip(.translateToEnglish, entry)
            }
            HStack(spacing: 5) {
                actionChip(.polish, entry)
                actionChip(.explain, entry)
                Button {
                    actionTarget = nil
                } label: {
                    Text("Cancel")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12))
        )
    }

    private func actionChip(_ action: LocalModelService.Action, _ entry: ClipboardHistory.Entry) -> some View {
        Button {
            LocalModelService.shared.run(action, text: entry.text)
            actionTarget = nil
        } label: {
            Text(action.title)
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
    }
}
