import AVFoundation
import CoreLocation
import CoreMotion
import LocalAuthentication
import SwiftUI

struct FlashTest: View {
    let finish: (Bool?, String?) -> Void
    private let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)

    var body: some View {
        TestPage(test: .flash, text: canShine ? "Look at the back. Is the light on?" : "iOS says that the light can’t be used right now. It may be too hot.", stop: { finish(nil, nil) }) {
            BigSymbol(name: canShine ? "flashlight.on.fill" : "flashlight.slash")
        } answers: {
            YesNo(yes: "Yes, it’s bright", no: "No") { finish($0, "The flash doesn’t light up") }
        }
        .onAppear { shine(true) }
        .onDisappear { shine(false) }
    }

    private var canShine: Bool { camera?.hasTorch == true && camera?.isTorchAvailable == true }

    private func shine(_ isOn: Bool) {
        guard let camera, canShine, (try? camera.lockForConfiguration()) != nil else { return }
        camera.torchMode = isOn ? .on : .off
        camera.unlockForConfiguration()
    }
}

struct FaceTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var message: String?
    @State private var isSetUp = true

    var body: some View {
        TestPage(test: .faceID, text: message ?? (Biometry.symbol == "touchid" ? "Put your finger on the button." : "Look at your iPhone."), stop: { finish(nil, nil) }) {
            BigSymbol(name: Biometry.symbol)
        } answers: {
            if message != nil {
                if isSetUp {
                    Button("Try again") { Task { await look() } }.buttonStyle(MainButtonStyle())
                    Button("It doesn’t work") { finish(false, "\(Biometry.name) doesn’t recognize you") }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                } else {
                    Button("Done") { finish(nil, nil) }.buttonStyle(MainButtonStyle())
                }
            }
        }
        .task { await look() }
    }

    private func look() async {
        message = nil
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &problem) else {
            isSetUp = (problem as? LAError)?.code == .biometryLockout
            message = (problem as? LAError)?.code == .biometryNotEnrolled ? "Set up \(Biometry.name) in Settings first, then come back." : problem?.localizedDescription ?? "\(Biometry.name) isn’t available."
            return
        }
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Checks that it works")
            finish(true, nil)
        } catch { message = "It didn’t recognize you." }
    }
}

/// Turning the iPhone every way moves all three axes of both sensors.
struct MotionTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var manager = CMMotionManager()
    @State private var directions: Set<String> = []
    @State private var tilt = CGSize.zero
    @State private var isMissing = false
    private let all = ["left", "right", "forward", "back", "over", "up"]

    var body: some View {
        TestPage(test: .motion, text: isMissing ? "The motion sensors don’t answer." : "Tilt your iPhone in every direction, and turn it face down once.", stop: { finish(nil, nil) }) {
            ZStack {
                Circle().stroke(Theme.chip, lineWidth: 12)
                Circle().trim(from: 0, to: CGFloat(directions.count) / CGFloat(all.count))
                    .stroke(Theme.fill, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                Circle().fill(Theme.fill).frame(width: 44, height: 44).offset(tilt)
            }
            .frame(width: 220, height: 220)
            .animation(.snappy, value: directions)
            .accessibilityElement()
            .accessibilityLabel("\(directions.count) of \(all.count) directions")
        } answers: {
            Button("It doesn’t react") { finish(false, "The motion sensors don’t react") }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
        }
        .task {
            guard manager.isDeviceMotionAvailable else { isMissing = true; return }
            manager.startDeviceMotionUpdates()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let gravity = manager.deviceMotion?.gravity else { continue }
                tilt = CGSize(width: gravity.x * 84, height: -gravity.y * 84)
                if gravity.x < -0.6 { directions.insert("left") }
                if gravity.x > 0.6 { directions.insert("right") }
                if gravity.y > 0.5 { directions.insert("forward") }
                if gravity.y < -0.8 { directions.insert("back") }
                if gravity.z > 0.8 { directions.insert("over") }
                if gravity.z < -0.9 { directions.insert("up") }
                if directions.count == all.count { return finish(true, nil) }
            }
        }
        .onDisappear { manager.stopDeviceMotionUpdates() }
    }
}

