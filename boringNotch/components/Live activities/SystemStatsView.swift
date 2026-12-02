import SwiftUI

/// CPU, memory, disk and network at a glance, with the same history sparklines as the battery panel.
struct SystemStatsView: View {
    @ObservedObject private var stats = SystemStatsMonitor.shared
    @ObservedObject private var history = SystemHistoryStore.shared
    @State private var window: HistoryWindow = .threeHours

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 8),
        count: 5
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                HistoryRangePicker(selection: $window)
                    .frame(width: 150)
            }
            LazyVGrid(columns: columns, spacing: 8) {
                tile(
                    "CPU",
                    value: String(format: "%.0f%%", stats.cpuPercent),
                    caption: nil,
                    points: history.series(.cpu, hours: window.hours),
                    color: .green
                )
                tile(
                    "Memory",
                    value: String(format: "%.0f%%", stats.memoryPercent),
                    caption: memoryCaption,
                    points: history.series(.memory, hours: window.hours),
                    color: .blue
                )
                tile(
                    "Disk",
                    value: String(format: "%.0f GB", Double(stats.diskFreeBytes) / 1_000_000_000),
                    caption: String(localized: "Available"),
                    points: history.series(.diskFree, hours: window.hours),
                    color: .purple
                )
                tile(
                    "Download",
                    value: rate(stats.downloadBytesPerSecond),
                    caption: nil,
                    points: history.series(.download, hours: window.hours),
                    color: .cyan
                )
                tile(
                    "Upload",
                    value: rate(stats.uploadBytesPerSecond),
                    caption: nil,
                    points: history.series(.upload, hours: window.hours),
                    color: .orange
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private var memoryCaption: String {
        let used = Double(stats.memoryUsedBytes) / 1_000_000_000
        let total = Double(stats.memoryTotalBytes) / 1_000_000_000
        return String(format: "%.1f / %.0f GB", used, total)
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var value = max(0, bytesPerSecond)
        var index = 0
        while value >= 1024, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        let format = value >= 100 ? "%.0f %@" : "%.1f %@"
        return String(format: format, value, units[index])
    }

    private func tile(
        _ title: LocalizedStringKey,
        value: String,
        caption: String?,
        points: [HistoryPoint],
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption ?? " ")
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.35))
                .lineLimit(1)
            Sparkline(points: points, windowHours: window.hours, color: color)
                .frame(height: 18)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }
}
