import SwiftUI

struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Project: Identifiable {
        let name: String
        let role: String
        let license: String
        let url: URL
        var id: String { name }
    }

    private let projects = [
        Project(name: "RouteSim", role: "Routes and movement", license: "MIT", url: URL(string: "https://github.com/funeralized/RouteSim")!),
        Project(name: "StikDebug", role: "Device connection and JIT scripts", license: "AGPL-3.0", url: URL(string: "https://github.com/StikDebug/StikDebug")!),
        Project(name: "idevice", role: "iPhone services library", license: "MIT", url: URL(string: "https://github.com/jkcoxson/idevice")!),
        Project(name: "yt-dlp", role: "How sites describe their videos", license: "Unlicense", url: URL(string: "https://github.com/yt-dlp/yt-dlp")!)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GlassRoundButton(symbol: "chevron.left", label: "Back to Settings") { dismiss() }

                Text("Credits")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)

                SettingsGroup(note: "Pocketknife is open source under AGPL-3.0. Thanks to the projects it builds on.") {
                    ForEach(projects) { project in
                        SettingsRow(isLast: project.id == projects.last?.id) {
                            Link(destination: project.url) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(project.name).fontWeight(.medium).foregroundStyle(Theme.text)
                                        Spacer()
                                        Text(project.license).foregroundStyle(Theme.secondary)
                                    }
                                    Text(project.role).font(.subheadline).foregroundStyle(Theme.secondary)
                                }
                                .padding(.vertical, 14)
                            }
                        }
                    }
                }

                SettingsGroup {
                    SettingsRow {
                        Link(destination: AppInfo.sourceCode) { LinkLabel(title: "Pocketknife source code") }
                    }
                    SettingsRow(isLast: true) {
                        NavigationLink { LicensesView() } label: { LinkLabel(title: "License texts") }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .swipeBack { dismiss() }
    }
}

/// The full license texts, which have to travel with the app.
private struct LicensesView: View {
    private struct License: Identifiable {
        let title: String
        let file: String
        var id: String { file }

        var text: String {
            Bundle.main.url(forResource: file, withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "See github.com/8dj/Pocketknife."
        }
    }

    private let licenses = [
        License(title: "Pocketknife and StikDebug", file: "AGPL-3.0"),
        License(title: "RouteSim", file: "RouteSim-MIT"),
        License(title: "idevice", file: "idevice-MIT"),
        License(title: "GitHub icon (Octicons)", file: "Octicons-MIT")
    ]

    var body: some View {
        List(licenses) { license in
            NavigationLink(license.title) {
                ScrollView {
                    Text(license.text)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle(license.title)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationTitle("License texts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
