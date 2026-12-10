import AVFoundation
import Observation
import QuartzCore

/// What the mic hears right now, published to the UI ~45 times a second.
struct LiveState: Equatable {
    var level: Double = -120
    var midi: Double?
    var clarity: Double = 0
    var active = false
}

/// Everything detected during one practice attempt, on the host clock.
struct Capture {
    var notes: [NoteEvent] = []
    var onsets: [Double] = []
    var chroma: [(Double, [Double])] = []
}

/// One AVAudioEngine for the whole app: mic in (analysis only, never monitored to the speaker),
/// practice tracks out. All timestamps are host-clock seconds (CACurrentMediaTime).
@Observable
final class AudioEngine {
    static let shared = AudioEngine()

    var live = LiveState()
    private(set) var running = false
    var permissionDenied = false
    private(set) var headphones = false
    private(set) var routeName = ""
    /// Extra latency found by calibration, seconds (added to the system's reported latencies).
    var latencyAdjust: Double = 0
    /// Called on the main queue for every finished note (note-finder, tuner lessons).
    @ObservationIgnored var onNote: ((NoteEvent) -> Void)?

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let queue = DispatchQueue(label: "solo.analysis", qos: .userInteractive)
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var graphReady = false
    @ObservationIgnored private var observingRoute = false
    @ObservationIgnored private var outputFormat: AVAudioFormat?

    // Analysis state: touched only on `queue`.
    @ObservationIgnored private var analyzer: FrameAnalyzer?
    @ObservationIgnored private let tracker = NoteTracker()
    @ObservationIgnored private var capture: Capture?
    @ObservationIgnored private var captureChroma = false
    @ObservationIgnored private var rawRecording: (samples: [Float], start: Double)?
    @ObservationIgnored private var lastLivePush = 0.0

    var outputSampleRate: Double { outputFormat?.sampleRate ?? 48000 }

    /// Time from scheduling a sound to hearing it.
    var outputLatency: Double {
        let s = AVAudioSession.sharedInstance()
        return s.outputLatency + s.ioBufferDuration
    }

    /// Time from a sound being scheduled to the mic's report of you playing along to it.
    var roundTrip: Double {
        let s = AVAudioSession.sharedInstance()
        return s.outputLatency + s.inputLatency + 2 * s.ioBufferDuration + latencyAdjust
    }

    static func now() -> Double { CACurrentMediaTime() }

    // MARK: Lifecycle

    /// Screens that listen call acquire() on appear and release() on disappear; the mic runs only while needed.
    func acquire() {
        users += 1
        if users == 1 { Task { await start() } }
    }

