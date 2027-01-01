import AudioToolbox
import AVFoundation
import SwiftUI

/// Plays a tone through one speaker, or listens through one microphone.
@MainActor
final class SoundBench: ObservableObject {
    enum Speaker { case ear, bottom }

    @Published private(set) var level: Double = 0
    @Published private(set) var problem: String?
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private var recorder: AVAudioRecorder?
    private var meter: Task<Void, Never>?

    func play(_ speaker: Speaker) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [])
            try session.setActive(true)
            try session.overrideOutputAudioPort(speaker == .bottom ? .speaker : .none)
            let format = engine.outputNode.outputFormat(forBus: 0)
            let source = Self.chime(rate: format.sampleRate)
            engine.attach(source)
            engine.connect(source, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1))
            self.source = source
            try engine.start()
        } catch { problem = "The sound couldn’t be played. \(error.localizedDescription)" }
    }

    /// Two notes, over and over. Only the audio thread runs this, so it must not belong to the main one.
    nonisolated private static func chime(rate: Double) -> AVAudioSourceNode {
        var time = 0.0
        return AVAudioSourceNode { _, _, count, buffers in
            for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for frame in 0..<Int(count) {
                    let now = time + Double(frame) / rate, beat = now.truncatingRemainder(dividingBy: 1)
                    let note = beat < 0.5 ? 523.25 : 783.99, fade = 1 - beat.truncatingRemainder(dividingBy: 0.5) * 2
                    samples[frame] = Float(sin(now * note * 2 * .pi) * fade * 0.6)
                }
            }
            time += Double(count) / rate
            return noErr
        }
    }

    struct Microphone: Identifiable, Equatable {
        let id: NSNumber
        let name: String
    }

    func microphones() async -> [Microphone] {
        guard await AVAudioApplication.requestRecordPermission() else {
            problem = "Allow the microphone in Settings first."
            return []
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: .defaultToSpeaker)
        try? session.setActive(true)
        let builtIn = session.availableInputs?.first { $0.portType == .builtInMic }
        return builtIn?.dataSources?.map { Microphone(id: $0.dataSourceID, name: $0.dataSourceName) } ?? [Microphone(id: 0, name: "Microphone")]
    }

    func listen(to microphone: Microphone) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: .defaultToSpeaker)
            try session.setActive(true)
            if let port = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try session.setPreferredInput(port)
                if let choice = port.dataSources?.first(where: { $0.dataSourceID == microphone.id }) { try port.setPreferredDataSource(choice) }
            }
            let recorder = try AVAudioRecorder(url: URL.temporaryDirectory.appending(path: "checkup.caf"), settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
            ])
            recorder.isMeteringEnabled = true
            recorder.record()
            self.recorder = recorder
            meter = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard let self, let recorder = self.recorder else { return }
                    recorder.updateMeters()
                    // Silence is around -60 and a voice up close around -15.
                    self.level = max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 55) / 45))
                }
            }
        } catch { problem = "The microphone didn’t start. \(error.localizedDescription)" }
    }

    func stop() {
        meter?.cancel()
        meter = nil
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        level = 0
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
    }

    func close() {
        stop()
        BackgroundAudioManager.shared.takeSessionBack()
    }
}

struct SpeakerTest: View {
    let finish: (Bool?, String?) -> Void
    @StateObject private var bench = SoundBench()
    @State private var speaker = SoundBench.Speaker.bottom

    var body: some View {
        TestPage(
            test: .speakers,
            text: bench.problem ?? (speaker == .bottom ? "Turn the volume up. Do you hear the notes loud and clear?" : "Hold the top to your ear, like on a call. Do you hear the notes?"),
            stop: { finish(nil, nil) }
        ) {
            BigSymbol(name: speaker == .bottom ? "speaker.wave.3.fill" : "ear")
        } answers: {
            YesNo(yes: "Yes, clearly", no: "No, or only faintly") { isGood in
                if !isGood { return finish(false, speaker == .bottom ? "The main speaker is quiet or silent" : "The ear speaker is quiet or silent") }
                if speaker == .ear { return finish(true, nil) }
                speaker = .ear
                bench.play(.ear)
            }
        }
        .onAppear { bench.play(.bottom) }
        .onDisappear { bench.close() }
    }
}

struct MicrophoneTest: View {
    let finish: (Bool?, String?) -> Void
    @StateObject private var bench = SoundBench()
    @State private var microphones: [SoundBench.Microphone] = []
    @State private var index = 0
    /// How long it has heard something by now, in steps of the meter.
    @State private var heard = 0

    var body: some View {
        TestPage(test: .mics, text: bench.problem ?? text, stop: { finish(nil, nil) }) {
            ZStack {
                Circle().fill(Theme.fill.opacity(0.18)).frame(width: 176 + bench.level * 120, height: 176 + bench.level * 120)
                BigSymbol(name: "mic.fill")
            }
            .frame(height: 300)
            .animation(.linear(duration: 0.08), value: bench.level)
        } answers: {
            Button("It doesn’t hear me") { finish(false, microphones.count > 1 ? "The \(name.lowercased()) microphone hears nothing" : "The microphone hears nothing") }
                .buttonStyle(MainButtonStyle(tint: Theme.chip, label: Theme.text))
                .disabled(microphones.isEmpty)
        }
        .task {
            microphones = await bench.microphones()
            if let first = microphones.first { bench.listen(to: first) }
        }
        .onChange(of: bench.level) {
            guard bench.level > 0.45, !microphones.isEmpty else { return }
            heard += 1
            if heard >= 8 { next() }
        }
        .onDisappear { bench.close() }
    }

    private var name: String { microphones.indices.contains(index) ? microphones[index].name : "First" }

    private var text: String {
        guard microphones.count > 1 else { return "Say something. It goes on by itself once it hears you." }
        return "Microphone \(index + 1) of \(microphones.count), \(name.lowercased()). Talk to your iPhone until it goes on."
    }

    private func next() {
        heard = 0
        guard index + 1 < microphones.count else { return finish(true, nil) }
        index += 1
        bench.listen(to: microphones[index])
    }
}

struct VibrationTest: View {
    let finish: (Bool?, String?) -> Void
    @State private var beat = 0

    var body: some View {
        TestPage(test: .vibration, text: "Hold your iPhone. Does it buzz?", stop: { finish(nil, nil) }) {
            BigSymbol(name: CheckupTest.vibration.symbol)
        } answers: {
            YesNo(yes: "Yes", no: "No") { finish($0, "It doesn’t vibrate") }
        }
        .task {
            while !Task.isCancelled {
                // The plain buzz works on every iPhone, unless it is turned off in Accessibility.
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                try? await Task.sleep(for: .seconds(1.4))
            }
        }
    }
}
