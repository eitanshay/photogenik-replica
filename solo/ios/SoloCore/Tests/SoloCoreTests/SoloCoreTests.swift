import XCTest
@testable import SoloCore

final class MusicTests: XCTestCase {
    func testStandardTuning() {
        let t = Tuning.standard
        XCTAssertEqual(Music.name(midi: t.midi(string: 6, fret: 0)), "E2")
        XCTAssertEqual(Music.name(midi: t.midi(string: 5, fret: 0)), "A2")
        XCTAssertEqual(Music.name(midi: t.midi(string: 1, fret: 0)), "E4")
        XCTAssertEqual(Music.name(midi: t.midi(string: 6, fret: 5)), "A2")
        XCTAssertEqual(Music.name(midi: t.midi(string: 1, fret: 5)), "A4")
        XCTAssertEqual(Music.frequency(midi: 69), 440, accuracy: 1e-9)
        XCTAssertEqual(Music.frequency(midi: 40), 82.4069, accuracy: 0.001)
        XCTAssertEqual(t.stringName(1), "e")
        XCTAssertEqual(t.stringName(6), "E")
        XCTAssertEqual(t.positions(of: 64).count, 5) // E4: open e, B5, G9, D14, A19
    }

    func testNearestString() {
        let r = Tuning.standard.nearestString(to: 112)
        XCTAssertEqual(r.string, 5) // A2 = 110 Hz
        XCTAssertEqual(r.cents, 31.2, accuracy: 0.5)
    }

    func testChordShapesSoundTheirChord() {
        for (name, shape) in Chords.library {
            let pcs = Set(shape.midiNotes().map(Music.pitchClass))
            XCTAssertEqual(pcs, shape.pitchClasses, "\(name) \(shape.chart) sounds \(pcs)")
            XCTAssertEqual(Music.pitchClass(shape.midiNotes().first!), shape.root, "\(name) lowest note should be the root")
        }
        XCTAssertEqual(ChordShape.named("Am")?.chart, "x02210")
        XCTAssertEqual(ChordShape.named("G")?.chart, "320003")
    }

    func testScales() {
        XCTAssertEqual(Scale.minorPentatonic.pitchClasses(root: 9), [9, 0, 2, 4, 7]) // A C D E G
        XCTAssertTrue(Scale.blues.contains(midi: 63, root: 9)) // Eb in A blues
        XCTAssertFalse(Scale.minorPentatonic.contains(midi: 63, root: 9))
    }
}

final class TabTests: XCTestCase {
    func testParse() throws {
        let n = try Tab.parse("3.7 3.5h7 - 2.8b10:2 1.5~ 3.7b9r7 2.10/8 | 4.7p5", step: 0.5)
        XCTAssertEqual(n.count, 10)
        XCTAssertEqual(n[0], TabNote(string: 3, fret: 7, beat: 0, length: 0.5))
        XCTAssertEqual(n[1].fret, 5); XCTAssertEqual(n[2].technique, .hammerOn); XCTAssertEqual(n[2].beat, 0.75)
        XCTAssertEqual(n[3].beat, 1.5); XCTAssertEqual(n[3].length, 1); XCTAssertEqual(n[3].technique, .bend(semitones: 2, release: false))
        XCTAssertEqual(n[3].targetMidi(), Tuning.standard.midi(string: 2, fret: 10))
        XCTAssertEqual(n[4].technique, .vibrato)
        XCTAssertEqual(n[5].technique, .bend(semitones: 2, release: true))
        XCTAssertEqual(n[7].technique, .slide); XCTAssertEqual(n[7].fret, 8)
        XCTAssertEqual(n[9].technique, .pullOff)
    }

    func testBadTokens() {
        for bad in ["7.3", "3", "3.x", "3.5h4", "3.7p9", "3.7b20", "3.7b9r8", "3.7q", "3.7:0"] {
            XCTAssertThrowsError(try Tab.parse(bad), bad)
        }
    }

    func testChordParse() {
        let h = ChordHit.parse("E5:4 A5:2", strumEvery: 1)
        XCTAssertEqual(h.count, 6)
        XCTAssertEqual(h[4], ChordHit(chord: "A5", beat: 4, length: 1))
    }
}

