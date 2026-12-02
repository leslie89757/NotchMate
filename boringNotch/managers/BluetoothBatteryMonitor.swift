import Defaults
import Foundation
import IOKit

struct BluetoothBatteryDevice: Identifiable, Equatable {
    let id: String
    var name: String
    var single: Int?
    var left: Int?
    var right: Int?
    var caseLevel: Int?

    var lowest: Int {
        [single, left, right].compactMap { $0 }.min() ?? 0
    }

    var summary: String {
        if let single { return "\(single)%" }
        var parts: [String] = []
        if let left { parts.append("L \(left)%") }
        if let right { parts.append("R \(right)%") }
        if let caseLevel { parts.append("C \(caseLevel)%") }
        return parts.joined(separator: " ")
    }

    var symbol: String {
        let lower = name.lowercased()
        if lower.contains("airpods") || lower.contains("buds") { return "airpods" }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("mouse") || lower.contains("trackpad") { return "computermouse" }
        return "headphones"
    }
}

/// Connected Bluetooth peripherals and their battery levels, read from the HID registry.
final class BluetoothBatteryMonitor: ObservableObject {
    static let shared = BluetoothBatteryMonitor()

    @Published private(set) var devices: [BluetoothBatteryDevice] = []
    @Published private(set) var flashDevice: BluetoothBatteryDevice?
    @Published private(set) var flashText: String = ""

    private var lastLevels: [String: Int] = [:]
    private var flashUntil: Date?
    private var timer: Timer?

    private init() {
        scan(isInitial: true)
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.scan(isInitial: false)
        }
    }

    private func scan(isInitial: Bool) {
        let found = readDevices()
        if found != devices { devices = found }

        let now = Date()
        if let flashUntil, now >= flashUntil {
            self.flashUntil = nil
            flashDevice = nil
        }

        guard Defaults[.showBluetoothBatteryAlerts] else {
            lastLevels = Dictionary(found.map { ($0.id, $0.lowest) }, uniquingKeysWith: { first, _ in first })
            return
        }

        var pendingFlash: (BluetoothBatteryDevice, String)?
        for device in found {
            let level = device.lowest
            if let previous = lastLevels[device.id] {
                if previous > 20, level <= 20 {
                    pendingFlash = (device, "\(String(localized: "Low battery")) · \(device.summary)")
                }
            } else if !isInitial {
                pendingFlash = (device, device.summary)
            }
        }
        lastLevels = Dictionary(found.map { ($0.id, $0.lowest) }, uniquingKeysWith: { first, _ in first })

        if let pendingFlash {
            flashDevice = pendingFlash.0
            flashText = pendingFlash.1
            flashUntil = now.addingTimeInterval(6)
        }
    }

    private func readDevices() -> [BluetoothBatteryDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("AppleDeviceManagementHIDEventService"),
            &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var byID: [String: BluetoothBatteryDevice] = [:]
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            let transport = stringProperty(service, "Transport") ?? ""
            guard transport != "FIFO" else { continue }

            let name = stringProperty(service, "Product") ?? "Bluetooth Device"
            let id = stringProperty(service, "SerialNumber") ?? name
            let single = intProperty(service, "BatteryPercent")
            let left = intProperty(service, "BatteryPercentLeft")
            let right = intProperty(service, "BatteryPercentRight")
            let caseLevel = intProperty(service, "BatteryPercentCase")
            guard single != nil || left != nil || right != nil else { continue }

            if var existing = byID[id] {
                existing.single = existing.single ?? single
                existing.left = existing.left ?? left
                existing.right = existing.right ?? right
                existing.caseLevel = existing.caseLevel ?? caseLevel
                byID[id] = existing
            } else {
                byID[id] = BluetoothBatteryDevice(
                    id: id,
                    name: name,
                    single: single,
                    left: left,
                    right: right,
                    caseLevel: caseLevel
                )
            }
        }
        return byID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func stringProperty(_ entry: io_registry_entry_t, _ key: String) -> String? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
    }

    private func intProperty(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber)?.intValue
    }
}
