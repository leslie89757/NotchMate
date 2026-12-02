import AppKit
import Foundation

/// A single focus/pomodoro countdown that keeps running in the closed notch.
final class FocusTimer: ObservableObject {
    static let shared = FocusTimer()

    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var justFinished = false

    private var endDate: Date?
    private var timer: Timer?
    private var resetTask: Task<Void, Never>?

    var progress: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, 1 - remaining / total))
    }

    var remainingText: String {
        let seconds = max(0, Int(remaining.rounded(.up)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func start(minutes: Int) {
        guard minutes > 0 else { return }
        total = TimeInterval(minutes * 60)
        remaining = total
        endDate = Date().addingTimeInterval(total)
        isPaused = false
        isRunning = true
        justFinished = false
        schedule()
    }

    func pause() {
        guard isRunning, !isPaused, let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        isPaused = true
        timer?.invalidate()
        timer = nil
    }

    func resume() {
        guard isPaused else { return }
        endDate = Date().addingTimeInterval(remaining)
        isPaused = false
        schedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
        isPaused = false
        justFinished = false
        remaining = 0
        total = 0
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            finish()
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
        isPaused = false
        remaining = 0
        justFinished = true
        NSSound(named: NSSound.Name("Glass"))?.play()

        resetTask?.cancel()
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.justFinished = false }
        }
    }
}
