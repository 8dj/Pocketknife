/// Parts of iOS that people see but know under another name.
enum ProcessName {
    static func friendly(_ process: String) -> String {
        // Some lists cut names off after 16 letters.
        if process.hasPrefix("com.apple.WebKit") { return "Web pages" }
        switch process {
        case "MobileSafari": return "Safari"
        case "SpringBoard": return "Home Screen"
        case "kernel_task", "launchd": return "iOS"
        case "backboardd": return "Screen and touch"
        case "mediaserverd", "audiomxd": return "Sound and video"
        case "mDNSResponder": return "Name lookup"
        case "apsd": return "Notifications"
        case "nsurlsessiond": return "Background downloads"
        case "cloudd", "bird": return "iCloud"
        case "identityservicesd", "imagent": return "iMessage and FaceTime"
        case "locationd": return "Location"
        case "trustd": return "Certificates"
        case "appstored", "itunesstored", "AppStore": return "App Store"
        case "com.apple.trustd": return "Certificates"
        case "AppleCoreMedia": return "Videos and music"
        case "akd", "com.apple.akd": return "Apple Account"
        case "geod", "com.apple.geod", "Maps": return "Maps"
        case "mobileassetd", "MobileAsset", "server-bag": return "iOS updates"
        case "assistantd", "parsecd", "com.apple.parsecd", "siriknowledged": return "Siri and Search"
        default: return process
        }
    }
}