final class CurriculumTests: XCTestCase {
    func testIDsUniqueAndContentValid() {
        let ids = Curriculum.exercises.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate exercise ids")
        let lessonIDs = Curriculum.lessons.map(\.id)
        XCTAssertEqual(Set(lessonIDs).count, lessonIDs.count)
        for e in Curriculum.exercises {
            switch e.content {
            case .notes(let n):
                XCTAssertFalse(n.isEmpty, e.id)
                for note in n { XCTAssertTrue((0...22).contains(note.fret), "\(e.id) fret \(note.fret)") }
                // Legato notes continue on the same string as the note before.
                for (a, b) in zip(n, n.dropFirst()) where b.isLegato { XCTAssertEqual(a.string, b.string, e.id) }
                XCTAssertGreaterThanOrEqual(e.targetBpm, e.bpm, e.id)
            case .chords(let c):
                for h in c { XCTAssertNotNil(h.shape, "\(e.id) unknown chord \(h.chord)") }
            case .improvise(let im):
                for b in im.bars { XCTAssertNotNil(ChordShape.named(b), "\(e.id) unknown chord \(b)") }
            default: break
            }
            for b in e.backing ?? [] { XCTAssertNotNil(ChordShape.named(b), "\(e.id) backing \(b)") }
        }
        for s in Songs.library { XCTAssertNotNil(Curriculum.lesson(s.afterLesson), "\(s.title) points to \(s.afterLesson)") }
    }

    func testLeadMaterialStaysInKey() {
        // Everything from the box onward is in A (blues scale covers the blue-note bends); riffs are in E minor pentatonic.
        let aUnits = ["u7", "u8", "u9", "u10", "u12", "u13"]
        for u in Curriculum.units where aUnits.contains(u.id) {
            for e in u.lessons.flatMap(\.exercises) {
                guard case .notes(let n) = e.content else { continue }
                for note in n {
                    XCTAssertTrue(Scale.blues.contains(midi: note.midi(), root: 9), "\(e.id) \(note) not in A blues")
                    XCTAssertTrue(Scale.blues.contains(midi: note.targetMidi(), root: 9), "\(e.id) bend target out of key")
                }
            }
        }
        for e in Curriculum.units.first(where: { $0.id == "u6" })!.lessons.flatMap(\.exercises) {
            guard case .notes(let n) = e.content else { continue }
            for note in n { XCTAssertTrue(Scale.minorPentatonic.contains(midi: note.midi(), root: 4), "\(e.id) \(note)") }
        }
    }

    func testSoloBarsAreFourBeats() throws {
        for (i, bar) in SoloPiece.bars.enumerated() {
            let n = try Tab.parse(bar + " -:0.0001", step: 0.5)
            let end = n.map { $0.beat + $0.length }.max() ?? 0
            // Bars that end in a rest: count tokens instead.
            var tokens = 0.0
            for t in bar.split(separator: " ") {
                if let c = t.firstIndex(of: ":") { tokens += Double(t[t.index(after: c)...]) ?? 0 } else { tokens += 1 }
            }
            let beats: Double = tokens * 0.5
            XCTAssertEqual(beats, 4.0, "bar \(i + 1) is \(beats) beats")
            XCTAssertLessThanOrEqual(end, 4.001)
        }
        let full = try Tab.parse(SoloPiece.full, step: 0.5)
        XCTAssertGreaterThan(full.count, 50)
    }

    func testUnlockOrder() {
        var p = PracticeProgress()
        let all = Curriculum.lessons
        XCTAssertTrue(p.isUnlocked(all[0], in: Curriculum.units))
        XCTAssertFalse(p.isUnlocked(all[1], in: Curriculum.units))
        for e in all[0].exercises { p.exercises[e.id] = { var x = ExerciseProgress(); x.bestStars = 1; return x }() }
        XCTAssertTrue(p.isUnlocked(all[1], in: Curriculum.units))
    }
}

// MARK: - Detection

final class DetectionTests: XCTestCase {
    let sr = 48000.0

    func sine(_ f: Double, seconds: Double) -> [Float] {
        let w: Double = 2 * Double.pi * f / sr
        return (0..<Int(seconds * sr)).map { (i: Int) -> Float in
            let t = Double(i) * w
            let v: Double = 0.4 * sin(t) + 0.15 * sin(2 * t)
            return Float(v)
        }
    }

