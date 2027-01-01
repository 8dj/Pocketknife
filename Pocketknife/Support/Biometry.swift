import LocalAuthentication

/// What this device has to recognize its owner.
enum Biometry {
    private static let kind: LABiometryType = {
        let context = LAContext()
        // The kind is only known after asking.
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }()

    static var name: String { kind == .touchID ? "Touch ID" : "Face ID" }
    static var symbol: String { kind == .touchID ? "touchid" : "faceid" }
}
