import Foundation
import Observation

/// Runs one attempt at an exercise: renders the track, plays it, listens, grades, and asks the coach.
@Observable
final class PracticeController {
    enum Phase: Equatable {
        case ready
        case preparing
        case demo
        case countIn
        case playing
        case done
    }

    let exercise: Exercise
    var bpm: Double
    var useBacking: Bool
    var useClick = true
    private(set) var phase: Phase = .ready
    private(set) var report: ScoreReport?
    private(set) var feedback: Feedback?
    /// Notes graded so far, for colouring the tab while you play.
    private(set) var liveResults: [NoteResult] = []
    private(set) var liveChord: (name: String, ok: Bool)?

    /// Host time of beat 0 as you hear it (drives the cursor).
    private(set) var beatZeroHeard: Double = 0
    @ObservationIgnored private var beatZeroDetected: Double = 0
    @ObservationIgnored private var endTime: Double = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private let countInBeats = 4

    private var engine: AudioEngine { .shared }
    private var model: AppModel { .shared }

    init(exercise: Exercise) {
        self.exercise = exercise
        bpm = AppModel.shared.progress.bpm(for: exercise)
        useBacking = exercise.backing != nil
    }

    var beatSec: Double { 60 / bpm }
    var totalBeats: Double { Double(exercise.loops) * exercise.beatsPerLoop }
    var isListening: Bool { phase == .countIn || phase == .playing }

    /// Current position in beats from beat 0 (negative during the count-in).
    func beat(at host: Double) -> Double { (host - beatZeroHeard) / beatSec }

    // MARK: Actions

    /// Hear it first: the synth plays the part at the current tempo.
    func demo() {
        guard phase == .ready || phase == .done else { return }
        render(guitar: true) { [weak self] track in
            guard let self else { return }
            let t0 = AudioEngine.now() + 0.15
            self.engine.play(track, at: t0)
            self.beatZeroHeard = t0 + Double(self.countInBeats) * self.beatSec + self.engine.outputLatency
            self.endTime = t0 + Double(track.count) / self.engine.outputSampleRate
            self.phase = .demo
            self.startTimer()
        }
    }

    func start() {
        guard phase == .ready || phase == .done else { return }
        Teacher.shared.stop()
        report = nil
        feedback = nil
        liveResults = []
        liveChord = nil
        render(guitar: false) { [weak self] track in
            guard let self else { return }
            var isChords = false
            if case .chords = self.exercise.content { isChords = true }
            self.engine.beginCapture(chroma: isChords)
            let t0 = AudioEngine.now() + 0.25
            self.engine.play(track, at: t0)
            let lead = Double(self.countInBeats) * self.beatSec
            self.beatZeroHeard = t0 + lead + self.engine.outputLatency
            self.beatZeroDetected = t0 + lead + self.engine.roundTrip
            self.endTime = self.beatZeroHeard + self.totalBeats * self.beatSec + 0.6
            self.startedAt = Date()
            self.phase = .countIn
            self.startTimer()
        }
    }

    func cancel() {
        timer?.invalidate()
        engine.stopPlayback()
        if isListening { _ = engine.endCapture() }
        phase = report == nil ? .ready : .done
    }

    // MARK: Internals

    private func render(guitar: Bool, then: @escaping ([Float]) -> Void) {
        phase = .preparing
        let e = exercise, bpm = bpm, rate = engine.outputSampleRate
        // The backing band and the mic don't mix on a speaker: bass and drums would be graded as your notes.
        let backing = useBacking && (engine.headphones || model.settings.backingOnSpeaker)
        let click = useClick
        let tuning = model.tuning
        DispatchQueue.global(qos: .userInitiated).async {
            var ex = e
            if !backing { ex.backing = nil }
            var synth = Synth(sampleRate: rate)
            var opts = Synth.TrackOptions(countInBeats: 4, click: click || !backing, shuffle: false, guitar: guitar)
            opts.guitarGain = 0.5
            let track = synth.practiceTrack(ex, bpm: bpm, options: opts, tuning: tuning)
            DispatchQueue.main.async { then(track) }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        let now = AudioEngine.now()
        if phase == .countIn && now >= beatZeroHeard - 0.05 { phase = .playing }
        if phase == .playing { updateLive(now: now) }
        if now >= endTime {
            timer?.invalidate()
            if phase == .demo { phase = report == nil ? .ready : .done } else if isListening { finish() }
        }
    }

    private func updateLive(now: Double) {
        switch exercise.content {
        case .notes:
            let notes = engine.peekNotes()
            let partial = Scorer.scoreNotes(exercise, bpm: bpm, startTime: beatZeroDetected, played: notes, tuning: model.tuning)
            // Only judge notes whose window has closed.
            liveResults = partial.notes.filter { $0.expectedTime < now - 0.35 }
        case .chords:
            let b = beat(at: now)
            if let hit = exercise.expandedChords().last(where: { $0.beat <= b }) {
                liveChord = (hit.chord, engine.live.active)
            }
        default:
            break
        }
    }

    private func finish() {
        let cap = engine.endCapture()
        let tuning = model.tuning
        let r: ScoreReport
        switch exercise.content {
        case .chords:
            r = Scorer.scoreChords(exercise, bpm: bpm, startTime: beatZeroDetected, chroma: cap.chroma, onsets: cap.onsets)
        case .improvise:
            r = Scorer.scoreImprov(exercise, bpm: bpm, startTime: beatZeroDetected, played: cap.notes)
        default:
            r = Scorer.scoreNotes(exercise, bpm: bpm, startTime: beatZeroDetected, played: cap.notes, tuning: tuning)
        }
        let fb = Coach.feedback(for: r, exercise: exercise, tuning: tuning)
        report = r
        feedback = fb
        liveResults = r.notes
        model.record(r, exercise: exercise, minutes: Date().timeIntervalSince(startedAt) / 60)
        bpm = fb.nextBpm
        phase = .done
        if model.settings.speakFeedback {
            Teacher.shared.say([fb.headline] + fb.tips.prefix(1))
        }
    }
}