    func testYinOnSinesAcrossTheNeck() {
        let d = PitchDetector(sampleRate: sr)
        for midi in [40, 45, 50, 55, 59, 64, 69, 76, 84] {
            let f = Music.frequency(midi: Double(midi))
            let est = d.estimate(sine(f, seconds: 0.05)[...])
            XCTAssertNotNil(est, "midi \(midi)")
            XCTAssertEqual(est!.midi, Double(midi), accuracy: 0.05, "midi \(midi)")
            XCTAssertGreaterThan(est!.clarity, 0.9)
        }
    }

    func testYinOnPluckedStrings() {
        let d = PitchDetector(sampleRate: sr)
        for midi in [40, 47, 52, 57, 62, 69, 74] {
            var s = Synth(sampleRate: sr)
            var out = [Float](repeating: 0, count: Int(0.5 * sr))
            s.pluck(into: &out, at: 0, duration: 0.5) { _ in Double(midi) }
            let est = d.estimate(out[Int(0.1 * sr)..<Int(0.1 * sr) + 2048])
            XCTAssertNotNil(est, "midi \(midi)")
            XCTAssertEqual(est!.midi, Double(midi), accuracy: 0.1, "midi \(midi)")
        }
    }

    func testSilenceHasNoPitch() {
        XCTAssertNil(PitchDetector(sampleRate: sr).estimate([Float](repeating: 0, count: 2048)[...]))
    }

    func testChordRecognition() {
        let chroma = ChromaAnalyzer(sampleRate: sr)
        for name in ["E5", "A5", "Em", "Am", "G", "C", "D", "E", "A"] {
            var s = Synth(sampleRate: sr)
            var out = [Float](repeating: 0, count: Int(sr))
            s.strum(into: &out, at: 0, chord: ChordShape.named(name)!, duration: 1)
            let c = chroma.chroma(out[Int(0.15 * sr)..<Int(0.15 * sr) + 8192])
            let m = ChromaAnalyzer.matches(c, expected: ChordShape.named(name)!)
            XCTAssertTrue(m.ok, "\(name) sim \(m.score) best \(ChromaAnalyzer.bestChord(c))")
        }
        // And it rejects the wrong chord.
        var s = Synth(sampleRate: sr)
        var out = [Float](repeating: 0, count: Int(sr))
        s.strum(into: &out, at: 0, chord: ChordShape.named("C")!, duration: 1)
        let c = chroma.chroma(out[Int(0.15 * sr)..<Int(0.15 * sr) + 8192])
        XCTAssertFalse(ChromaAnalyzer.matches(c, expected: ChordShape.named("E")!).ok)
    }
}

// MARK: - End to end: synth plays, the app's listener grades

final class EndToEndTests: XCTestCase {
    let sr = 48000.0

    /// Play an exercise through the synth with a little noise and run the full listening pipeline.
    func perform(_ e: Exercise, bpm: Double? = nil, transform: ([TabNote]) -> [TabNote] = { $0 },
                 shiftMs: Double = 0) -> ScoreReport {
        let bpm = bpm ?? e.bpm
        let lead = 0.5
        var synth = Synth(sampleRate: sr)
        let notes = transform(e.expandedNotes())
        var audio = synth.render(notes: notes, bpm: bpm, gain: 0.4, lead: lead + shiftMs / 1000)
        var rng = SystemRandomNumberGenerator()
        for i in audio.indices { audio[i] += Float.random(in: -0.002...0.002, using: &rng) }
        let analyzer = FrameAnalyzer(sampleRate: sr)
        let tracker = NoteTracker()
        var i = 0
        while i < audio.count {
            let chunk = Array(audio[i..<min(audio.count, i + 1024)])
            tracker.feed(analyzer.process(chunk))
            i += 1024
        }
        tracker.flush(at: Double(audio.count) / sr)
        return Scorer.scoreNotes(e, bpm: bpm, startTime: lead, played: tracker.finished)
    }

    func ex(_ id: String) -> Exercise { Curriculum.exercises.first { $0.id == id }! }

    func testCleanPerformancesScoreHigh() {
        for id in ["strings-open", "tab-first", "pick-low-e", "spider-up", "box-up", "box-eighths", "riff-one", "box-3s"] {
            let r = perform(ex(id))
            XCTAssertGreaterThanOrEqual(r.hitRate, 0.9, "\(id): hit \(r.hitRate) \(r.notes.filter { !$0.hit }.map { "\($0.expected.string).\($0.expected.fret)->\(String(describing: $0.playedMidi))" })")
            XCTAssertGreaterThanOrEqual(r.score, 80, "\(id) score \(r.score)")
            XCTAssertLessThan(abs(r.meanOffsetMs ?? 999), 40, "\(id) timing \(String(describing: r.meanOffsetMs))")
        }
    }

