import SwiftUI

/// The lesson room: tab scrolling past a playhead, live pitch, count-in, then the teacher's verdict.
struct PlayView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    @Environment(\.openURL) private var openURL
    @State private var c: PracticeController
    var jamSong: SongCard?

    init(exercise: Exercise, jamSong: SongCard? = nil) {
        _c = State(initialValue: PracticeController(exercise: exercise))
        self.jamSong = jamSong
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if audio.permissionDenied { permissionCard }
                TimelineView(.animation(paused: !(c.isListening || c.phase == .demo))) { ctx in
                    let host = AudioEngine.now()
                    ZStack {
                        StaffView(exercise: c.exercise, beat: c.phase == .ready || c.phase == .preparing ? -1 : c.beat(at: host),
                                  results: c.liveResults, tuning: model.tuning)
                        if c.phase == .countIn {
                            let b = c.beat(at: host)
                            Text("\(max(1, Int((-b).rounded(.up))))")
                                .font(ESFont.sans(84, .bold)).foregroundStyle(ES.signal)
                                .transition(.opacity)
                        }
                    }
                }
                .frame(height: 230)
                LiveMeter(tuning: model.tuning)
                controls
                if c.phase == .done, let r = c.report, let fb = c.feedback { ResultsCard(report: r, feedback: fb, controller: c) }
                if let jamSong { jamHelp(jamSong) }
                if c.exercise.backing != nil && !audio.headphones && !model.settings.backingOnSpeaker {
                    Text("The backing band plays only with headphones (or an interface), so the mic hears just your guitar. Click only for now.")
                        .font(ESFont.small).foregroundStyle(ES.ink3)
                }
            }
            .padding(.horizontal, ES.gutter)
            .padding(.bottom, 40)
        }
        .background(ES.base.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { audio.acquire() }
        .onDisappear { c.cancel(); audio.release() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel(model.lesson(containing: c.exercise.id)?.title ?? (jamSong != nil ? "Jam" : "Your song"))
            Text(c.exercise.title).font(ESFont.h2).foregroundStyle(ES.ink)
            Text(c.exercise.instruction).font(ESFont.body).foregroundStyle(ES.ink2)
            HStack(spacing: 8) {
                Stars(count: model.progress.stars(c.exercise.id))
                Text("target \(Int(c.exercise.targetBpm)) bpm").font(ESFont.mono(11)).foregroundStyle(ES.ink3)
            }
        }
        .padding(.top, 6)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button { c.bpm = max(30, c.bpm - 5) } label: { Image(systemName: "minus") }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
                VStack(spacing: 0) {
                    Text("\(Int(c.bpm))").font(ESFont.sans(28, .semibold)).foregroundStyle(ES.ink).monospacedDigit()
                    MonoLabel("bpm", color: ES.ink3)
                }
                .frame(minWidth: 70)
                Button { c.bpm = min(220, c.bpm + 5) } label: { Image(systemName: "plus") }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
                Spacer()
                if c.exercise.backing != nil {
                    TagChip(title: "Band", selected: c.useBacking) { c.useBacking.toggle() }
                }
                TagChip(title: "Click", selected: c.useClick) { c.useClick.toggle() }
            }
            .disabled(c.isListening || c.phase == .demo)

            HStack(spacing: 10) {
                if c.isListening || c.phase == .demo {
                    Button { c.cancel() } label: { Label("Stop", systemImage: "stop.fill") }
                        .buttonStyle(PillButtonStyle(kind: .ink, size: .lg, full: true))
                } else {
                    if canDemo {
                        Button { c.demo() } label: { Label("Hear it", systemImage: "ear") }
                            .buttonStyle(PillButtonStyle(kind: .secondary, size: .lg))
                    }
                    Button { c.start() } label: {
                        Label(c.phase == .done ? "Again" : "Play", systemImage: "play.fill")
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary, size: .lg, full: true))
                    .disabled(c.phase == .preparing || !audio.running)
                }
            }
        }
        .panelSurface(padding: 14)
    }

    private var canDemo: Bool {
        switch c.exercise.content { case .notes, .chords: return true; default: return false }
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("solo needs the microphone to hear you play.").font(ESFont.sans(16, .semibold))
            Button("Open Settings") { openURL(URL(string: "app-settings:")!) }
                .buttonStyle(PillButtonStyle(kind: .primary, size: .sm))
        }
        .panelSurface(padding: 14)
    }

    private func jamHelp(_ s: SongCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Jam with the record")
            Text("Headphones on, start the song in Spotify, come back and press Play. Solo in \(s.keyName) using the \(s.jamScale.name) scale. I grade your note choice, phrasing and expression, not exact notes.")
                .font(ESFont.small).foregroundStyle(ES.ink2)
            Button { openURL(s.spotifyURL) } label: { Label("Open in Spotify", systemImage: "arrow.up.right") }
                .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
            DiagramView(diagram: .box(root: s.jamRoot, scale: s.jamScale, fromFret: boxStart(s.jamRoot), toFret: boxStart(s.jamRoot) + 3))
        }
        .panelSurface(padding: 14)
    }

    /// Fret where the minor pentatonic box 1 starts for a root (on the low E), kept between 0 and 12.
    private func boxStart(_ root: PitchClass) -> Int { ((root - 4) % 12 + 12) % 12 }
}

