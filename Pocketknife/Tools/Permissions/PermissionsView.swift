import SwiftUI
import UniformTypeIdentifiers

extension Permission {
    var title: String {
        switch self {
        case .location: return "Location"
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .photos: return "Photos"
        case .contacts: return "Contacts"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .motion: return "Motion"
        case .bluetooth: return "Bluetooth"
        case .network: return "Local network"
        case .tracking: return "Tracking"
        case .health: return "Health"
        case .faceID: return "Face ID"
        case .speech: return "Speech"
        case .media: return "Music and media"
        case .home: return "Home"
        case .focus: return "Focus"
        }
    }

    var symbol: String {
        switch self {
        case .location: return "location"
        case .camera: return "camera"
        case .microphone: return "mic"
        case .photos: return "photo"
        case .contacts: return "person.crop.circle"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .motion: return "figure.walk"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .network: return "network"
        case .tracking: return "eye"
        case .health: return "heart"
        case .faceID: return "faceid"
        case .speech: return "waveform"
        case .media: return "music.note"
        case .home: return "house"
        case .focus: return "moon"
        }
    }
}

extension InstalledApp {
    /// What it may ask for, the more private things first.
    var permissions: [Permission] { Permission.allCases.filter { text(for: $0) != nil } }

    func text(for permission: Permission) -> String? { permission.keys.lazy.compactMap { permissionTexts[$0] }.first }
}

/// The last report somebody chose. It stays on this iPhone.
@MainActor
final class ReportModel: ObservableObject {
    static let shared = ReportModel()

    @Published private(set) var report: PrivacyReport?
    @Published var problem: String?
    private let file = URL.applicationSupportDirectory.appending(path: "PrivacyReport.json")

    private init() { report = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(PrivacyReport.self, from: $0) } }

    func open(_ url: URL) async {
        problem = nil
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let found = try await Self.read(url)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(found).write(to: file, options: [.atomic, .completeFileProtection])
            report = found
        } catch { problem = error.localizedDescription }
    }

    func forget() {
        try? FileManager.default.removeItem(at: file)
        report = nil
    }

    nonisolated private static func read(_ url: URL) async throws -> PrivacyReport { try PrivacyReport(Data(contentsOf: url)) }
}

struct PermissionsView: View {
    @ObservedObject private var library = AppLibrary.shared
    @ObservedObject private var model = ReportModel.shared
    @State private var problem: Problem?
    @State private var attempt = 0
    @State private var filter: Permission?
    @State private var isChoosing = false

