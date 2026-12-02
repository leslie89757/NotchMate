import Foundation

struct ClaudeUsage: Equatable {
    var inputTokens = 0
    var outputTokens = 0
    var cacheReadTokens = 0
    var cacheCreationTokens = 0
    /// Prompt size of the newest assistant message - how full the context is.
    var contextTokens = 0
    var model: String?
    var estimatedCost: Double?
    var contextWindow = 1_000_000

    var promptTokens: Int { inputTokens + cacheReadTokens + cacheCreationTokens }

    var contextPercent: Double {
        min(1, Double(contextTokens) / Double(max(1, contextWindow)))
    }

    var costText: String? {
        guard let estimatedCost, estimatedCost > 0 else { return nil }
        return String(format: "≈$%.2f", estimatedCost)
    }
}

/// Incrementally reads Claude Code transcripts and estimates token usage and cost.
final class ClaudeUsageMonitor: ObservableObject {
    static let shared = ClaudeUsageMonitor()

    @Published private(set) var usage: [String: ClaudeUsage] = [:]

    private struct Tracked {
        var url: URL
        var offset: UInt64 = 0
        var buffer = Data()
        var usage = ClaudeUsage()
    }

    private var targets: [String: String?] = [:]
    private var tracked: [String: Tracked] = [:]
    private var lastSnapshot: [String: ClaudeUsage] = [:]
    private let queue = DispatchQueue(label: "notchmate.claude-usage", qos: .utility)
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.scan()
        }
    }

    /// Called from the Agents view with the current sessions (id → transcript path).
    func update(sessions: [(id: String, transcriptPath: String?)]) {
        var map: [String: String?] = [:]
        for session in sessions {
            map[session.id] = session.transcriptPath
        }
        queue.async { [weak self] in
            guard let self else { return }
            self.targets = map
            self.scan()
        }
    }

    private func scan() {
        var snapshot: [String: ClaudeUsage] = [:]
        for (id, path) in targets {
            var entry = tracked[id]
            if entry == nil {
                guard let url = resolveURL(for: id, explicitPath: path) else { continue }
                entry = Tracked(url: url)
            }
            guard var entry else { continue }
            readNewData(into: &entry)
            tracked[id] = entry
            snapshot[id] = entry.usage
        }

        tracked = tracked.filter { targets[$0.key] != nil }

        if snapshot != lastSnapshot {
            lastSnapshot = snapshot
            DispatchQueue.main.async { [weak self] in
                self?.usage = snapshot
            }
        }
    }

    private func readNewData(into entry: inout Tracked) {
        guard let handle = try? FileHandle(forReadingFrom: entry.url) else { return }
        defer { try? handle.close() }

        let size = (try? handle.seekToEnd()) ?? 0
        if size < entry.offset {
            entry.offset = 0
            entry.buffer = Data()
            entry.usage = ClaudeUsage()
        }
        guard size > entry.offset else { return }

        do {
            try handle.seek(toOffset: entry.offset)
        } catch {
            return
        }
        guard let newData = try? handle.readToEnd(), !newData.isEmpty else { return }
        entry.offset += UInt64(newData.count)

        var combined = entry.buffer
        combined.append(newData)
        let lines = combined.split(separator: 0x0A, omittingEmptySubsequences: false)
        if let remainder = lines.last {
            entry.buffer = Data(remainder)
        }
        for line in lines.dropLast() where !line.isEmpty {
            Self.parse(Data(line), into: &entry.usage)
        }

        if let cost = Self.cost(for: entry.usage) {
            entry.usage.estimatedCost = cost
        }
    }

    private func resolveURL(for id: String, explicitPath: String?) -> URL? {
        if let path = explicitPath, !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) { return url }
        }
        let root = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude/projects", isDirectory: true)
        guard let dirs = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for dir in dirs {
            let candidate = dir.appendingPathComponent("\(id).jsonl")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    private static func parse(_ line: Data, into usage: inout ClaudeUsage) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              let usageDict = message["usage"] as? [String: Any]
        else { return }

        let input = usageDict["input_tokens"] as? Int ?? 0
        let output = usageDict["output_tokens"] as? Int ?? 0
        let cacheRead = usageDict["cache_read_input_tokens"] as? Int ?? 0
        let cacheWrite = usageDict["cache_creation_input_tokens"] as? Int ?? 0

        usage.inputTokens += input
        usage.outputTokens += output
        usage.cacheReadTokens += cacheRead
        usage.cacheCreationTokens += cacheWrite
        usage.contextTokens = input + cacheRead + cacheWrite

        if let model = message["model"] as? String, !model.isEmpty, model != "<synthetic>" {
            usage.model = model
            usage.contextWindow = model.lowercased().contains("haiku-4-5") ? 200_000 : 1_000_000
        }
    }

    private struct Pricing {
        let input: Double
        let output: Double
        let cacheRead: Double
        let cacheWrite: Double
    }

    private static func cost(for usage: ClaudeUsage) -> Double? {
        guard let model = usage.model, let pricing = pricing(for: model) else { return nil }
        let cost = Double(usage.inputTokens) * pricing.input
            + Double(usage.outputTokens) * pricing.output
            + Double(usage.cacheReadTokens) * pricing.cacheRead
            + Double(usage.cacheCreationTokens) * pricing.cacheWrite
        return cost / 1_000_000
    }

    /// First-party API list prices per million tokens. Cache writes assume the 5-minute TTL (1.25× input).
    private static func pricing(for model: String) -> Pricing? {
        let id = model.lowercased()
        func rates(_ input: Double, _ output: Double, _ cacheRead: Double? = nil) -> Pricing {
            Pricing(input: input, output: output, cacheRead: cacheRead ?? input * 0.1, cacheWrite: input * 1.25)
        }
        if id.contains("fable-5-2") { return rates(8, 40, 0.20) }
        if id.contains("fable-5-1") || id.contains("fable-5") { return rates(10, 50, 0.20) }
        if id.contains("opus-5-5") { return rates(4, 20, 0.20) }
        if id.contains("opus-5") || id.contains("opus-4-8") || id.contains("opus-4-7") || id.contains("opus-4-6") {
            return rates(5, 25)
        }
        if id.contains("sonnet-5-5") { return rates(2, 10, 0.10) }
        if id.contains("sonnet-5") { return rates(2, 10) }
        if id.contains("sonnet-4-6") { return rates(3, 15) }
        if id.contains("haiku-5-5") { return rates(0.10, 0.50) }
        if id.contains("haiku-4-5") { return rates(1, 5) }
        return nil
    }
}
