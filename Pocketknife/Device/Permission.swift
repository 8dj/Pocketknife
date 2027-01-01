/// Something iOS makes apps ask for. An app that can ask has to explain itself under one of these keys.
enum Permission: String, CaseIterable, Identifiable {
    case location, camera, microphone, photos, contacts, calendar, reminders, motion, bluetooth, network
    case tracking, health, faceID, speech, media, home, focus

    var id: String { rawValue }

    static let allKeys = allCases.flatMap(\.keys)

    var keys: [String] {
        switch self {
        case .location:
            return ["NSLocationAlwaysAndWhenInUseUsageDescription", "NSLocationWhenInUseUsageDescription", "NSLocationAlwaysUsageDescription"]
        case .camera: return ["NSCameraUsageDescription"]
        case .microphone: return ["NSMicrophoneUsageDescription"]
        case .photos: return ["NSPhotoLibraryUsageDescription", "NSPhotoLibraryAddUsageDescription"]
        case .contacts: return ["NSContactsUsageDescription"]
        case .calendar: return ["NSCalendarsFullAccessUsageDescription", "NSCalendarsUsageDescription", "NSCalendarsWriteOnlyAccessUsageDescription"]
        case .reminders: return ["NSRemindersFullAccessUsageDescription", "NSRemindersUsageDescription"]
        case .motion: return ["NSMotionUsageDescription"]
        case .bluetooth: return ["NSBluetoothAlwaysUsageDescription", "NSBluetoothPeripheralUsageDescription"]
        case .network: return ["NSLocalNetworkUsageDescription"]
        case .tracking: return ["NSUserTrackingUsageDescription"]
        case .health: return ["NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription"]
        case .faceID: return ["NSFaceIDUsageDescription"]
        case .speech: return ["NSSpeechRecognitionUsageDescription"]
        case .media: return ["NSAppleMusicUsageDescription"]
        case .home: return ["NSHomeKitUsageDescription"]
        case .focus: return ["NSFocusStatusUsageDescription"]
        }
    }
}
