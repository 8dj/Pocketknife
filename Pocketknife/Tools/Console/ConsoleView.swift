import SwiftUI

struct ConsoleView: View {
    @StateObject private var runner = FeedRunner()
    @State private var book = LogBook()
    @State private var isPaused = false
    @State private var names: [String: String] = [:]
    @State private var shared: SharedFile?

    var body: some View {
        ToolPage(title: "Console") {
            SearchField(prompt: "Search the log", text: $book.search)
            filters
            if let problem = runner.problem { ProblemCard(problem: problem) { runner.retry() } }
            log
        } buttons: {
            GlassRoundButton(symbol: "trash", label: "Clear") { book.clear() }
            GlassRoundButton(symbol: "square.and.arrow.up", label: "Share the log", action: share)
                .disabled(book.lines.isEmpty)
            GlassRoundButton(symbol: isPaused ? "play.fill" : "pause.fill", label: isPaused ? "Continue" : "Pause") { isPaused.toggle() }
        }
        .whileOpen(runner) {
            Task { names = await AppLibrary.shared.namesByExecutable() }
            await runner.run({ LogFeed.batches() }) { batch in
                if !isPaused { book.add(batch) }
            }
        }
        .sheet(item: $shared) { ShareSheet(file: $0) }
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ChoiceChip(title: "Everything", isOn: book.filter == .everything) { book.filter = .everything }
                ChoiceChip(title: "Errors", isOn: book.filter == .errors) { book.filter = .errors }
                Menu {
                    ForEach(book.processes.prefix(40), id: \.self) { process in
                        Button(name(of: process)) { book.filter = .process(process) }
                    }
                } label: {
                    ChipLabel(title: oneProcess ?? "One app", isOn: oneProcess != nil, showsArrow: true)
                }
                .disabled(book.processes.isEmpty)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private var oneProcess: String? {
        if case .process(let process) = book.filter { return name(of: process) }
        return nil
    }

    private var log: some View {
        LazyVStack(spacing: 0) {
            if book.shown.isEmpty {
                Text(emptyText)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
            ForEach(book.shown) { line in
                LogRow(line: line, name: name(of: line.process))
            }
        }
        .card()
    }

    private var emptyText: String {
        if runner.phase == .waiting { return "Listening to your iPhone…" }
        return book.lines.isEmpty ? "Nothing here yet" : "Nothing matches"
    }

    private func name(of process: String) -> String { names[process] ?? ProcessName.friendly(process) }

    private func share() {
        shared = SharedFile(name: "Pocketknife log.txt", data: Data(book.text().utf8))
    }
}

private struct LogRow: View {
    let line: LogLine
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                if line.level == .error {
                    Text("Error").font(.footnote.weight(.semibold)).foregroundStyle(Theme.warning)
                }
                Spacer()
                Text(line.time, format: .dateTime.hour().minute().second())
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.secondary)
            }
            Text(line.text.isEmpty ? " " : line.text)
                .font(.footnote.monospaced())
                .foregroundStyle(Theme.glassSecondary)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .padding(.trailing, 18)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .padding(.leading, 18)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = "\(line.process): \(line.text)" }
        }
        .accessibilityElement(children: .combine)
    }
}
