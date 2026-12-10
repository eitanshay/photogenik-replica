import SwiftUI

/// Chromatic tuner with a string guide. In lesson mode it waits until all six strings have been in tune.
struct TunerView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    let lessonExercise: Exercise?

    @State private var tuned: Set<Int> = []
    @State private var inTuneSince: (string: Int, t: Date)?
    @State private var smoothedCents: Double = 0
    @State private var startedAt = Date()
    @State private var recorded = false

    var body: some View {
        let tuning = model.tuning
        Screen(title: "Tuner", subtitle: tuning.name) {
            reading(tuning).panelSurface()
            strings(tuning)
            if lessonExercise != nil {
                Text(recorded ? "All six in tune. You're ready." : "Tune each string until its box turns green. \(tuned.count) of 6 done.")
                    .font(ESFont.body).foregroundStyle(recorded ? ES.ok : ES.ink2)
                    .panelSurface(padding: 14)
            }
            tuningPicker
            Text("Pluck one string at a time and let it ring. Mute the others with your fretting hand.")
                .font(ESFont.small).foregroundStyle(ES.ink3)
        }
        .onAppear { audio.acquire(); startedAt = Date() }
        .onDisappear { audio.release() }
        .onChange(of: audio.live) { _, live in update(live, tuning: tuning) }
    }

    private func reading(_ tuning: Tuning) -> some View {
        let live = audio.live
        let target = live.midi.map { tuning.nearestString(to: Music.frequency(midi: $0)) }
        return VStack(spacing: 12) {
            if let m = live.midi, live.active {
                Text(Music.name(pitchClass: Music.pitchClass(Int(m.rounded()))))
                    .font(ESFont.sans(84, .bold)).foregroundStyle(abs(smoothedCents) < 5 ? ES.ok : ES.ink)
                Text(target.map { "string \($0.string) (\(tuning.stringName($0.string)))" } ?? "")
                    .font(ESFont.mono(12)).foregroundStyle(ES.ink3)
            } else {
                Text("—").font(ESFont.sans(84, .bold)).foregroundStyle(ES.ink4)
                Text(audio.permissionDenied ? "microphone access is off" : "pluck a string").font(ESFont.mono(12)).foregroundStyle(ES.ink3)
            }
            Needle(cents: live.active && live.midi != nil ? smoothedCents : 0, active: live.active && live.midi != nil)
                .frame(height: 70)
            HStack {
                Text("flat · tighten").font(ESFont.mono(10)).foregroundStyle(ES.ink3)
                Spacer()
                Text(String(format: "%+.0f cents", smoothedCents)).font(ESFont.model).foregroundStyle(ES.ink)
                Spacer()
                Text("sharp · loosen").font(ESFont.mono(10)).foregroundStyle(ES.ink3)
            }
        }
    }

    private func strings(_ tuning: Tuning) -> some View {
        HStack(spacing: 8) {
            ForEach([6, 5, 4, 3, 2, 1], id: \.self) { s in
                VStack(spacing: 2) {
                    Text(tuning.stringName(s)).font(ESFont.sans(20, .semibold))
                    Text(Music.name(midi: tuning.openMidi[s - 1], flats: true)).font(ESFont.mono(9))
                }
                .foregroundStyle(tuned.contains(s) ? Color.white : ES.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: ES.radiusMd).fill(tuned.contains(s) ? ES.ok : ES.paper))
            }
        }
    }

    private var tuningPicker: some View {
        @Bindable var m = model
        return HStack {
            MonoLabel("Tuning")
            Spacer()
            Picker("Tuning", selection: $m.settings.tuningName) {
                ForEach(Tuning.all, id: \.name) { Text($0.name).tag($0.name) }
            }
            .tint(ES.ink)
        }
        .panelSurface(padding: 12)
    }

    private func update(_ live: LiveState, tuning: Tuning) {
        guard live.active, let m = live.midi, live.clarity > 0.8 else { inTuneSince = nil; return }
        let near = tuning.nearestString(to: Music.frequency(midi: m))
        guard abs(near.cents) < 150 else { return }
        smoothedCents += 0.35 * (near.cents - smoothedCents)
        if abs(smoothedCents) < 5 {
            if let since = inTuneSince, since.string == near.string {
                if Date().timeIntervalSince(since.t) > 0.5 { tuned.insert(near.string) }
            } else {
                inTuneSince = (near.string, Date())
            }
        } else {
            inTuneSince = nil
        }
        if let e = lessonExercise, tuned.count == 6, !recorded {
            recorded = true
            model.recordUntimed(e, score: 100, minutes: Date().timeIntervalSince(startedAt) / 60)
            Teacher.shared.say("All six strings are in tune. Let's play.")
        }
    }
}

struct Needle: View {
    let cents: Double
    let active: Bool

