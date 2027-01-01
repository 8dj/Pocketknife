import SwiftUI

/// Plain colors make dead pixels and stains stand out.
struct ScreenTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var step = -1
    private let colors: [(name: String, color: Color)] = [("White", .white), ("Red", .init(red: 1, green: 0, blue: 0)), ("Green", .init(red: 0, green: 1, blue: 0)), ("Blue", .init(red: 0, green: 0, blue: 1)), ("Black", .black)]

    var body: some View {
        if colors.indices.contains(step) {
            colors[step].color
                .ignoresSafeArea()
                .onTapGesture { step += 1 }
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .accessibilityElement()
                .accessibilityLabel("\(colors[step].name). Tap for the next color")
                .accessibilityAddTraits(.isButton)
        } else if step < 0 {
            TestPage(test: .screen, text: "Five plain colors fill the screen. Look for dots, lines and stains, and tap for the next one.", stop: { finish(nil, nil) }) {
                BigSymbol(name: CheckupTest.screen.symbol)
            } answers: {
                Button("Start") { step = 0 }.buttonStyle(MainButtonStyle())
            }
        } else {
            TestPage(test: .screen, text: "Was every color even, without dots or lines?", stop: { finish(nil, nil) }) {
                BigSymbol(name: CheckupTest.screen.symbol)
            } answers: {
                YesNo(yes: "Yes, all even", no: "No, I saw something") { finish($0, "The screen has spots or lines") }
                Button("Look again") { step = 0 }.foregroundStyle(Theme.accent).frame(minHeight: 44)
            }
        }
    }
}

/// Every square has to feel the finger once.
struct TouchTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var grid = TouchGrid(columns: 6, rows: 12)

    var body: some View {
        GeometryReader { space in
            Canvas { context, size in
                let width = size.width / CGFloat(grid.columns), height = size.height / CGFloat(grid.rows)
                for index in 0..<grid.columns * grid.rows {
                    let square = CGRect(x: CGFloat(index % grid.columns) * width, y: CGFloat(index / grid.columns) * height, width: width, height: height)
                    context.fill(Path(roundedRect: square.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 6), with: .color(grid.hit.contains(index) ? Theme.fill : Theme.chip))
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { grid.touch(x: $0.location.x / space.size.width, y: $0.location.y / space.size.height) }
                    .onEnded { _ in grid.lift() }
            )
        }
        .ignoresSafeArea()
        .background(Theme.background.ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .overlay {
            VStack(spacing: 2) {
                Text("Rub over every square").font(.title3.bold()).foregroundStyle(Theme.text)
                Text("\(grid.left) left").foregroundStyle(Theme.glassSecondary).monospacedDigit()
            }
            .padding(18)
            .glass(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            Button(grid.hit.isEmpty ? "Stop" : "Some don’t answer") {
                finish(grid.hit.isEmpty ? nil : false, "\(grid.left) spots on the screen don’t feel touches")
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 24)
            .frame(minHeight: 48)
            .glass(in: Capsule(), interactive: true)
            .padding(.bottom, 120)
        }
        .onChange(of: grid.left) { if grid.left == 0 { finish(true, nil) } }
    }
}
