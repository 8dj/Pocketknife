import SwiftUI

/// The island the way it will look. A tap opens and closes it, like holding the real one.
struct IslandPreview: View {
    let content: IslandContent
    @State private var isOpen = false

    var body: some View {
        island
            .frame(maxWidth: .infinity, minHeight: isOpen ? 0 : 92, alignment: .top)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .padding(.horizontal, 12)
            .background(
                LinearGradient(colors: [Theme.fill.opacity(0.35), Theme.fill.opacity(0.2)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.bouncy) { isOpen.toggle() } }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("island-preview")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(isOpen ? "Closes the preview" : "Opens the preview")
    }

    private var island: some View {
        Group {
            if isOpen { open } else { closed }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background(.black, in: RoundedRectangle(cornerRadius: isOpen ? 40 : 19, style: .continuous))
    }

    private var closed: some View {
        HStack(spacing: 0) {
            IslandLeading(content: content).padding(.leading, 8)
            // The camera sits here.
            Spacer(minLength: 92)
            IslandTrailing(content: content).padding(.trailing, 10)
        }
        .frame(width: 246, height: 38)
    }

    private var open: some View {
        VStack(alignment: .leading, spacing: 10) {
            if content.layout == .journey || content.layout == .player {
                HStack {
                    IslandTitle(content: content)
                    Spacer(minLength: 60)
                    if content.layout == .journey { IslandTrailing(content: content) }
                }
            }
            IslandBody(content: content).padding(.horizontal, 6)
        }
        .padding(16)
    }
}
