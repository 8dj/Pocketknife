import PhotosUI
import SwiftUI

/// Everything about one of them that can be changed.
struct IslandEditor: View {
    let kind: IslandKind
    let canStart: Bool
    @ObservedObject private var model = IslandModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var pictureFailed = false

    private static let colors: [UInt32] = [0xB9ADFE, 0xF472B6, 0xF87171, 0xFB923C, 0xFACC15, 0x4ADE80, 0x2DD4BF, 0x38BDF8, 0xFFFFFF]

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(kind.title).font(.title2.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer()
                GlassRoundButton(symbol: "xmark", label: "Close") { dismiss() }
            }
            IslandPreview(content: settings.wrappedValue.preview(of: kind))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    texts
                    if kind != .text { time }
                    if kind != .timer { looks }
                }
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 10) {
                if model.running.contains(kind) {
                    Button("Take it off") { Task { await model.stop(kind) } }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                }
                Button(model.running.contains(kind) ? "Start again" : "Show it") {
                    Task {
                        await model.start(kind)
                        if model.problem == nil { dismiss() }
                    }
                }
                .buttonStyle(MainButtonStyle())
                .disabled(!canStart)
            }
            if let problem = model.problem { Text(problem).font(.footnote).foregroundStyle(Theme.warning) }
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .background(Theme.background.ignoresSafeArea())
        .onChange(of: picked) { Task { await usePicture() } }
    }

    private var settings: Binding<IslandSettings> { Binding(get: { model[kind] }, set: { model[kind] = $0 }) }

    // MARK: - Words

    private var texts: some View {
        VStack(spacing: 0) {
            field(kind.nameLabel, settings.name, isLast: kind.detailLabel == nil && settings.wrappedValue.steps.isEmpty)
            if let label = kind.detailLabel { field(label, settings.detail, isLast: settings.wrappedValue.steps.isEmpty) }
            ForEach(settings.wrappedValue.steps.indices, id: \.self) { index in
                let isLast = index == settings.wrappedValue.steps.count - 1
                field(isLast ? "At the end" : index == 0 ? "First" : "Then", step(index), isLast: isLast)
            }
        }
        .card()
    }

    private func step(_ index: Int) -> Binding<String> {
        Binding(get: { model[kind].steps.indices.contains(index) ? model[kind].steps[index] : "" }, set: { model[kind].steps[index] = $0 })
    }

    private func field(_ label: String, _ text: Binding<String>, isLast: Bool) -> some View {
        SettingsRow(isLast: isLast) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary)
                TextField(label, text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(IslandSettings.longestText)) }))
                    .foregroundStyle(Theme.text)
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: - Time

    @ViewBuilder
    private var time: some View {
        if kind == .countdown {
            DatePicker("Date", selection: settings.date, in: Date.now.addingTimeInterval(86_400)..., displayedComponents: .date)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 20)
                .frame(minHeight: 60)
                .card()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Takes").foregroundStyle(Theme.text)
                    Spacer()
                    Text(Duration.seconds(settings.wrappedValue.minutes * 60), format: .units(allowed: [.hours, .minutes], width: .wide))
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(get: { Double(settings.wrappedValue.minutes) }, set: { settings.wrappedValue.minutes = Int($0) }),
                    in: minutes, step: kind == .flight ? 5 : 1
                ) { Text("Minutes") }
                .tint(Theme.fill)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .card()
        }
    }

    private var minutes: ClosedRange<Double> {
        switch kind {
        case .flight: return 30...480
        case .ride: return 1...30
        case .music: return 1...10
        default: return 1...120
        }
    }

    // MARK: - Looks

    private var looks: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $picked, matching: .images) {
                        Group {
                            if let picture = settings.wrappedValue.picture.flatMap(UIImage.init) {
                                Image(uiImage: picture).resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo.badge.plus").font(.title3).foregroundStyle(Theme.accent)
                            }
                        }
                        .frame(width: 48, height: 48)
                        .background(Theme.chip)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.fill, lineWidth: settings.wrappedValue.picture == nil ? 0 : 3))
                    }
                    .accessibilityLabel("Use your own picture")
                    ForEach(kind.symbols, id: \.self) { symbol in
                        let isOn = settings.wrappedValue.picture == nil && settings.wrappedValue.symbol == symbol
                        Button {
                            settings.wrappedValue.picture = nil
                            settings.wrappedValue.symbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.title3)
                                .foregroundStyle(isOn ? .white : Theme.text)
                                .frame(width: 48, height: 48)
                                .background(isOn ? Theme.fill : Theme.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            if pictureFailed { Text("This picture can’t be used. Try another one.").font(.footnote).foregroundStyle(Theme.warning).padding(.horizontal, 20) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Self.colors, id: \.self) { color in
                        let isOn = settings.wrappedValue.color == color
                        Button { settings.wrappedValue.color = color } label: {
                            Circle()
                                .fill(Color(rgb: color))
                                .frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                                .padding(5)
                                .overlay(Circle().strokeBorder(Theme.fill, lineWidth: isOn ? 3 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Color \(String(color, radix: 16))")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    ColorPicker("Another color", selection: Binding(
                        get: { Color(rgb: settings.wrappedValue.color) }, set: { settings.wrappedValue.color = UIColor($0).rgb }
                    ), supportsOpacity: false)
                    .labelsHidden()
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 16)
        .card()
    }

    private func usePicture() async {
        guard let item = picked else { return }
        picked = nil
        let picture = (try? await item.loadTransferable(type: Data.self)).flatMap(TinyPicture.make)
        pictureFailed = picture == nil
        if let picture { settings.wrappedValue.picture = picture }
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

private extension UIColor {
    var rgb: UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
}
