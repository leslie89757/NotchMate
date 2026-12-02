import Foundation

struct BatteryHistorySample: Codable {
    var t: Double
    var l: Double
    var w: Double
    var c: Double
    var v: Double
    var temp: Double?
}

enum BatteryMetric {
    case level, watts, current, voltage, temperature
}

struct HistoryPoint {
    var t: Double
    var v: Double
}

/// One sample a minute, appended to a JSONL file so the history survives relaunches.
final class BatteryHistoryStore: ObservableObject {
    static let shared = BatteryHistoryStore()

    @Published private(set) var samples: [BatteryHistorySample] = []

    private let retentionDays: TimeInterval = 30
    private let sampleInterval: TimeInterval = 60
    private var timer: Timer?

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("NotchMate", isDirectory: true)
            .appendingPathComponent("battery-history.jsonl")
    }

    private init() {
        load()
        record()
        timer = Timer.scheduledTimer(withTimeInterval: sampleInterval, repeats: true) { [weak self] _ in
            self?.record()
        }
    }

    /// Downsamples the requested window to at most `maxPoints` points for a sparkline.
    func series(_ metric: BatteryMetric, hours: Double, maxPoints: Int = 96) -> [HistoryPoint] {
        let cutoff = Date().timeIntervalSince1970 - hours * 3600
        var points: [HistoryPoint] = []
        for sample in samples where sample.t >= cutoff {
            switch metric {
            case .level:
                points.append(HistoryPoint(t: sample.t, v: sample.l))
            case .watts:
                points.append(HistoryPoint(t: sample.t, v: sample.w))
            case .current:
                points.append(HistoryPoint(t: sample.t, v: sample.c))
            case .voltage:
                points.append(HistoryPoint(t: sample.t, v: sample.v))
            case .temperature:
                if let temperature = sample.temp {
                    points.append(HistoryPoint(t: sample.t, v: temperature))
                }
            }
        }
        guard points.count > maxPoints else { return points }
        let step = Double(points.count) / Double(maxPoints)
        return (0..<maxPoints).map { points[min(points.count - 1, Int(Double($0) * step))] }
    }

    private func record() {
        let monitor = BatteryStatsMonitor.shared
        append(
            BatteryHistorySample(
                t: Date().timeIntervalSince1970,
                l: monitor.level,
                w: monitor.batteryWatts,
                c: Double(monitor.amperage),
                v: monitor.voltage,
                temp: monitor.temperature
            )
        )
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let cutoff = Date().timeIntervalSince1970 - retentionDays * 86400
        var kept: [BatteryHistorySample] = []
        var dropped = false
        for line in data.split(separator: 0x0A) where !line.isEmpty {
            guard let sample = try? JSONDecoder().decode(BatteryHistorySample.self, from: Data(line)) else {
                dropped = true
                continue
            }
            if sample.t >= cutoff {
                kept.append(sample)
            } else {
                dropped = true
            }
        }
        samples = kept
        if dropped {
            rewrite()
        }
    }

    private func append(_ sample: BatteryHistorySample) {
        samples.append(sample)
        guard let payload = try? JSONEncoder().encode(sample) else { return }
        let line = payload + Data([0x0A])
        let url = fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: url, options: .atomic)
        }
    }

    private func rewrite() {
        let url = fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var data = Data()
        for sample in samples {
            guard let payload = try? JSONEncoder().encode(sample) else { continue }
            data.append(payload)
            data.append(0x0A)
        }
        try? data.write(to: url, options: .atomic)
    }
}
