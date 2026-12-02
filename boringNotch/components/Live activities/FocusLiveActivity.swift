import SwiftUI

/// Compact countdown that lives in the closed notch while a focus session runs.
struct FocusLiveActivity: View {
    @ObservedObject private var timer = FocusTimer.shared

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.15), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: timer.justFinished ? 1 : timer.progress)
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: timer.justFinished ? "checkmark" : "timer")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.green)
            }
            .frame(width: 22, height: 22)

            Text(timer.justFinished ? String(localized: "Done") : timer.remainingText)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
    }
}
