import Defaults
import Foundation
import IOKit
import IOKit.ps

/// Battery and charging statistics, refreshed every couple of seconds from the
/// SMC-backed `AppleSmartBattery` nodes (the same sources the Stats app uses).
final class BatteryStatsMonitor: ObservableObject {
    static let shared = BatteryStatsMonitor()

    // Markers
    @Published private(set) var isPluggedIn: Bool = false
    @Published private(set) var isCharging: Bool = false

    // Live power
    @Published private(set) var batteryWatts: Double = 0
    @Published private(set) var inputWatts: Double = 0
    @Published private(set) var adapterWatts: Int = 0

    // Adapter details
    @Published private(set) var adapterName: String = ""
    @Published private(set) var adapterVoltage: Double = 0
    @Published private(set) var adapterCurrent: Int = 0

    // Battery details
    @Published private(set) var level: Double = 0
    @Published private(set) var voltage: Double = 0
    @Published private(set) var amperage: Int = 0
    @Published private(set) var maxCapacity: Int = 0
    @Published private(set) var designCapacity: Int = 0
    @Published private(set) var currentCapacity: Int = 0
    @Published private(set) var cycleCount: Int = 0
    @Published private(set) var temperature: Double?
    @Published private(set) var timeToEmpty: Int = 0
    @Published private(set) var timeToFull: Int = 0

    private var timer: Timer?

    var healthPercent: Int? {
        guard designCapacity > 0, maxCapacity > 0 else { return nil }
        return min(100, Int((Double(maxCapacity) * 100 / Double(designCapacity)).rounded()))
    }

    /// Charging watts while the battery charges, otherwise what the adapter delivers.
    var displayWatts: Double {
        isCharging && batteryWatts > 0.3 ? batteryWatts : inputWatts
    }

    /// Compact label such as `45W`, or an empty string when there is nothing to show.
    var compactWattText: String {
        guard isPluggedIn, Defaults[.showChargingWattage], displayWatts >= 0.5 else { return "" }
        return BatteryStatsMonitor.format(displayWatts, spaced: false)
    }

    static func format(_ watts: Double, spaced: Bool = true) -> String {
        let value = abs(watts) >= 10 ? String(format: "%.0f", watts) : String(format: "%.1f", watts)
        return spaced ? "\(value) W" : "\(value)W"
    }

    private init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else {
            reset()
            return
        }
        defer { IOObjectRelease(service) }

        let pluggedIn = boolProperty(service, "ExternalConnected") ?? false
        let charging = boolProperty(service, "IsCharging") ?? false
        let batteryData = dictionaryProperty(service, "BatteryData") ?? [:]

        let millivolts = intProperty(service, "Voltage") ?? intValue(batteryData["Voltage"]) ?? 0
        let milliamps =
            intProperty(service, "InstantAmperage")
            ?? intProperty(service, "Amperage")
            ?? intValue(batteryData["Amperage"])
            ?? 0

        let maxCapacity =
            intProperty(service, "AppleRawMaxCapacity")
            ?? intValue(batteryData["AppleRawMaxCapacity"])
            ?? intProperty(service, "NominalChargeCapacity")
            ?? intValue(batteryData["NominalChargeCapacity"])
            ?? intValue(batteryData["FullChargeCapacity"])
            ?? 0
        let designCapacity =
            intProperty(service, "DesignCapacity")
            ?? intValue(batteryData["DesignCapacity"])
            ?? 0
        let currentCapacity =
            intProperty(service, "AppleRawCurrentCapacity")
            ?? intValue(batteryData["AppleRawCurrentCapacity"])
            ?? 0
        let cycles = intProperty(service, "CycleCount") ?? intValue(batteryData["CycleCount"]) ?? 0
        let level = Double(intValue(batteryData["CurrentCapacity"]) ?? 0)

        var temperature: Double?
        if let raw = intProperty(service, "Temperature") ?? intValue(batteryData["Temperature"]), raw > 0 {
            temperature = Double(raw) / 100
        } else {
            temperature = packTemperature()
        }

        // Battery-side power first, falling back to voltage × current on Macs without telemetry.
        let telemetry = dictionaryProperty(service, "PowerTelemetryData") ?? [:]
        let batteryWatts: Double
        if let milliwatts = intValue(telemetry["BatteryPower"]) {
            batteryWatts = Double(milliwatts) / 1000
        } else {
            batteryWatts = Double(millivolts) * Double(milliamps) / 1_000_000
        }

        var inputWatts = 0.0
        if let milliwatts = intValue(telemetry["SystemPowerIn"]), milliwatts > 0 {
            inputWatts = Double(milliwatts) / 1000
        }

        var adapterWatts = 0
        var adapterVoltage = 0.0
        var adapterCurrent = 0
        var adapterName = ""
        if let details = dictionaryProperty(service, "AdapterDetails") {
            adapterWatts = intValue(details["Watts"]) ?? 0
            if let millivolts = intValue(details["AdapterVoltage"]) {
                adapterVoltage = Double(millivolts) / 1000
            }
            adapterCurrent = intValue(details["Current"]) ?? 0
            if let name = details["Name"] as? String {
                adapterName = name.trimmingCharacters(in: .whitespaces)
            }
            if inputWatts == 0, adapterVoltage > 0 {
                inputWatts = adapterVoltage * Double(adapterCurrent) / 1000
            }
        }