// MARK: - Live meter

struct LiveMeter: View {
    @Environment(AudioEngine.self) private var audio
    let tuning: Tuning

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                MonoLabel("Hearing", color: ES.ink3)
                if let m = audio.live.midi, audio.live.active {
                    let n = Int(m.rounded())
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Music.name(midi: n)).font(ESFont.sans(26, .semibold)).foregroundStyle(ES.ink)
                        Text(String(format: "%+.0f¢", (m - Double(n)) * 100)).font(ESFont.mono(12)).foregroundStyle(ES.ink3)
                    }
                    if let pos = tuning.positions(of: n, maxFret: 15).last {
                        Text("string \(pos.string) · fret \(pos.fret)").font(ESFont.mono(10)).foregroundStyle(ES.ink3)
                    }
                } else {
                    Text("—").font(ESFont.sans(26, .semibold)).foregroundStyle(ES.ink4)
                    Text(audio.running ? "play a note" : "starting mic…").font(ESFont.mono(10)).foregroundStyle(ES.ink3)
                }
            }
            .frame(width: 130, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { g in
                    let v = max(0, min(1, (audio.live.level + 70) / 60))
                    ZStack(alignment: .leading) {
                        Capsule().fill(ES.base)
                        Capsule().fill(audio.live.active ? ES.ok : ES.ink4).frame(width: g.size.width * v)
                    }
                }
                .frame(height: 10)
                Text(audio.routeName).font(ESFont.mono(10)).foregroundStyle(ES.ink3).lineLimit(1)
            }
        }
        .panelSurface(padding: 14)
    }
}

// MARK: - Results

struct ResultsCard: View {
    @Environment(AppModel.self) private var model
    let report: ScoreReport
    let feedback: Feedback
    let controller: PracticeController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(report.score.rounded()))").font(ESFont.display).foregroundStyle(ES.ink)
                Text("/ 100").font(ESFont.mono(13)).foregroundStyle(ES.ink3)
                Spacer()
                Stars(count: report.stars, size: 20)
            }
            Text(feedback.headline).font(ESFont.h3).foregroundStyle(ES.ink)
            ForEach(Array(feedback.tips.enumerated()), id: \.offset) { i, tip in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)").font(ESFont.mono(12, .bold)).foregroundStyle(ES.onSignal)
                        .frame(width: 22, height: 22).background(Circle().fill(i == 0 ? ES.signal : ES.signalSoft))
                    Text(tip).font(ESFont.body).foregroundStyle(ES.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            metrics
            HStack(spacing: 10) {
                if case .moveOn = feedback.next, let pair = model.nextExercise(after: controller.exercise) {
                    NavigationLink(value: Route.exercise(pair.1.id)) { Label("Next: \(pair.1.title)", systemImage: "arrow.right") }
                        .buttonStyle(PillButtonStyle(kind: .primary, size: .md, full: true))
                } else {
                    Text(nextText).font(ESFont.small).foregroundStyle(ES.ink2)
                }
            }
        }
        .panelSurface()
    }

    private var nextText: String {
        switch feedback.next {
        case .faster(let b): return "Next try at \(Int(b)) bpm."
        case .slower(let b): return "Next try at \(Int(b)) bpm."
        default: return "Same tempo, one more time."
        }
    }

    private var metrics: some View {
        HStack(spacing: 8) {
            if !report.notes.isEmpty {
                metric("\(report.notes.filter(\.hit).count)/\(report.notes.count)", "notes")
            }
            if !report.chords.isEmpty {
                metric("\(report.chords.filter(\.recognized).count)/\(report.chords.count)", "chords")
            }
            if let m = report.meanOffsetMs {
                metric(String(format: "%+.0f ms", m), m < 0 ? "early" : "late")
            }
            if let sd = report.sdOffsetMs { metric(String(format: "±%.0f", sd), "spread ms") }
            if let im = report.improv {
                metric("\(Int((im.inScale * 100).rounded()))%", "in key")
                metric("\(im.bends + im.vibratos)", "bends+vib")
                metric("\(im.phrases)", "phrases")
            }
        }
    }

    private func metric(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(ESFont.model).foregroundStyle(ES.ink)
            MonoLabel(l, color: ES.ink3)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: ES.radiusMd).fill(ES.paper))
    }
}
