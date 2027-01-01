import AVFoundation
import SwiftUI

/// Runs one camera after another and shows what it sees.
final class CameraBench: ObservableObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "pocketknife.camera-test")

    static let cameras: [(device: AVCaptureDevice, name: String)] = {
        let kinds: [(AVCaptureDevice.DeviceType, AVCaptureDevice.Position, String)] = [
            (.builtInWideAngleCamera, .back, "Main camera"), (.builtInUltraWideCamera, .back, "Ultra wide camera"),
            (.builtInTelephotoCamera, .back, "Zoom camera"), (.builtInWideAngleCamera, .front, "Front camera")
        ]
        return kinds.compactMap { kind, side, name in AVCaptureDevice.default(kind, for: .video, position: side).map { ($0, name) } }
    }()

    func show(_ camera: AVCaptureDevice) {
        queue.async { [session] in
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            if let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() { queue.async { [session] in session.stopRunning() } }
}

struct CameraTest: View {
    let finish: (Bool?, String?) -> Void
    @StateObject private var bench = CameraBench()
    @State private var index = 0
    @State private var isAllowed: Bool?

    var body: some View {
        TestPage(test: .cameras, text: text, stop: { finish(nil, nil) }) {
            if isAllowed == true, !CameraBench.cameras.isEmpty {
                CameraPreview(session: bench.session)
                    .frame(maxWidth: 300, maxHeight: 400)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .accessibilityLabel(CameraBench.cameras[index].name)
            } else {
                BigSymbol(name: "camera")
            }
        } answers: {
            if isAllowed == true, !CameraBench.cameras.isEmpty {
                YesNo(yes: "Yes, sharp and clean", no: "No") { isGood in
                    if !isGood { return finish(false, "The \(CameraBench.cameras[index].name.lowercased()) has a problem") }
                    guard index + 1 < CameraBench.cameras.count else { return finish(true, nil) }
                    index += 1
                    bench.show(CameraBench.cameras[index].device)
                }
            }
        }
        .task {
            let answer = await AVCaptureDevice.requestAccess(for: .video)
            isAllowed = answer
            if answer, let first = CameraBench.cameras.first { bench.show(first.device) }
        }
        .onDisappear { bench.stop() }
    }

    private var text: String {
        if isAllowed == false { return "Allow the camera in Settings first." }
        guard !CameraBench.cameras.isEmpty else { return "No camera answers." }
        return "\(CameraBench.cameras[index].name), \(index + 1) of \(CameraBench.cameras.count). Is the picture sharp and free of spots?"
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let layer = view.layer as? AVCaptureVideoPreviewLayer
        layer?.session = session
        layer?.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}
}
