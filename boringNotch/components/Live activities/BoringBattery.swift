import SwiftUI
import Defaults

/// A view that displays the battery status with an icon and charging indicator.
struct BatteryView: View {

    var levelBattery: Float
    var isPluggedIn: Bool
    var isCharging: Bool
    var isInLowPowerMode: Bool
    var batteryWidth: CGFloat = 26
    var isForNotification: Bool

    var icon: String = "battery.0"

    /// Determines the icon to display when charging.
    var iconStatus: String {
        if isCharging {
            return "bolt"
        }
        else if isPluggedIn {
            return "plug"
        }
        else {
            return ""
        }
    }

    /// Determines the color of the battery based on its status.
    var batteryColor: Color {
        if isInLowPowerMode {
            return .yellow
        } else if levelBattery <= 20 && !isCharging && !isPluggedIn {
            return .red
        } else if isCharging || isPluggedIn || levelBattery == 100 {
            return .green
        } else {
            return .white
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {

            Image(systemName: icon)
                .resizable()
                .fontWeight(.thin)
                .aspectRatio(contentMode: .fit)
                .foregroundColor(.white.opacity(0.5))
                .frame(
                    width: batteryWidth + 1
                )

            RoundedRectangle(cornerRadius: 2.5)
                .fill(batteryColor)
                .frame(
                    width: CGFloat(((CGFloat(CFloat(levelBattery)) / 100) * (batteryWidth - 6))),
                    height: (batteryWidth - 2.75) - 18
                )
                .padding(.leading, 2)

            if iconStatus != "" && (isForNotification || Defaults[.showPowerStatusIcons]) {
                ZStack {
                    Image(iconStatus)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundColor(.white)
                        .frame(
                            width: 17,
                            height: 17
                        )
                }
                .frame(width: batteryWidth, height: batteryWidth)
            }
        }
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.easeInOut(duration: 0.2), value: configuration.isPressed)
    }
}

/// A view that displays detailed battery information and settings.
struct BatteryMenuView: View {

    var isPluggedIn: Bool
    var isCharging: Bool
    var levelBattery: Float
    var isInLowPowerMode: Bool
    var onDismiss: () -> Void

