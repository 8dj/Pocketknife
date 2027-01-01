import SwiftUI

struct JitView: View {
    @ObservedObject private var model = JitModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ToolPage(title: "JIT") {
            HStack(spacing: 14) {
                ToolIcon(symbol: "bolt.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(JitSupport.isKnown ? "JIT is ready" : "Not for this iOS yet").font(.title3.bold()).foregroundStyle(Theme.text)
                    Text("\(DeviceInfo.name) on \(DeviceInfo.system)").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .card()
            SignedApps(label: "Your apps") { app in row(app) }
            FinePrint(
                JitSupport.needsScript
                    ? "JIT makes emulators and some games much faster. It only works with apps that are signed with a development certificate and made for it. Hold one to use another script."
                    : "JIT makes emulators and some games much faster. It only works with apps that are signed with a development certificate, and lasts until the app is closed."
            )
        }
        .task(id: scenePhase) { if scenePhase == .active { await model.refresh() } }
    }

    @ViewBuilder
    private func row(_ app: InstalledApp) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                AppIcon(app: app, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.body.weight(.semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(subtitle(of: app)).font(.subheadline).foregroundStyle(isOn(app) ? Theme.good : Theme.secondary)
                }
                Spacer(minLength: 0)
                switch model.phases[app.id] {
                case .starting: ProgressView().padding(.trailing, 20)
                case .on: Button("Stop") { model.stop(app) }.buttonStyle(PillButtonStyle(isProminent: false))
                default: Button("Enable") { model.start(app) }.buttonStyle(PillButtonStyle()).disabled(!JitSupport.isKnown)
                }
            }
            if case .failed(let problem) = model.phases[app.id] {
                Text(problem.message).font(.footnote).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                Button("Copy details for a bug report") { UIPasteboard.general.string = problem.report }.font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu {
            if JitSupport.needsScript {
                ForEach(JitScript.allCases) { script in
                    Button { model.use(script, for: app) } label: {
                        if model.script(for: app) == script { Label(script.title, systemImage: "checkmark") } else { Text(script.title) }
                    }
                }
            }
        }
    }

    private func isOn(_ app: InstalledApp) -> Bool { if case .on = model.phases[app.id] { return true } else { return false } }

    private func subtitle(of app: InstalledApp) -> String {
        if isOn(app) { return "JIT is on" }
        if model.phases[app.id] == .starting { return "Opening it…" }
        guard JitSupport.needsScript else { return app.version.map { "Version \($0)" } ?? "" }
        return JitScript.known(for: app.name) == nil ? "May not be made for it" : "Made for it"
    }
}

/// The apps a debugger may look into, for JIT and RAM boost.
struct SignedApps<Row: View>: View {
    let label: String
    @ViewBuilder let row: (InstalledApp) -> Row
    @ObservedObject private var library = AppLibrary.shared
    @State private var problem: Problem?
    @State private var attempt = 0

    private var apps: [InstalledApp] { library.apps.filter { $0.allowsDebugging && $0.id != Bundle.main.bundleIdentifier } }

    var body: some View {
        Group {
            if let problem {
                ProblemCard(problem: problem) { attempt += 1 }
            } else if library.apps.isEmpty {
                WaitingCard(text: "Looking at your apps…")
            } else if apps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("None of your apps allow it").font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                    Text("Apps from the App Store never do. Apps you signed yourself do when the certificate is for development.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            } else {
                SectionLabel(label)
                VStack(spacing: 0) { ForEach(apps) { app in SettingsRow(isLast: app.id == apps.last?.id) { row(app) } } }.card()
            }
        }
        .task(id: attempt) {
            problem = nil
            do { await AppIcons.shared.load(try await library.load(fresh: attempt > 0)) } catch { if !Task.isCancelled { problem = Problem(error) } }
        }
    }
}
