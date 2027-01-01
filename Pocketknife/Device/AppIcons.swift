import SwiftUI

/// The icons of the apps on this iPhone, shared by every tool that lists apps.
@MainActor
final class AppIcons: ObservableObject {
    static let shared = AppIcons()

    @Published private(set) var icons: [String: UIImage] = [:]
    private var loading: Set<String> = []

    private init() {}

    /// Fetches the ones that aren't there yet. They show up one by one.
    func load(_ apps: [InstalledApp]) async {
        let missing = apps.map(\.id).filter { icons[$0] == nil && !loading.contains($0) }
        guard !missing.isEmpty else { return }
        loading.formUnion(missing)
        defer { loading.subtract(missing) }
        do {
            for try await (app, picture) in IconFeed.icons(of: missing) { icons[app] = UIImage(data: picture) }
        } catch {
            NSLog("[Pocketknife] Icons stopped coming: %@", String(describing: error))
        }
    }
}

/// An app's icon, or its first letter until the icon is there.
struct AppIcon: View {
    let app: InstalledApp
    var size: CGFloat = 44
    @ObservedObject private var icons = AppIcons.shared

    var body: some View {
        Group {
            if let icon = icons.icons[app.id] {
                Image(uiImage: icon).resizable().scaledToFill()
            } else {
                Text(app.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: size, height: size)
                    .background(Theme.chip)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.235, style: .continuous))
        .accessibilityHidden(true)
    }
}