    @ObservedObject private var stats = BatteryStatsMonitor.shared
    @ObservedObject private var history = BatteryHistoryStore.shared
    @State private var historyWindow: HistoryWindow = .threeHours
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            rangePicker
            metricsGrid
            infoSection
            if isPluggedIn {
                adapterSection
            }
            settingsButton
        }
        .padding(16)
        .frame(width: 320)
        .foregroundColor(.white)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(levelBattery))%")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    HStack(spacing: 4) {
                        Text(statusText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(statusColor)
                        if let timeText {
                            Text("·")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.25))
                            Text(timeText)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .monospacedDigit()
                        }
                    }
                }
                Spacer()
                HStack(spacing: 6) {
                    if let compactWattage {
                        Text(compactWattage)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.green.opacity(0.14)))
                    }
                    Image(systemName: statusSymbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(statusColor)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
            }
            Sparkline(
                points: history.series(.level, hours: historyWindow.hours),
                windowHours: historyWindow.hours,
                color: .green
            )
            .frame(height: 30)
            HStack {
                Text(axisStartText)
                Spacer()
                Text("Now")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.3))
            .monospacedDigit()
        }
    }

    // MARK: Range picker

    private var rangePicker: some View {
        HistoryRangePicker(selection: $historyWindow)
    }

    // MARK: Metrics

    private var metricsGrid: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                metricTile("Power", BatteryStatsMonitor.format(stats.batteryWatts), .watts, .green)
                metricTile("Current", "\(stats.amperage) mA", .current, .white.opacity(0.9))
            }
            GridRow {
                metricTile("Voltage", String(format: "%.2f V", stats.voltage), .voltage, .white.opacity(0.9))
                metricTile("Temperature", temperatureText, .temperature, .orange)
            }
        }
    }

    private func metricTile(_ title: LocalizedStringKey, _ value: String, _ metric: BatteryMetric, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Sparkline(
                points: history.series(metric, hours: historyWindow.hours),
                windowHours: historyWindow.hours,
                color: color
            )
            .frame(height: 22)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    // MARK: Info

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Battery")
            card {
                infoRow("Max capacity", "\(stats.maxCapacity) mAh")
                cardDivider
                infoRow("Design capacity", "\(stats.designCapacity) mAh")
                cardDivider
                infoRow("Health", stats.healthPercent.map { "\($0)%" } ?? "—")
                cardDivider
                infoRow("Cycles", "\(stats.cycleCount)")
                if isInLowPowerMode {
                    cardDivider
                    infoRow("Low Power Mode", String(localized: "On"))
                }
            }
        }
    }

    private var adapterSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("Power adapter")
            card {
                if !stats.adapterName.isEmpty {
                    infoRow("Name", stats.adapterName)
                    cardDivider
                }
                infoRow("Is charging", isCharging ? String(localized: "Yes") : String(localized: "No"))
                cardDivider
                infoRow("Adapter", stats.adapterWatts > 0 ? "\(stats.adapterWatts) W" : "—")
                cardDivider
                infoRow("Input", stats.inputWatts >= 0.5 ? BatteryStatsMonitor.format(stats.inputWatts) : "—")
                cardDivider
                infoRow("Current", "\(stats.adapterCurrent) mA")
                cardDivider
                infoRow("Voltage", String(format: "%.1f V", stats.adapterVoltage))
                if !isCharging && levelBattery >= 80 && levelBattery < 100 {
                    cardDivider
                    infoRow("Status", String(localized: "On hold"))
                }
            }
        }
    }

    // MARK: Helpers

    private var statusText: LocalizedStringKey {
        if isCharging { return "Charging" }
        if isPluggedIn { return levelBattery >= 100 ? "Fully charged" : "Plugged in" }
        return "On battery"
    }

    private var statusColor: Color {
        if isCharging || isPluggedIn { return .green }
        return levelBattery <= 20 ? .red : .white.opacity(0.6)
    }

    private var statusSymbol: String {
        if isCharging { return "bolt.fill" }
        if isPluggedIn { return "powerplug.fill" }
        return "battery.75"
    }

    private var compactWattage: String? {
        guard isPluggedIn else { return nil }
        let watts = stats.displayWatts
        guard watts >= 0.5 else { return nil }
        return BatteryStatsMonitor.format(watts, spaced: false)
    }

    private var timeText: String? {
        let minutes = isPluggedIn ? stats.timeToFull : stats.timeToEmpty
        guard minutes > 0 else { return nil }
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private var axisStartText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = historyWindow.hours > 24 ? "M/d HH:mm" : "HH:mm"
        return formatter.string(from: Date().addingTimeInterval(-historyWindow.hours * 3600))
    }

    private var temperatureText: String {
        stats.temperature.map { String(format: "%.1f °C", $0) } ?? String(localized: "Unavailable")
    }

    private func infoRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func sectionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.4))
            .padding(.leading, 2)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    private var settingsButton: some View {
        Button(action: openBatteryPreferences) {
            HStack(spacing: 6) {
                Image(systemName: "gearshape")
                Text("Battery Settings")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openBatteryPreferences() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.battery") {
            openURL(url)
            onDismiss()
        }
    }
}

/// A view that displays the battery status and allows interaction to show detailed information.
struct BoringBatteryView: View {
    
    @State var batteryWidth: CGFloat = 26
    var isCharging: Bool = false
    var isInLowPowerMode: Bool = false
    var isPluggedIn: Bool = false
    var levelBattery: Float = 0
    var maxCapacity: Float = 0
    var timeToFullCharge: Int = 0
    @State var isForNotification: Bool = false
    
    @State private var showPopupMenu: Bool = false
    @State private var isPressed: Bool = false
    @State private var isHoveringButton: Bool = false
    @State private var isHoveringPopover: Bool = false
    @State private var hideTask: Task<Void, Never>? = nil

    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var power = BatteryStatsMonitor.shared

