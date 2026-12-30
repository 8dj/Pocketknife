enum PairingCode {
    /// "482915" becomes "482 915".
    static func spaced(_ digits: String) -> String {
        guard digits.count == 6 else { return digits }
        return "\(digits.prefix(3)) \(digits.suffix(3))"
    }
}