    func testLegatoIsHeardAsLegato() {
        let r = perform(ex("hammers"))
        XCTAssertGreaterThanOrEqual(r.hitRate, 0.85, "\(r.notes.map { ($0.expected.fret, $0.playedMidi as Any, $0.technique) })")
        let legato = r.notes.filter { $0.expected.isLegato }
        XCTAssertGreaterThanOrEqual(Double(legato.filter { $0.technique.isGood }.count), Double(legato.count) * 0.75)
    }

    func testBendsAreMeasured() {
        let r = perform(ex("bend-whole"))
        let bends = r.notes.filter { if case .bend = $0.expected.technique { return true } else { return false } }
        XCTAssertFalse(bends.isEmpty)
        for b in bends {
            XCTAssertTrue(b.hit, "bend base missed")
            XCTAssertNotNil(b.bendCents)
            XCTAssertLessThan(abs(b.bendCents ?? 999), 30, "bend reached \(String(describing: b.bendCents))")
        }
        // A lazy half bend where a whole bend was asked is flagged flat.
        let lazy = perform(ex("bend-whole")) { notes in
            notes.map { n in var c = n; if case .bend = n.technique { c.technique = .bend(semitones: 1, release: false) }; return c }
        }
        let lazyBends = lazy.notes.compactMap(\.bendCents)
        XCTAssertTrue(lazyBends.allSatisfy { $0 < -60 }, "\(lazyBends)")
        let fb = Coach.feedback(for: lazy, exercise: ex("bend-whole"))
        XCTAssertTrue(fb.tips.contains { $0.contains("Bends fall short") }, "\(fb.tips)")
    }

    func testVibratoIsMeasured() {
        let r = perform(ex("vibrato"))
        let v = r.notes.filter { $0.technique.isGood }.count
        XCTAssertGreaterThanOrEqual(v, 3, "\(r.notes.map(\.technique))")
    }

    func testTheSoloCanBeGraded() {
        let r = perform(ex("solo-part-1"))
        XCTAssertGreaterThanOrEqual(r.hitRate, 0.85, "\(r.notes.filter { !$0.hit }.map { "\($0.expected.string).\($0.expected.fret) \($0.expected.technique)->\(String(describing: $0.playedMidi))" })")
    }

    func testWrongFretIsDiagnosed() {
        // Play every other note one fret too high.
        let r = perform(ex("box-up")) { notes in
            notes.enumerated().map { i, n in var c = n; if i % 2 == 0 { c.fret += 1 }; return c }
        }
        XCTAssertLessThan(r.hitRate, 0.6)
        let fb = Coach.feedback(for: r, exercise: ex("box-up"))
        XCTAssertTrue(fb.tips.first?.contains("1 fret too high") ?? false, "\(fb.tips)")
        XCTAssertLessThan(r.stars, 2)
    }

    func testDraggingIsDiagnosed() {
        let r = perform(ex("quarters"), shiftMs: 90)
        XCTAssertGreaterThan(r.meanOffsetMs ?? 0, 60)
        let fb = Coach.feedback(for: r, exercise: ex("quarters"))
        XCTAssertTrue(fb.tips.contains { $0.contains("behind the click") }, "\(fb.tips)")
    }

    func testChordExerciseEndToEnd() {
        let e = ex("em-g")
        var synth = Synth(sampleRate: sr)
        let lead = 0.5
        let audio = synth.render(chords: e.expandedChords(), bpm: e.bpm, lead: lead)
        let analyzer = FrameAnalyzer(sampleRate: sr)
        var chroma: [(Double, [Double])] = []
        var onsets: [Double] = []
        var i = 0
        while i < audio.count {
            let frames = analyzer.process(Array(audio[i..<min(audio.count, i + 2048)]))
            onsets += frames.filter(\.onset).map(\.time)
            if let t = frames.last?.time { chroma.append((t, analyzer.chromaNow())) }
            i += 2048
        }
        let r = Scorer.scoreChords(e, bpm: e.bpm, startTime: lead, chroma: chroma, onsets: onsets)
        XCTAssertGreaterThanOrEqual(r.hitRate, 0.85, "\(r.chords.map { ($0.hit.chord, $0.recognized, $0.similarity) })")
        XCTAssertGreaterThanOrEqual(r.score, 75)
    }

