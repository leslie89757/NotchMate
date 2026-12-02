import Defaults
import EventKit
import Foundation

/// Tracks the next calendar event so the closed notch can show a countdown.
@MainActor
final class UpcomingEventMonitor: ObservableObject {
    static let shared = UpcomingEventMonitor()

    @Published private(set) var nextEvent: EventModel?
    @Published private(set) var isOngoing = false
    @Published private(set) var minutesUntilStart: Int = 0

    private var timer: Timer?
    private var lastRefresh: Date?

    private let leadTime: TimeInterval = 60 * 60

    private init() {
        recompute()
        Task { await refreshCalendarIfNeeded(force: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.recompute()
                await self?.refreshCalendarIfNeeded()
            }
        }
    }

    var isShowing: Bool {
        Defaults[.showMeetingCountdown] && nextEvent != nil
    }

    var relativeText: String {
        if isOngoing { return String(localized: "Now") }
        return "\(max(1, minutesUntilStart))m"
    }

    private func refreshCalendarIfNeeded(force: Bool = false) async {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let now = Date()
        if !force, let lastRefresh, now.timeIntervalSince(lastRefresh) < 300 { return }
        lastRefresh = now
        await CalendarManager.shared.updateCurrentDate(now)
        recompute()
    }

    private func recompute() {
        let now = Date()
        let upcoming = CalendarManager.shared.events
            .filter { event in
                guard case .event = event.type else { return false }
                return !event.isAllDay
                    && event.end > now
                    && event.start <= now.addingTimeInterval(leadTime)
            }
            .sorted { $0.start < $1.start }
            .first

        let ongoing = upcoming.map { $0.start <= now } ?? false
        let minutes = upcoming.map { max(0, Int(($0.start.timeIntervalSince(now) / 60).rounded(.up))) } ?? 0

        if nextEvent != upcoming { nextEvent = upcoming }
        if isOngoing != ongoing { isOngoing = ongoing }
        if minutesUntilStart != minutes { minutesUntilStart = minutes }
    }
}