    func release() {
        users = max(0, users - 1)
        if users == 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.users == 0 else { return }
                self.stop()
            }
        }
    }

    @MainActor
    private func start() async {
        guard !running else { return }
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { permissionDenied = true; return }
        permissionDenied = false
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
        } catch {
            print("audio session: \(error)")
        }
        updateRoute()
        if !observingRoute {
            observingRoute = true
            NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.updateRoute()
            }
        }

        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { print("no input"); return }
        if !graphReady {
            engine.attach(player)
            let outRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            let fmt = AVAudioFormat(standardFormatWithSampleRate: outRate > 0 ? outRate : 48000, channels: 1)!
            engine.connect(player, to: engine.mainMixerNode, format: fmt)
            outputFormat = fmt
            graphReady = true
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { [weak self] buffer, when in
            guard let self, let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            let samples = Array(UnsafeBufferPointer(start: ch, count: n))
            let host = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : AudioEngine.now()
            let rate = buffer.format.sampleRate
            self.queue.async { self.analyze(samples, host: host, rate: rate) }
        }
        do {
            engine.prepare()
            try engine.start()
            running = true
        } catch {
            print("engine start: \(error)")
        }
    }

    private func stop() {
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        running = false
        live = LiveState()
    }

    private func updateRoute() {
        let outs = AVAudioSession.sharedInstance().currentRoute.outputs
        let headphonePorts: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio, .lineOut]
        headphones = outs.contains { headphonePorts.contains($0.portType) }
        let ins = AVAudioSession.sharedInstance().currentRoute.inputs.map(\.portName)
        routeName = (ins.first ?? "Mic") + " → " + (outs.first?.portName ?? "Speaker")
    }

    // MARK: Analysis (queue)

    private func analyze(_ samples: [Float], host: Double, rate: Double) {
        if analyzer == nil || analyzer!.sampleRate != rate {
            analyzer = FrameAnalyzer(sampleRate: rate)
            tracker.reset()
        }
        guard let a = analyzer else { return }
        if var raw = rawRecording {
            if raw.samples.isEmpty { raw.start = host }
            raw.samples.append(contentsOf: samples)
            rawRecording = raw
        }
        // Align frame times to the host clock at this buffer's first sample.
        a.timeOffset = host - Double(a.sampleCount) / rate
        let frames = a.process(samples)
        let finished = tracker.feed(frames)
        if capture != nil {
            capture!.notes.append(contentsOf: finished)
            capture!.onsets.append(contentsOf: frames.filter(\.onset).map(\.time))
            if captureChroma, let t = frames.last?.time, frames.last?.active == true {
                capture!.chroma.append((t, a.chromaNow()))
            }
        }
        guard let last = frames.last else { return }
        let pitched = frames.last(where: { $0.pitch != nil })
        let state = LiveState(level: last.level, midi: tracker.currentPitch ?? pitched?.pitch?.midi,
                              clarity: pitched?.pitch?.clarity ?? 0, active: last.active)
        let notes = finished
        let t = last.time
        if t - lastLivePush > 0.022 || !notes.isEmpty {
            lastLivePush = t
            DispatchQueue.main.async {
                if self.live != state { self.live = state }
                for n in notes { self.onNote?(n) }
            }
        }
    }

    // MARK: Practice capture

    func beginCapture(chroma: Bool) {
        queue.sync {
            tracker.reset()
            capture = Capture()
            captureChroma = chroma
        }
    }

    /// Notes so far (for live colouring), without ending the capture.
    func peekNotes() -> [NoteEvent] {
        queue.sync { capture?.notes ?? [] }
    }

    func endCapture() -> Capture {
        queue.sync {
            let flushed = tracker.flush(at: AudioEngine.now())
            capture?.notes.append(contentsOf: flushed)
            let c = capture ?? Capture()
            capture = nil
            return c
        }
    }

    // MARK: Playback

    /// Schedule mono samples (at `outputSampleRate`) to start at a host time.
    func play(_ samples: [Float], at hostSeconds: Double) {
        guard running, let fmt = outputFormat,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(1, samples.count))) else { return }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        player.stop()
        player.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: hostSeconds)))
    }

    func stopPlayback() { player.stop() }

    // MARK: Latency calibration (speaker to mic loopback)

    /// Plays eight low pulses through the speaker and times when the mic hears them.
    /// Returns the measured round trip in ms, or nil if the pulses weren't heard (headphones, too quiet).
    @MainActor
    func calibrate() async -> Double? {
        guard running else { return nil }
        let rate = outputSampleRate
        var track = [Float](repeating: 0, count: Int(rate * 4.6))
        let pulses = (0..<8).map { 0.4 + Double($0) * 0.5 }
        for p in pulses {
            let at = Int(p * rate)
            for i in 0..<Int(0.03 * rate) where at + i < track.count {
                let t = Double(i) / rate
                track[at + i] = Float(0.9 * sin(2 * .pi * 330 * t) * exp(-t * 40))
            }
        }
        let start = AudioEngine.now() + 0.3
        queue.sync { rawRecording = ([], 0) }
        play(track, at: start)
        try? await Task.sleep(nanoseconds: 5_200_000_000)
        let (rec, recStart) = queue.sync { () -> ([Float], Double) in
            let r = rawRecording ?? ([], 0)
            rawRecording = nil
            return (r.samples, r.start)
        }
        guard let rate2 = analyzer?.sampleRate, !rec.isEmpty else { return nil }
        // recStart is the host time of the first recorded sample, on the same clock notes are timed with.
        let noise = rec.prefix(Int(0.25 * rate2)).map { abs($0) }.max() ?? 0.001
        var delays: [Double] = []
        for p in pulses {
            let from = Int((start - recStart + p - 0.02) * rate2)
            let to = min(rec.count, from + Int(0.4 * rate2))
            guard from > 0, from < to else { continue }
            if let hit = (from..<to).first(where: { abs(rec[$0]) > max(0.02, noise * 6) }) {
                delays.append(Double(hit - from) / rate2 - 0.02)
            }
        }
        guard delays.count >= 5 else { return nil }
        let sorted = delays.sorted()
        let measured = sorted[sorted.count / 2]
        let s = AVAudioSession.sharedInstance()
        latencyAdjust = max(-0.05, min(0.25, measured - (s.outputLatency + s.inputLatency + 2 * s.ioBufferDuration)))
        return measured * 1000
    }
}
