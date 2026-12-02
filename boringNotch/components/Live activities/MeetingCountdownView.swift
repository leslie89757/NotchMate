import SwiftUI

/// Closed-notch countdown for the next calendar event.
struct MeetingCountdownView: View {
    @ObservedObject private var monitor = UpcomingEventMonitor.shared

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.green)
            Text(monitor.relativeText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if let event = monitor.nextEvent, !event.title.isEmpty {
                Text(event.title)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(maxWidth: 110, alignment: .leading)
            }
        }
        .padding(.horizontal, 8)
    }
}
