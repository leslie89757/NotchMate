import Foundation

struct SystemHistorySample: Codable {
    var t: Double
    var cpu: Double
    var mem: Double
    var down: Double
    var up: Double
    var disk: Double
}

enum SystemMetric {
    case cpu, memory, download, upload, diskFree
}

/// One system sample a minute, persisted next to the battery history.
final class SystemHistoryStore: ObservableObject {
    static let shared = SystemHistoryStore()

    @Published private(set) var samples: [SystemHistorySample] = []

    private let retentionDays: TimeInterval = 30
    private let sampleInterval: TimeInterval = 60
    private var timer: Timer?

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("NotchMate", isDirectory: true)
            .appendingPathComponent("system-history.jsonl")
    }

    private init() {
        load()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.record()
        }
        timer = Timer.scheduledTimer(withTimeInterval: sampleInterval, repeats: true) { [weak self] _ in
            self?.record()
        }
    }

    func series(_ metric: SystemMetric, hours: Double, maxPoints: Int = 96) -> [HistoryPoint] {
        let cutoff = Date().timeIntervalSince1970 - hours * 3600
        var points: [HistoryPoint] = []
        for sample in samples where sample.t >= cutoff {
            switch metric {
            case .cpu:
                points.append(HistoryPoint(t: sample.t, v: sample.cpu))
            case .memory:
                points.append(HistoryPoint(t: sample.t, v: sample.mem))
            case .download:
                points.append(HistoryPoint(t: sample.t, v: sample.down))
            case .upload:
                points.append(HistoryPoint(t: sample.t, v: sample.up))
            case .diskFree:
                points.append(HistoryPoint(t: sample.t, v: sample.disk))
            }
        }
        guard points.count > maxPoints else { return points }
        let step = Double(points.count) / Double(maxPoints)
        return (0..<maxPoints).map { points[min(points.count - 1, Int(Double($0) * step))] }
    }

    private func record() {
        let monitor = SystemStatsMonitor.shared
        append(
            SystemHistorySample(
                t: Date().timeIntervalSince1970,
                cpu: monitor.cpuPercent,
                mem: monitor.memoryPercent,
                down: monitor.downloadBytesPerSecond,
                up: monitor.uploadBytesPerSecond,
                disk: Double(monitor.diskFreeBytes) / 1_000_000_000
            )
        )
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let cutoff = Date().timeIntervalSince1970 - retentionDays * 86400
        var kept: [SystemHistorySample] = []
        var dropped = false
        for line in data.split(separator: 0x0A) where !line.isEmpty {
            guard let sample = try? JSONDecoder().decode(SystemHistorySample.self, from: Data(line)) else {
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

    private func append(_ sample: SystemHistorySample) {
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
