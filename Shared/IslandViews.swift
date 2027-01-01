import SwiftUI

// The island itself and its preview in the app are both made of these.

extension IslandContent {
    var tint: Color {
        Color(red: Double(color >> 16 & 0xFF) / 255, green: Double(color >> 8 & 0xFF) / 255, blue: Double(color & 0xFF) / 255)
    }

    /// Black on light colors, white on dark ones.
    fileprivate var onTint: Color {
        let light = 0.299 * Double(color >> 16 & 0xFF) + 0.587 * Double(color >> 8 & 0xFF) + 0.114 * Double(color & 0xFF)
        return light > 150 ? .black : .white
    }
}

struct IslandIcon: View {
    let content: IslandContent
    var size: CGFloat = 24

    var body: some View {
        Group {
            if let picture = content.picture.flatMap(UIImage.init) {
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                Image(systemName: content.symbol)
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(content.onTint)
                    .frame(width: size, height: size)
                    .background(content.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The left end of the closed island.
struct IslandLeading: View {
    let content: IslandContent

    var body: some View {
        switch content.layout {
        case .timer:
            ProgressView(timerInterval: content.start...max(content.start, content.end), countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.circular)
                .tint(content.tint)
                .frame(width: 22, height: 22)
        case .readings:
            Label(content.title, systemImage: content.symbol).foregroundStyle(content.tint).monospacedDigit()
        default:
            IslandIcon(content: content)
        }
    }
}

/// The right end of the closed island.
struct IslandTrailing: View {
    let content: IslandContent
    var isOver = false

    var body: some View {
        Group {
            switch content.layout {
            case .journey: if isOver { Image(systemName: "checkmark").fontWeight(.bold) } else { TimeLeft(end: content.end) }
            case .player: Image(systemName: "waveform")
            case .timer: ClockLeft(content: content, isOver: isOver).frame(maxWidth: 56)
            case .days: if isOver { Text("Today") } else { TimeLeft(end: content.end, inDays: true) }
            case .text: Text(content.title)
            case .readings: Text(content.status).monospacedDigit()
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(content.tint)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// "12 min". iOS keeps it right by itself.
struct TimeLeft: View {
    let end: Date
    var inDays = false

    var body: some View {
        if #available(iOS 18.0, *) {
            Text(TimeDataSource<Date>.currentDate, format: SystemFormatStyle.DateOffset(
                to: end, allowedFields: inDays ? [.day, .hour] : [.hour, .minute], maxFieldCount: 1, sign: .never
            ))
        } else if inDays {
            let days = Calendar.current.dateComponents([.day], from: .now, to: end).day ?? 0
            Text(days == 1 ? "1 day" : "\(max(0, days)) days")
        } else {
            Text(timerInterval: .now...max(.now, end), countsDown: true).monospacedDigit().frame(maxWidth: 56)
        }
    }
}

/// "4:12", down to zero.
struct ClockLeft: View {
    let content: IslandContent
    var isOver = false

    var body: some View {
        if isOver { Text("0:00") } else {
            Text(timerInterval: content.start...max(content.start, content.end), countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

/// The top of the open island, next to the camera.
struct IslandTitle: View {
    let content: IslandContent

    var body: some View {
        HStack(spacing: 10) {
            IslandIcon(content: content, size: content.layout == .player ? 48 : 34)
            if content.layout == .journey { Text(content.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .padding(.leading, 6)
    }
}

/// The open island below the camera, and most of what the Lock Screen shows.
struct IslandBody: View {
    let content: IslandContent
    var isOver = false

    var body: some View {
        switch content.layout {
        case .journey: journey
        case .player: player
        case .timer: timer
        case .days: days
        case .text: Text(content.title).font(.title3.weight(.semibold)).lineLimit(3).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        case .readings: EmptyView()
        }
    }

    private var journey: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isOver ? content.lastStatus : content.status).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                ForEach(content.parts, id: \.self) { part in
                    ProgressView(timerInterval: part, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(content.tint)
                }
            }
            .accessibilityHidden(true)
            HStack {
                Text(content.detail).lineLimit(1)
                Spacer(minLength: 8)
                Text(content.end, style: .time)
            }
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var player: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(content.title).font(.headline).lineLimit(1)
            Text(content.detail).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            ProgressView(timerInterval: content.start...max(content.start, content.end), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(content.tint)
            HStack {
                Text(timerInterval: content.start...max(content.start, content.end), countsDown: false)
                Spacer()
                Text(timerInterval: content.start...max(content.start, content.end), countsDown: true).multilineTextAlignment(.trailing)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var timer: some View {
        HStack {
            Text(content.title).font(.headline).lineLimit(1)
            Spacer(minLength: 8)
            ClockLeft(content: content, isOver: isOver).font(.system(size: 40, weight: .semibold).monospacedDigit()).foregroundStyle(content.tint)
        }
    }

    private var days: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title).font(.headline).lineLimit(1)
                Text(content.end, style: .date).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 8)
            Group { if isOver { Text("Today") } else { TimeLeft(end: content.end, inDays: true) } }.font(.title.weight(.bold)).foregroundStyle(content.tint)
        }
    }
}
