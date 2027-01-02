import CoreMotion
import PhotosUI
import SwiftUI

struct CardsView: View {
    @ObservedObject private var model = CardsModel.shared
    @ObservedObject private var wallet = WalletModel.shared
    @State private var picked: PhotosPickerItem?
    @State private var isPicking = false
    @State private var leaving: CardsModel.Card?
    @State private var isAskingToDelete = false
    @State private var isDropping = false
    @State private var isSettingUpWallet = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ToolPage(title: "Cards") {
            if model.cards.isEmpty {
                Button { isPicking = true } label: { slot }.buttonStyle(.plain)
            } else {
                ForEach(model.cards) { card in
                    Button { model.show(card) } label: {
                        CardPicture(card: card)
                            .frame(maxWidth: card.isTall ? 250 : .infinity)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Card")
                    .accessibilityHint("Shows it in full size")
                    .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { leaving = card; isAskingToDelete = true } }
                    if WalletModel.isThere { walletButton(card) }
                }
            }
            if let problem = model.problem { Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning).padding(.horizontal, 6) }
            StepList(title: "Open it with a double tap on the back", steps: [
                "Open Settings, then **Accessibility**, **Touch**, **Back Tap**.", "Choose **Double Tap**.", "Pick **Show my card** under Shortcuts."
            ])
            if WalletModel.isThere, wallet.certificate != nil {
                Button { isSettingUpWallet = true } label: { LinkLabel(title: "Apple Wallet certificate").padding(.horizontal, 20) }
                    .buttonStyle(.plain)
                    .card()
            }
            FinePrint("Tap a card to show it, hold it to delete it.")
        } buttons: {
            if !model.cards.isEmpty { GlassRoundButton(symbol: "plus", label: "Add a card") { isPicking = true } }
        }
        .dropDestination(for: DroppedPicture.self) { pictures, _ in
            pictures.forEach { model.add($0.data) }
            return !pictures.isEmpty
        } isTargeted: { isDropping = $0 }
        .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images)
        .onChange(of: picked) {
            guard let item = picked else { return }
            picked = nil
            Task { if let data = try? await item.loadTransferable(type: Data.self) { withAnimation { model.add(data) } } else { model.problem = "iOS didn’t hand over the picture." } }
        }
        .confirmationDialog("Delete this card?", isPresented: $isAskingToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let leaving else { return }
                withAnimation { model.delete(leaving) }
                wallet.forget(leaving.id)
            }
        }
        .navigationDestination(isPresented: $isSettingUpWallet) { WalletView() }
        // Cards can be taken out of Wallet meanwhile.
        .task(id: scenePhase) { if scenePhase == .active { await wallet.refresh() } }
        .sheet(item: $wallet.offer, onDismiss: { Task { await wallet.refresh() } }) { WalletSheet(controller: $0.controller).ignoresSafeArea() }
    }

    @ViewBuilder
    private func walletButton(_ card: CardsModel.Card) -> some View {
        Group {
            if let link = wallet.added[card.id] {
                Button { UIApplication.shared.open(link) } label: { Label("Show in Wallet", systemImage: "checkmark.circle.fill") }
                    .buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
            } else if wallet.making == card.id {
                ProgressView().frame(maxWidth: .infinity, minHeight: 50)
            } else {
                AddToWalletButton { if wallet.certificate == nil { isSettingUpWallet = true } else { Task { await wallet.add(card) } } }
                    .frame(height: 50)
            }
        }
        .frame(maxWidth: card.isTall ? 250 : .infinity)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
        if let failure = wallet.failure, failure.card == card.id {
            ProblemCard(problem: failure.problem) { Task { await wallet.add(card) } }
        }
    }

    private var slot: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo").font(.system(size: 30, weight: .medium))
            Text("Drop your picture").font(.body.weight(.semibold))
        }
        .foregroundStyle(Theme.secondary)
        .frame(maxWidth: .infinity)
        .aspectRatio(CardPicture.shape, contentMode: .fit)
        .background(Theme.fill.opacity(isDropping ? 0.35 : 0.14), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Chooses a picture from your photos")
    }
}

private struct DroppedPicture: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation { DataRepresentation(importedContentType: .image) { DroppedPicture(data: $0) } }
}

/// Only the picture, as big as a real card is wide.
struct CardPicture: View {
    /// The one shape all bank and member cards have.
    static let shape: CGFloat = 85.6 / 53.98
    let card: CardsModel.Card

    var body: some View {
        Color.clear
            .aspectRatio(card.isTall ? 1 / Self.shape : Self.shape, contentMode: .fit)
            .overlay { Image(uiImage: card.picture).resizable().scaledToFill() }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}

/// The card by itself on a dark screen, bright enough to be scanned. It leans a little with the iPhone.
struct ShownCard: View {
    let card: CardsModel.Card
    let close: () -> Void
    @State private var manager = CMMotionManager()
    @State private var lean = CGSize.zero
    @State private var brightness: CGFloat?
    @State private var hasArrived = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CardPicture(card: card)
                .overlay {
                    // A little light that wanders over it.
                    LinearGradient(colors: [.white.opacity(0), .white.opacity(0.16), .white.opacity(0)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .offset(x: lean.width * 9, y: lean.height * 9)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .rotation3DEffect(.degrees(lean.width), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(-lean.height), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .padding(18)
                .offset(y: hasArrived ? 0 : 420)
                .accessibilityLabel("Your card")
                .accessibilityAddTraits(.isImage)
        }
        .statusBarHidden()
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityAction(.escape, close)
        .accessibilityHint("Tap to close")
        .onAppear {
            light(true)
            withAnimation(.spring(duration: 0.55, bounce: 0.25)) { hasArrived = true }
        }
        .onDisappear { light(false); manager.stopDeviceMotionUpdates() }
        // The rest of iOS shouldn't stay bright.
        .onChange(of: scenePhase) { light(scenePhase == .active) }
        .task { await follow() }
    }

    private func light(_ isOn: Bool) {
        if isOn, brightness == nil {
            brightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1
        } else if !isOn, let before = brightness {
            UIScreen.main.brightness = before
            brightness = nil
        }
    }

    private func follow() async {
        guard manager.isDeviceMotionAvailable, !reducesMotion else { return }
        manager.startDeviceMotionUpdates()
        var middle: CMAttitude?
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(33))
            guard let attitude = manager.deviceMotion?.attitude else { continue }
            guard let start = middle else { middle = attitude.copy() as? CMAttitude; continue }
            attitude.multiply(byInverseOf: start)
            func part(_ angle: Double) -> CGFloat { max(-12, min(12, angle * 180 / .pi * 0.5)) }
            withAnimation(.linear(duration: 0.05)) { lean = CGSize(width: part(attitude.roll), height: part(attitude.pitch)) }
        }
    }
}
