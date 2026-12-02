import SwiftUI

/// Transient closed-notch pill shown when a Bluetooth device connects or runs low.
struct BluetoothBatteryView: View {
    @ObservedObject private var monitor = BluetoothBatteryMonitor.shared

    var body: some View {
        if let device = monitor.flashDevice {
            HStack(spacing: 6) {
                Image(systemName: device.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(device.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 90, alignment: .leading)
                Text(monitor.flashText)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
        }
    }
}
