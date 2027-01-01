import SwiftUI

struct CaptureView: View {
    @ObservedObject private var model = CaptureModel.shared
    @State private var isSharing = false

    var body: some View {
        ToolPage(title: "Packet capture") {
            HStack(spacing: 14) {
                ToolIcon(symbol: model.phase == .running ? "record.circle" : "point.3.connected.trianglepath.dotted")
                    .symbolEffect(.pulse, isActive: model.phase == .running)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold()).foregroundStyle(Theme.text)
                    Text(model.phase == .idle ? "See every packet your apps send" : summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                Button(model.phase == .running ? "Stop" : "Start") { if model.phase == .running { model.stop() } else { model.start() } }
                    .buttonStyle(PillButtonStyle(isProminent: model.phase != .running))
            }
            .padding(18)
            .card()
            if case .failed(let problem) = model.phase { ProblemCard(problem: problem) { model.start() } }
            if !model.state.rows.isEmpty {
                SectionLabel("Connections")
                LazyVStack(spacing: 0) {
                    ForEach(model.state.rows.prefix(200)) { row in
                        SettingsRow(isLast: row.id == model.state.rows.prefix(200).last?.id) { connection(row) }
                    }
                }
                .card()
            } else if model.phase == .running {
                WaitingCard(text: "Waiting for the first packet…")
            }
            if model.phase == .done && model.state.packets > 0 {
                Button("Save .pcap file") { isSharing = true }.buttonStyle(MainButtonStyle())
            }
            if model.state.isFull { FinePrint("It stopped by itself, because the file was getting too big.") }
            FinePrint("It goes on while you use other apps. Open the file in Wireshark on a computer. The contents stay encrypted: you see who talks to whom, not what they say.")
        }
        .sheet(isPresented: $isSharing) { ShareSheet(urls: [model.file]) }
    }

    private var title: String {
        switch model.phase {
        case .idle: return "Ready"
        case .running: return "Capturing…"
        case .done: return "Captured"
        case .failed: return "Stopped"
        }
    }

    private var summary: String {
        "\(model.state.packets.formatted()) packets · \(Int64(model.state.bytes).formatted(.byteCount(style: .file)))"
    }

    private func connection(_ row: CaptureLedger.Row) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name(of: row.process)).font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                Text("\(row.host):\(String(row.port))")
                    .font(.footnote.monospaced())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.kind)
                Text(Int64(row.bytes).formatted(.byteCount(style: .file))).monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