    var body: some View {
        ToolPage(title: "Permissions") {
            HStack(spacing: 14) {
                ToolIcon(symbol: "lock.shield")
                VStack(alignment: .leading, spacing: 2) {
                    Text("What your apps can reach").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text(summary).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .card()
            if let problem { ProblemCard(problem: problem) { attempt += 1 } } else if library.apps.isEmpty { WaitingCard(text: "Looking at your apps…") }
            if !library.apps.isEmpty {
                filters
                SectionLabel(filter.map { "May ask for \($0 == .faceID ? "Face ID" : $0.title.lowercased())" } ?? "Apps")
                LazyVStack(spacing: 0) {
                    ForEach(shown) { app in
                        NavigationLink { AppPermissionsView(app: app) } label: { SettingsRow(isLast: app.id == shown.last?.id) { row(app) } }.buttonStyle(.plain)
                    }
                }
                .card()
                report
            }
        }
        .task(id: attempt) {
            problem = nil
            do { await AppIcons.shared.load(try await library.load(fresh: attempt > 0)) } catch { if !Task.isCancelled { problem = Problem(error) } }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.json, .plainText, .data]) { result in
            if case .success(let url) = result { Task { await model.open(url) } }
        }
    }

    private var apps: [InstalledApp] { library.apps.filter { !$0.permissions.isEmpty } }
    private var shown: [InstalledApp] { filter.map { wanted in apps.filter { $0.text(for: wanted) != nil } } ?? apps }

    private var summary: String {
        let count = "\(apps.count) \(apps.count == 1 ? "app" : "apps")"
        guard let report = model.report else { return count }
        let tracked = apps.filter { !report.trackers(of: $0.id).isEmpty }.count
        return tracked == 0 ? "\(count) · no trackers in the report" : "\(count) · \(tracked) \(tracked == 1 ? "talks" : "talk") to trackers"
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChoiceChip(title: "All", isOn: filter == nil) { filter = nil }
                ForEach(Permission.allCases.filter { wanted in apps.contains { $0.text(for: wanted) != nil } }) { permission in
                    ChoiceChip(title: permission.title, isOn: filter == permission) { filter = permission }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func row(_ app: InstalledApp) -> some View {
        let trackers = model.report?.trackers(of: app.id) ?? []
        let names = app.permissions.prefix(3).map(\.title).joined(separator: ", ") + (app.permissions.count > 3 ? " +\(app.permissions.count - 3)" : "")
        return HStack(spacing: 14) {
            AppIcon(app: app, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(trackers.isEmpty ? names : "\(names) · talks to trackers")
                    .font(.subheadline)
                    .foregroundStyle(trackers.isEmpty ? Theme.secondary : Theme.warning)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - The report

    @ViewBuilder
    private var report: some View {
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning).padding(.horizontal, 6)
        }
        if let report = model.report {
            FinePrint("Uses and trackers are from your App Privacy Report, \(report.start.formatted(date: .abbreviated, time: .omitted)) to \(report.end.formatted(date: .abbreviated, time: .omitted)).")
            HStack(spacing: 20) {
                Button("Choose a newer one") { isChoosing = true }
                Button("Forget it") { model.forget() }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 20)
            .frame(minHeight: 32)
        } else {
            StepList(title: "See what they really did", steps: [
                "Open **App Privacy Report** in Settings, under Privacy & Security. If it is off, turn it on and come back in a few days.",
                "Tap the share button at the top, then **Save to Files**.", "Choose that file here."
            ])
            HStack(spacing: 10) {
                Button("Open Settings") { SettingsLink.open(.privacyReport) }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                Button("Choose the file") { isChoosing = true }.buttonStyle(MainButtonStyle())
            }
        }
    }
}

/// Everything about one app.
private struct AppPermissionsView: View {
    let app: InstalledApp
    @ObservedObject private var model = ReportModel.shared

    var body: some View {
        ToolPage(title: app.name, backLabel: "Back to Permissions") {
            SectionLabel("May ask for")
            VStack(spacing: 0) {
                ForEach(app.permissions) { permission in
                    SettingsRow(isLast: permission == app.permissions.last) { row(permission) }
                }
            }
            .card()
            if let contacts = model.report?.contacts[app.id], !contacts.isEmpty {
                SectionLabel("Talked to")
                LazyVStack(spacing: 0) {
                    ForEach(contacts.prefix(60)) { contact in
                        let isTracker = Trackers.isTracker(contact.domain)
                        SettingsRow(isLast: contact.id == contacts.prefix(60).last?.id) {
                            HStack(spacing: 12) {
                                Text(contact.domain).font(.subheadline.monospaced()).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                Text(isTracker ? "Tracker · \(contact.hits)" : "\(contact.hits)").font(.subheadline).foregroundStyle(isTracker ? Theme.warning : Theme.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .card()
            }
            if !app.backgroundModes.isEmpty || app.adNetworks > 0 {
                SectionLabel("Also")
                VStack(spacing: 0) {
                    if !app.backgroundModes.isEmpty { ValueRow(title: "In the background", value: app.backgroundModes.map(Self.name).joined(separator: ", "), isLast: app.adNetworks == 0) }
                    if app.adNetworks > 0 { ValueRow(title: "Ad networks built in", value: "\(app.adNetworks)", isLast: true) }
                }
                .card()
            }
            Button("Open Settings") { SettingsLink.open(.app(app.id)) }.buttonStyle(MainButtonStyle())
            FinePrint("These are the reasons the app gives. iOS doesn’t tell other apps what you allowed, and only lets you change it in Settings.")
        }
    }

    private func row(_ permission: Permission) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: permission.symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 26, height: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(permission.title).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                if let text = app.text(for: permission), !text.isEmpty { Text("“\(text)”").font(.subheadline).foregroundStyle(Theme.secondary) }
                if let report = model.report, permission.reportName != nil {
                    if let use = report.use(of: permission, by: app.id) {
                        Text("Used \(use.count == 1 ? "once" : "\(use.count) times"), last \(use.last.formatted(date: .abbreviated, time: .shortened))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    } else {
                        Text("Not used in your report").font(.subheadline).foregroundStyle(Theme.good)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private static func name(_ mode: String) -> String {
        switch mode {
        case "audio": return "plays sound"
        case "location": return "location"
        case "voip": return "calls"
        case "fetch", "processing": return "updates itself"
        case "remote-notification": return "wakes for notifications"
        case "bluetooth-central", "bluetooth-peripheral": return "Bluetooth"
        default: return mode
        }
    }
}