/// Location services say where north is and where the iPhone is.
@MainActor
final class Bearings: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var heading: Double?
    @Published private(set) var location: CLLocation?
    @Published private(set) var isDenied = false
    private let manager = CLLocationManager()

    func start(heading: Bool) {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        if heading { manager.startUpdatingHeading() } else { manager.startUpdatingLocation() }
    }

    func stop() {
        manager.stopUpdatingHeading()
        manager.stopUpdatingLocation()
    }

    static var hasCompass: Bool { CLLocationManager.headingAvailable() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        MainActor.assumeIsolated { if heading.headingAccuracy >= 0 { self.heading = heading.magneticHeading } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { location = locations.last }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { isDenied = [.denied, .restricted].contains(manager.authorizationStatus) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

struct CompassTest: View {
    let finish: (Bool?, String?) -> Void
    @StateObject private var bearings = Bearings()
    /// The circle in eight parts. Each has to be faced once.
    @State private var seen: Set<Int> = []

    var body: some View {
        TestPage(test: .compass, text: Bearings.hasCompass ? "Hold it flat and turn around once, away from metal." : "This device has no compass, or it doesn’t answer.", stop: { finish(nil, nil) }) {
            ZStack {
                ForEach(0..<8, id: \.self) { part in
                    Circle().trim(from: CGFloat(part) / 8 + 0.008, to: CGFloat(part + 1) / 8 - 0.008)
                        .stroke(seen.contains(part) ? Theme.fill : Theme.chip, lineWidth: 12)
                }
                .rotationEffect(.degrees(-90))
                Image(systemName: "location.north.fill").font(.system(size: 64)).foregroundStyle(Theme.accent)
                    .rotationEffect(.degrees(-(bearings.heading ?? 0)))
            }
            .frame(width: 220, height: 220)
            .accessibilityElement()
            .accessibilityLabel("\(seen.count) of 8 directions")
        } answers: {
            Button("It doesn’t follow") { finish(false, "The compass doesn’t follow") }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
        }
        .onAppear { bearings.start(heading: true) }
        .onDisappear { bearings.stop() }
        .onChange(of: bearings.heading) {
            guard let heading = bearings.heading else { return }
            seen.insert(Int(heading / 45) % 8)
            if seen.count == 8 { finish(true, nil) }
        }
    }
}

struct LocationTest: View {
    let finish: (Bool?, String?) -> Void
    @StateObject private var bearings = Bearings()
    @State private var isLate = false

    private var isFake: Bool { bearings.location?.sourceInformation?.isSimulatedBySoftware == true || LocationModel.shared.isFaking }

    var body: some View {
        TestPage(test: .gps, text: text, stop: { finish(nil, nil) }) {
            VStack(spacing: 18) {
                BigSymbol(name: isFake ? "location.slash" : "location.fill")
                if let accuracy = bearings.location?.horizontalAccuracy, accuracy >= 0, !isFake {
                    Text("Within \(Int(accuracy.rounded())) m").font(.title3.bold()).monospacedDigit().foregroundStyle(Theme.text)
                }
            }
        } answers: {
            if isLate || bearings.isDenied || isFake {
                Button("Stop") { finish(nil, nil) }.buttonStyle(MainButtonStyle())
                if isLate && !isFake && !bearings.isDenied {
                    Button("It doesn’t find me outside either") { finish(false, "GPS doesn’t find a position") }.buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                }
            }
        }
        .task {
            bearings.start(heading: false)
            try? await Task.sleep(for: .seconds(30))
            isLate = true
        }
        .onDisappear { bearings.stop() }
        .onChange(of: bearings.location) {
            // Wi-Fi alone gets to about 35 meters. Anything better needs satellites.
            if !isFake, let accuracy = bearings.location?.horizontalAccuracy, (0...25).contains(accuracy) { finish(true, nil) }
        }
    }

    private var text: String {
        if isFake { return "Your fake location is on. Stop it in Location first, or this only tests the fake one." }
        if bearings.isDenied { return "Allow your location in Settings first." }
        return isLate ? "It’s taking long. Try next to a window or outside." : "Looking for satellites…"
    }
}

struct ButtonTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var pressed: Set<String> = []
    @State private var volume: Float = 0.5
    @Environment(\.scenePhase) private var scenePhase
    private let all = [("up", "Volume up"), ("down", "Volume down"), ("side", "Side button, then unlock again")]

    var body: some View {
        TestPage(test: .buttons, text: text, stop: { finish(nil, nil) }) {
            VStack(spacing: 0) {
                ForEach(all, id: \.0) { key, title in
                    HStack {
                        Text(title).foregroundStyle(Theme.text)
                        Spacer()
                        if pressed.contains(key) { CheckBadge() } else { Circle().stroke(Theme.line, lineWidth: 2).frame(width: 22, height: 22) }
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 60)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(pressed.contains(key) ? "Works" : "Not pressed yet")
                }
            }
            .card()
        } answers: {
            Button("One doesn’t work") {
                finish(false, (all.first { !pressed.contains($0.0) }?.1.components(separatedBy: ",").first ?? "A button") + " doesn’t work")
            }
            .buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
        }
        .task {
            let session = AVAudioSession.sharedInstance()
            // The volume only follows the buttons while a session runs. A fake location in the background has one already.
            if !BackgroundAudioManager.shared.isRunning {
                try? session.setCategory(.ambient)
                try? session.setActive(true)
            }
            volume = session.outputVolume
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                let now = session.outputVolume
                if now > volume { pressed.insert("up") }
                if now < volume { pressed.insert("down") }
                volume = now
            }
        }
        .onDisappear { BackgroundAudioManager.shared.takeSessionBack() }
        .onChange(of: scenePhase) { if scenePhase == .background { pressed.insert("side") } }
        .onChange(of: pressed) { if pressed.count == all.count { finish(true, nil) } }
    }

    /// At either end of the scale one of the two can't change anything.
    private var text: String {
        if volume >= 1, !pressed.contains("up") { return "Press each of these once. The volume is all the way up, so start with volume down." }
        if volume <= 0, !pressed.contains("down") { return "Press each of these once. The volume is all the way down, so start with volume up." }
        return "Press each of these once."
    }
}
