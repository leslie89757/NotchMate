import SwiftUI

/// Streaming result card for the bundled local model, shown over the open notch.
struct LocalAIOverlay: View {
    @ObservedObject private var model = LocalModelService.shared

    var body: some View {
        if model.isShowing {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.green)
                    Text(model.title)
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if model.isLoading || model.isRunning {
                        ProgressView()
                            .controlSize(.mini)
                    }
                    Button {
                        model.copyResult()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.plain)
                    .disabled(model.output.isEmpty)
                    .help("Copy")
                    Button {
                        model.close()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Close")
                }
                .foregroundStyle(.white.opacity(0.85))

                if let error = model.errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                } else {
                    ScrollView {
                        Text(displayText)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.9))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.94))
            .transition(.opacity)
        }
    }

    private var displayText: String {
        if !model.output.isEmpty { return model.output }
        return model.isLoading ? String(localized: "Loading local model…") : "…"
    }
}
