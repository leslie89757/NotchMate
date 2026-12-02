import SwiftUI

/// Focus/pomodoro tab: pick a length, run the countdown, and it keeps going in the closed notch.
struct FocusView: View {
    @ObservedObject private var timer = FocusTimer.shared
    @State private var minutes: Int = 25

    private let presets = [25, 45, 60]

    var body: some View {
        HStack(spacing: 26) {
            ring

            VStack(alignment: .leading, spacing: 10) {
                if timer.isRunning || timer.isPaused {
                    HStack(spacing: 8) {
                        primaryButton(
                            timer.isPaused ? "Resume" : "Pause",
                            icon: timer.isPaused ? "play.fill" : "pause.fill"
                        ) {
                            if timer.isPaused {
                                timer.resume()
                            } else {
                                timer.pause()
                            }
                        }
                        secondaryButton("Stop", icon: "stop.fill") {
                            timer.stop()
                        }
                    }
                    Text("Timer keeps running when the notch is closed")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: 220, alignment: .leading)
                } else {
                    Text("Minutes")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.4))
                    presetPicker
                    primaryButton("Start", icon: "play.fill") {
                        timer.start(minutes: minutes)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 6)
            Circle()
                .trim(from: 0, to: (timer.isRunning || timer.isPaused) ? timer.progress : 0)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text(displayTime)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(statusLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(width: 118, height: 118)
    }

    private var presetPicker: some View {
        HStack(spacing: 4) {
            ForEach(presets, id: \.self) { preset in
                Button {
                    minutes = preset
                } label: {
                    Text("\(preset)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 40)
                        .padding(.vertical, 6)
                        .foregroundStyle(minutes == preset ? Color.white : Color.white.opacity(0.45))
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(minutes == preset ? Color.white.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    private var displayTime: String {
        if timer.isRunning || timer.isPaused {
            return timer.remainingText
        }
        return String(format: "%d:00", minutes)
    }

    private var statusLabel: LocalizedStringKey {
        if timer.isPaused { return "Paused" }
        if timer.isRunning { return "Focusing" }
        return "Ready"
    }

    private func primaryButton(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.green))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
