import Foundation
import idevice

/// An error from the idevice library, with the step that failed.
struct LinkError: LocalizedError {
    enum Step {
        case pairingFile, address, tunnel, developerServices, location, developerImage
    }

    let step: Step
    let code: Int
    let detail: String

    init(_ step: Step, code: Int = 0, detail: String) {
        self.step = step
        self.code = code
        self.detail = detail
    }

    /// Reads the library's error and frees it.
    init(_ step: Step, consuming error: UnsafeMutablePointer<IdeviceFfiError>) {
        self.step = step
        code = Int(error.pointee.code)
        detail = error.pointee.message.map { String(cString: $0) } ?? "Unknown error"
        idevice_error_free(error)
    }

    var errorDescription: String? {
        switch step {
        case .pairingFile:
            return "The pairing file is missing or can’t be read. Pair again in Settings."
        case .address:
            return "The connection address isn’t valid."
        case .tunnel:
            return DeviceInfo.isVPNOn
                ? "Your iPhone refused the connection. Turn LocalDevVPN off and on. If that doesn’t help, pair again."
                : "LocalDevVPN is off. Turn it on and try again."
        case .developerServices:
            return "Your iPhone’s developer services didn’t answer. Unlock it and try again."
        case .location:
            return "Your iPhone didn’t accept the location. Try again."
        case .developerImage:
            return "Couldn’t set up Apple’s developer files. Check that you’re online and that Developer Mode is on."
        }
    }
}