    func testImprovScoring() {
        // A "solo" made of the lick exercises, played over 8 bars of A.
        let e = ex("jam-a")
        var synth = Synth(sampleRate: sr)
        let licks = try! Tab.parse("1.8 1.5 2.8 2.5 3.7b9:2 3.5:2 -:8 2.8b10:2 1.5 2.8 2.5:2 -:2 -:8 4.5h7 3.5h7 2.5h8 1.5h8 1.5~:4 -:8 3.7 3.5 4.7 4.5 5.7 5.5 6.8 6.5~:9", step: 0.5)
        let audio = synth.render(notes: licks, bpm: e.bpm, gain: 0.4, lead: 0.5)
        let analyzer = FrameAnalyzer(sampleRate: sr)
        let tracker = NoteTracker()
        tracker.feed(analyzer.process(audio))
        tracker.flush(at: Double(audio.count) / sr)
        let r = Scorer.scoreImprov(e, bpm: e.bpm, startTime: 0.5, played: tracker.finished)
        let s = r.improv!
        XCTAssertGreaterThan(s.inScale, 0.9)
        XCTAssertGreaterThanOrEqual(s.bends, 2)
        XCTAssertGreaterThanOrEqual(s.phrases, 3)
        XCTAssertGreaterThanOrEqual(r.score, 60, "\(s)")
    }
}

final class CoachTests: XCTestCase {
    func testTempoRules() {
        let e = Curriculum.exercises.first { $0.id == "box-up" }!
        func report(_ score: Double, bpm: Double) -> ScoreReport {
            ScoreReport(exerciseID: e.id, bpm: bpm, date: Date(), score: score, stars: Scorer.stars(score: score, bpm: bpm, target: e.targetBpm),
                        notes: [], chords: [], improv: nil, extraNotes: 0, meanOffsetMs: nil, sdOffsetMs: nil, meanCents: nil)
        }
        XCTAssertEqual(Coach.nextBpm(report(95, bpm: 60), exercise: e), 65)
        XCTAssertEqual(Coach.nextBpm(report(95, bpm: 100), exercise: e), 100)
        XCTAssertEqual(Coach.nextBpm(report(40, bpm: 60), exercise: e), 50)
        XCTAssertEqual(Coach.nextBpm(report(75, bpm: 70), exercise: e), 70)
        XCTAssertEqual(report(95, bpm: 100).stars, 3)
        XCTAssertEqual(report(95, bpm: 80).stars, 2)
    }

    func testStreakAndPlan() {
        var p = PracticeProgress()
        let cal = Calendar(identifier: .gregorian)
        let today = Date()
        p.practiceDays = [-2, -1, 0].map { PracticeProgress.dayKey(cal.date(byAdding: .day, value: $0, to: today)!) }
        XCTAssertEqual(p.streak(today: today), 3)
        let plan = Planner.today(PracticeProgress(), curriculum: Curriculum.units)
        XCTAssertEqual(plan.first?.kind, .new)
        XCTAssertEqual(plan.first?.exercise.id, "strings-open")
        // After the first lessons, the warm-up appears.
        var q = PracticeProgress()
        for l in Curriculum.lessons.prefix(5) { for e in l.exercises { q.exercises[e.id] = { var x = ExerciseProgress(); x.bestStars = 2; return x }() } }
        let plan2 = Planner.today(q, curriculum: Curriculum.units)
        XCTAssertEqual(plan2.first?.kind, .warmup)
        XCTAssertTrue(plan2.contains { $0.kind == .review })
        XCTAssertTrue(plan2.contains { $0.kind == .new })
    }

    func testPracticeTrackTiming() {
        var s = Synth(sampleRate: 48000)
        let e = Curriculum.exercises.first { $0.id == "twelve-bar" }!
        let track = s.practiceTrack(e, bpm: 120, options: .init(countInBeats: 4, click: true, shuffle: true))
        // 4 count-in beats + 48 beats at 0.5 s + tail.
        XCTAssertEqual(Double(track.count) / 48000, 2 + 24 + 1.2, accuracy: 0.01)
        XCTAssertTrue(track.allSatisfy { abs($0) <= 1 })
    }
}