    var body: some View {
        Button(action: {
            withAnimation {
                showPopupMenu.toggle()
            }
        }) {
            HStack {
                if Defaults[.showBatteryPercentage] {
                    Text("\(Int32(levelBattery))%")
                        .font(.callout)
                        .foregroundStyle(.white)
                }
                if !isForNotification && !power.compactWattText.isEmpty {
                    Text(power.compactWattText)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.85))
                        .monospacedDigit()
                }
                BatteryView(
                    levelBattery: levelBattery,
                    isPluggedIn: isPluggedIn,
                    isCharging: isCharging,
                    isInLowPowerMode: isInLowPowerMode,
                    batteryWidth: batteryWidth,
                    isForNotification: isForNotification
                )
            }
        }
        .buttonStyle(ScaleButtonStyle())
        .popover(
            isPresented: $showPopupMenu,
            arrowEdge: .bottom) {
            BatteryMenuView(
                isPluggedIn: isPluggedIn,
                isCharging: isCharging,
                levelBattery: levelBattery,
                isInLowPowerMode: isInLowPowerMode,
                onDismiss: {
                    showPopupMenu = false
                }
            )
            .onHover { hovering in
                isHoveringPopover = hovering
                if hovering {
                    hideTask?.cancel()
                    hideTask = nil
                } else {
                    scheduleHideIfNeeded()
                }
            }
        }
        .onChange(of: showPopupMenu) {
            vm.isBatteryPopoverActive = showPopupMenu
        }
        .onDisappear {
            hideTask?.cancel()
            hideTask = nil
        }
    }

    private func scheduleHideIfNeeded() {
        if isHoveringButton || isHoveringPopover { return }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await MainActor.run { withAnimation { showPopupMenu = false } }
        }
    }
}

#Preview {
    BoringBatteryView(
        batteryWidth: 30,
        isCharging: false,
        isInLowPowerMode: false,
        isPluggedIn: true,
        levelBattery: 80,
        maxCapacity: 100,
        timeToFullCharge: 10,
        isForNotification: false
    ).frame(width: 200, height: 200)
}

struct HistoryRangePicker: View {
    @Binding var selection: HistoryWindow

    var body: some View {
        HStack(spacing: 4) {
            ForEach(HistoryWindow.allCases) { window in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selection = window
                    }
                } label: {
                    Text(window.rawValue)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(selection == window ? Color.white : Color.white.opacity(0.45))
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selection == window ? Color.white.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }
}

enum HistoryWindow: String, CaseIterable, Identifiable {
    case threeHours = "3h"
    case day = "24h"
    case week = "7d"

    var id: String { rawValue }

    var hours: Double {
        switch self {
        case .threeHours: return 3
        case .day: return 24
        case .week: return 168
        }
    }
}

struct Sparkline: View {
    var points: [HistoryPoint]
    var windowHours: Double
    var color: Color = .green

    var body: some View {
        GeometryReader { geometry in
            let screenPoints = positions(in: geometry.size)
            if screenPoints.count > 1 {
                ZStack {
                    area(screenPoints, in: geometry.size)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.28), color.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    line(screenPoints)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    if let last = screenPoints.last {
                        Circle()
                            .fill(color)
                            .frame(width: 4, height: 4)
                            .position(last)
                    }
                }
            } else if let only = screenPoints.first {
                Circle()
                    .fill(color)
                    .frame(width: 3, height: 3)
                    .position(only)
            } else {
                Rectangle()
                    .fill(color.opacity(0.15))
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
        }
        .accessibilityHidden(true)
    }

    private func positions(in size: CGSize) -> [CGPoint] {
        guard !points.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let now = Date().timeIntervalSince1970
        let start = now - windowHours * 3600
        let span = max(1, now - start)
        let minimum = points.map(\.v).min() ?? 0
        let maximum = points.map(\.v).max() ?? 0
        let valueSpan = maximum - minimum
        let inset: CGFloat = 2
        let usableHeight = max(1, size.height - inset * 2)
        return points.map { point in
            let valueRatio = valueSpan > 0 ? (point.v - minimum) / valueSpan : 0.5
            let xRatio = min(1, max(0, (point.t - start) / span))
            let x = size.width * CGFloat(xRatio)
            let y = size.height - inset - CGFloat(valueRatio) * usableHeight
            return CGPoint(x: x, y: y)
        }
    }

    private func line(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    private func area(_ points: [CGPoint], in size: CGSize) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: CGPoint(x: first.x, y: size.height))
        path.addLine(to: first)
        path.addLines(points)
        path.addLine(to: CGPoint(x: last.x, y: size.height))
        path.closeSubpath()
        return path
    }
}
