import Foundation

/// What the iPhone's battery says about itself. Anything it left out is nil.
struct BatteryReading: Equatable {
    var percent: Int?
    var isCharging = false
    var isPluggedIn = false
    var isFull = false
    /// Milliampere-hours it holds now, and held when it was designed.
    var fullCharge: Int?
    var designCapacity: Int?
    var cycles: Int?
    var temperature: Double?
    var voltage: Double?
    /// Above zero while charging, below zero while the iPhone runs on it.
    var watts: Double?
    var chargerWatts: Int?
    var isWireless = false
    var serial: String?

    /// A new battery can hold a little more than promised. That still counts as 100.
    var health: Int? {
        guard let fullCharge, let designCapacity, designCapacity > 0, fullCharge > 0 else { return nil }
        return min(100, Int((Double(fullCharge) / Double(designCapacity) * 100).rounded()))
    }

    /// From the battery's entry in iOS's hardware list.
    init?(registry: [String: Any]) {
        let inner = registry["BatteryData"] as? [String: Any] ?? [:]
        func number(_ key: String) -> Int? {
            guard let value = registry[key] ?? inner[key] else { return nil }
            // Negative currents arrive as enormous positive numbers.
            return (value as? NSNumber).map { Int($0.int64Value) } ?? value as? Int
        }
        func flag(_ key: String) -> Bool { (registry[key] as? NSNumber)?.boolValue ?? (registry[key] as? Bool) ?? false }

        percent = number("CurrentCapacity").flatMap { (0...100).contains($0) ? $0 : nil }
        isCharging = flag("IsCharging")
        isPluggedIn = flag("ExternalConnected")
        isFull = flag("FullyCharged")
        // What it is called depends on the iOS version.
        fullCharge = number("NominalChargeCapacity") ?? number("FullChargeCapacity") ?? number("AppleRawMaxCapacity")
        designCapacity = number("DesignCapacity")
        cycles = number("CycleCount")
        temperature = Self.temperature(in: registry)
        voltage = number("Voltage").map { Double($0) / 1_000 }
        if let voltage, let current = number("InstantAmperage") ?? number("Amperage") {
            watts = voltage * Double(current) / 1_000
        }
        let charger = registry["AdapterDetails"] as? [String: Any]
        if isPluggedIn {
            chargerWatts = (charger?["Watts"] as? NSNumber)?.intValue ?? charger?["Watts"] as? Int
            isWireless = (charger?["IsWireless"] as? NSNumber)?.boolValue ?? false
        }
        serial = (registry["Serial"] ?? inner["Serial"]) as? String
        guard percent != nil || fullCharge != nil else { return nil }
    }

    /// In degrees Celsius. iOS counts in hundredths.
    static func temperature(in registry: [String: Any]) -> Double? {
        let value = registry["Temperature"] ?? (registry["BatteryData"] as? [String: Any])?["Temperature"]
        return ((value as? NSNumber)?.doubleValue ?? (value as? Int).map(Double.init)).map { $0 / 100 }
    }

    init() {}
}
