import ActivityKit

/// What the Dynamic Island and Lock Screen show while pairing.
struct PairingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Nil until the person taps "Pair with Pocketknife" in Settings.
        var code: String?
    }
}