    var body: some View {
        Canvas { ctx, size in
            let mid = size.width / 2
            for c in stride(from: -50, through: 50, by: 10) {
                let x = mid + CGFloat(c) / 50 * (size.width / 2 - 10)
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height - (c == 0 ? 34 : 18)))
                p.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(p, with: .color(c == 0 ? ES.ok : ES.ink4), lineWidth: c == 0 ? 3 : 1)
            }
            let clamped = max(-50, min(50, cents))
            let x = mid + CGFloat(clamped) / 50 * (size.width / 2 - 10)
            var n = Path()
            n.move(to: CGPoint(x: x, y: 0))
            n.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(n, with: .color(active ? (abs(cents) < 5 ? ES.ok : ES.signal) : ES.ink4), lineWidth: 4)
        }
        .animation(ES.ease, value: cents)
    }
}

/// "Find the note" game: the teacher names a note, you play it on the given string.
struct NoteFinderView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    let exercise: Exercise

    @State private var order: [PitchClass] = []
    @State private var index = 0
    @State private var round = 1
    @State private var attempts = 0
    @State private var correct = 0
    @State private var flash: (ok: Bool, text: String)?
    @State private var startedAt = Date()
    @State private var finished = false

    private var targets: [PitchClass] {
        if case .findNotes(let t, _) = exercise.content { return t }
        return []
    }
    private var string: Int? {
        if case .findNotes(_, let s) = exercise.content { return s }
        return nil
    }

    var body: some View {
        Screen(title: exercise.title, subtitle: "Round \(round) of 2") {
            VStack(spacing: 10) {
                if finished {
                    Text("\(Int(score.rounded()))").font(ESFont.display).foregroundStyle(ES.ink)
                    Text("\(correct) right out of \(attempts) tries").font(ESFont.body).foregroundStyle(ES.ink2)
                    Button("Again") { reset() }.buttonStyle(PillButtonStyle(kind: .primary, size: .lg, full: true))
                } else if index < order.count {
                    MonoLabel("Play")
                    Text(Music.name(pitchClass: order[index])).font(ESFont.sans(96, .bold)).foregroundStyle(ES.ink)
                    if let s = string {
                        Text("on the \(model.tuning.stringName(s)) string (string \(s))").font(ESFont.mono(12)).foregroundStyle(ES.ink3)
                    }
                    if let f = flash {
                        Text(f.text).font(ESFont.sans(16, .semibold)).foregroundStyle(f.ok ? ES.ok : ES.error)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .panelSurface()
            if let s = string, round == 1 {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Hint: notes on this string")
                    Text(hint(for: s)).font(ESFont.mono(12)).foregroundStyle(ES.ink2)
                }
                .panelSurface(padding: 14)
            }
            LiveMeter(tuning: model.tuning)
        }
        .onAppear {
            audio.acquire()
            reset()
            audio.onNote = { n in handle(n) }
        }
        .onDisappear { audio.onNote = nil; audio.release() }
    }

    private var score: Double { attempts == 0 ? 0 : 100 * Double(correct) / Double(attempts) }

    private func hint(for s: Int) -> String {
        let open = model.tuning.openMidi[s - 1]
        let naturals: Set<PitchClass> = [0, 2, 4, 5, 7, 9, 11]
        return (0...12).filter { naturals.contains(Music.pitchClass(open + $0)) }
            .map { "\($0):\(Music.name(pitchClass: Music.pitchClass(open + $0)))" }.joined(separator: "  ")
    }

    private func reset() {
        order = targets.shuffled()
        index = 0; round = 1; attempts = 0; correct = 0; finished = false; flash = nil
        startedAt = Date()
        Teacher.shared.say("Play \(spoken(order.first ?? 0)).")
    }

    private func spoken(_ pc: PitchClass) -> String {
        Music.name(pitchClass: pc).replacingOccurrences(of: "#", with: " sharp")
    }

    private func handle(_ n: NoteEvent) {
        guard !finished, index < order.count, n.duration > 0.12, n.clarity > 0.8 else { return }
        attempts += 1
        var ok = Music.pitchClass(n.midi) == order[index]
        if ok, let s = string {
            let open = model.tuning.openMidi[s - 1]
            ok = (open...(open + 12)).contains(n.midi)
        }
        if ok {
            correct += 1
            flash = (true, "Yes, \(Music.name(midi: n.midi))")
            index += 1
            if index == order.count {
                if round == 1 { round = 2; order = targets.shuffled(); index = 0 } else {
                    finished = true
                    model.recordUntimed(exercise, score: score, minutes: Date().timeIntervalSince(startedAt) / 60)
                    Teacher.shared.say(score >= 80 ? "Nice. You know this string." : "Good work. Run it again to lock it in.")
                    return
                }
            }
            Teacher.shared.say(spoken(order[index]))
        } else {
            flash = (false, "That's \(Music.name(pitchClass: Music.pitchClass(n.midi)))")
        }
    }
}