        var timeToEmpty = 0
        var timeToFull = 0
        if let description = powerSourceDescription() {
            timeToEmpty = description[kIOPSTimeToEmptyKey] as? Int ?? 0
            timeToFull = description[kIOPSTimeToFullChargeKey] as? Int ?? 0
        }

        apply(
            pluggedIn: pluggedIn,
            charging: charging,
            batteryWatts: batteryWatts,
            inputWatts: pluggedIn ? inputWatts : 0,
            adapterWatts: pluggedIn ? adapterWatts : 0,
            adapterName: pluggedIn ? adapterName : "",
            adapterVoltage: pluggedIn ? adapterVoltage : 0,
            adapterCurrent: pluggedIn ? adapterCurrent : 0,
            level: level,
            voltage: Double(millivolts) / 1000,
            amperage: milliamps,
            maxCapacity: maxCapacity,
            designCapacity: designCapacity,
            currentCapacity: currentCapacity,
            cycleCount: cycles,
            temperature: temperature,
            timeToEmpty: pluggedIn ? 0 : timeToEmpty,
            timeToFull: pluggedIn ? timeToFull : 0
        )
    }

    private func packTemperature() -> Double? {
        let pack = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBatteryPack"))
        guard pack != 0 else { return nil }
        defer { IOObjectRelease(pack) }
        guard let batteryData = dictionaryProperty(pack, "BatteryData"),
              let raw = intValue(batteryData["Temperature"]), raw > 0
        else { return nil }
        return Double(raw) / 100
    }

    private func powerSourceDescription() -> [String: Any]? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              let source = sources.first,
              let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any]
        else { return nil }
        return description
    }

    private func apply(
        pluggedIn: Bool,
        charging: Bool,
        batteryWatts: Double,
        inputWatts: Double,
        adapterWatts: Int,
        adapterName: String,
        adapterVoltage: Double,
        adapterCurrent: Int,
        level: Double,
        voltage: Double,
        amperage: Int,
        maxCapacity: Int,
        designCapacity: Int,
        currentCapacity: Int,
        cycleCount: Int,
        temperature: Double?,
        timeToEmpty: Int,
        timeToFull: Int
    ) {
        if isPluggedIn != pluggedIn { isPluggedIn = pluggedIn }
        if isCharging != charging { isCharging = charging }
        if self.adapterWatts != adapterWatts { self.adapterWatts = adapterWatts }
        if self.adapterName != adapterName { self.adapterName = adapterName }
        if self.adapterCurrent != adapterCurrent { self.adapterCurrent = adapterCurrent }
        if self.level != level { self.level = level }
        if self.amperage != amperage { self.amperage = amperage }
        if self.maxCapacity != maxCapacity { self.maxCapacity = maxCapacity }
        if self.designCapacity != designCapacity { self.designCapacity = designCapacity }
        if self.currentCapacity != currentCapacity { self.currentCapacity = currentCapacity }
        if self.cycleCount != cycleCount { self.cycleCount = cycleCount }
        if self.timeToEmpty != timeToEmpty { self.timeToEmpty = timeToEmpty }
        if self.timeToFull != timeToFull { self.timeToFull = timeToFull }

        let batteryRounded = round(batteryWatts, places: 1)
        if self.batteryWatts != batteryRounded { self.batteryWatts = batteryRounded }

        let inputRounded = round(inputWatts, places: 1)
        if self.inputWatts != inputRounded { self.inputWatts = inputRounded }

        let voltageRounded = round(voltage, places: 2)
        if self.voltage != voltageRounded { self.voltage = voltageRounded }

        let adapterVoltageRounded = round(adapterVoltage, places: 1)
        if self.adapterVoltage != adapterVoltageRounded { self.adapterVoltage = adapterVoltageRounded }

        let temperatureRounded = temperature.map { round($0, places: 1) }
        if self.temperature != temperatureRounded { self.temperature = temperatureRounded }
    }

    private func reset() {
        apply(
            pluggedIn: false,
            charging: false,
            batteryWatts: 0,
            inputWatts: 0,
            adapterWatts: 0,
            adapterName: "",
            adapterVoltage: 0,
            adapterCurrent: 0,
            level: 0,
            voltage: 0,
            amperage: 0,
            maxCapacity: 0,
            designCapacity: 0,
            currentCapacity: 0,
            cycleCount: 0,
            temperature: nil,
            timeToEmpty: 0,
            timeToFull: 0
        )
    }

    private func round(_ value: Double, places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (value * factor).rounded() / factor
    }

    private func boolProperty(_ entry: io_registry_entry_t, _ key: String) -> Bool? {
        (property(entry, key) as? NSNumber)?.boolValue
    }

    private func intProperty(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (property(entry, key) as? NSNumber)?.intValue
    }

    private func intValue(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    private func dictionaryProperty(_ entry: io_registry_entry_t, _ key: String) -> [String: Any]? {
        property(entry, key) as? [String: Any]
    }

    private func property(_ entry: io_registry_entry_t, _ key: String) -> CFTypeRef? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
