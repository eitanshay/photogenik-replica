import Foundation

// MARK: - Results

public enum TechniqueVerdict: Codable, Equatable, Sendable {
    case notApplicable
    case good(String)
    case needsWork(String)

    public var isGood: Bool { if case .good = self { return true } else { return false } }
    public var applies: Bool { self != .notApplicable }
}

public struct NoteResult: Codable, Equatable, Sendable {
    public var expected: TabNote
    public var expectedTime: Double
    public var playedMidi: Int?
    /// Positive = late.
    public var offsetMs: Double?
    public var cents: Double?
    public var correctPitch: Bool
    public var technique: TechniqueVerdict
    /// How high a bend got relative to its target, in cents (negative = flat).
    public var bendCents: Double?

    public var hit: Bool { correctPitch }
}

public struct ChordResult: Codable, Equatable, Sendable {
    public var hit: ChordHit
    public var expectedTime: Double
    public var recognized: Bool
    public var similarity: Double
    public var offsetMs: Double?
}

public struct ImprovStats: Codable, Equatable, Sendable {
    public var notes: Int
    public var inScale: Double
    public var onGrid: Double
    public var bends: Int
    public var vibratos: Int
    public var phrases: Int
    public var targetHits: Int
    public var targetChances: Int
    public var notesPerBar: Double
}

public struct ScoreReport: Codable, Equatable, Sendable {
    public var exerciseID: String
    public var bpm: Double
    public var date: Date
    public var score: Double
    public var stars: Int
    public var notes: [NoteResult]
    public var chords: [ChordResult]
    public var improv: ImprovStats?
    public var extraNotes: Int
    public var meanOffsetMs: Double?
    public var sdOffsetMs: Double?
    public var meanCents: Double?

    public var hitRate: Double {
        if !notes.isEmpty { return Double(notes.filter(\.hit).count) / Double(notes.count) }
        if !chords.isEmpty { return Double(chords.filter(\.recognized).count) / Double(chords.count) }
        return improv.map { $0.inScale } ?? 0
    }
}

// MARK: - Scorer

public enum Scorer {
    public static func stars(score: Double, bpm: Double, target: Double) -> Int {
        if score >= 92 && bpm >= target - 0.5 { return 3 }
        if score >= 80 { return 2 }
        if score >= 60 { return 1 }
        return 0
    }

    static func timingStats(_ offsets: [Double]) -> (mean: Double?, sd: Double?, score: Double) {
        guard !offsets.isEmpty else { return (nil, nil, 0) }
        let mean = offsets.reduce(0, +) / Double(offsets.count)
        let sd = (offsets.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(offsets.count)).squareRoot()
        let tight = Double(offsets.filter { abs($0) <= 60 }.count) / Double(offsets.count)
        return (mean, sd, tight)
    }

    /// Notes exercise. `startTime` is when beat 0 of the first loop sounds, on the same clock as the notes.
    public static func scoreNotes(_ exercise: Exercise, bpm: Double, startTime: Double, played: [NoteEvent],
                                  tuning: Tuning = .standard, date: Date = Date()) -> ScoreReport {
        let beatSec = 60 / bpm
        let expected = exercise.expandedNotes()
        var used = Set<Int>()
        var results: [NoteResult] = []

        for e in expected {
            let t = startTime + e.beat * beatSec
            let window = min(0.3, max(0.13, 0.45 * beatSec)) * (e.isLegato ? 1.6 : 1)
            let targetMidi = e.midi(tuning)
            var best: (i: Int, dist: Double, pitchOK: Bool)?
            for (i, p) in played.enumerated() where !used.contains(i) {
                let dist = abs(p.start - t)
                guard dist <= window else { continue }
                let ok = p.midi == targetMidi
                // Prefer the right pitch; among equals, the closest in time.
                if best == nil || (ok && !best!.pitchOK) || (ok == best!.pitchOK && dist < best!.dist) {
                    best = (i, dist, ok)
                }
            }
            guard let b = best else {
                results.append(NoteResult(expected: e, expectedTime: t, playedMidi: nil, offsetMs: nil, cents: nil,
                                          correctPitch: false, technique: e.technique == .none ? .notApplicable : .needsWork("missed")))
                continue
            }
            used.insert(b.i)
            let p = played[b.i]
            var verdict = TechniqueVerdict.notApplicable
            var bendCents: Double?
            if b.pitchOK {
                switch e.technique {
                case .bend(let semis, let release):
                    let target = Double(targetMidi + semis)
                    let reached = (p.maxMidi - target) * 100
                    bendCents = reached
                    if reached < -30 { verdict = .needsWork(String(format: "bend %.0f cents flat", -reached)) }
                    else if reached > 40 { verdict = .needsWork(String(format: "bend %.0f cents sharp", reached)) }
                    else if release && p.lastMidi > Double(targetMidi) + 0.5 { verdict = .needsWork("didn't release fully") }
                    else { verdict = .good("bend in tune") }
                case .vibrato:
                    let v = Expression.vibrato(p)
                    if let v {
                        if v.depthCents < 20 { verdict = .needsWork("vibrato too shallow") }
                        else if v.rateHz > 8.5 { verdict = .needsWork("vibrato too fast") }
                        else if v.rateHz < 3 { verdict = .needsWork("vibrato too slow") }
                        else { verdict = .good(String(format: "vibrato %.1f Hz", v.rateHz)) }
                    } else { verdict = .needsWork("no vibrato heard") }
                case .hammerOn, .pullOff, .slide:
                    verdict = p.attack == .legato ? .good("clean legato") : .needsWork("picked instead of legato")
                case .none:
                    break
                }
            }
            results.append(NoteResult(expected: e, expectedTime: t, playedMidi: p.midi,
                                      offsetMs: (p.start - t) * 1000, cents: p.cents, correctPitch: b.pitchOK,
                                      technique: verdict, bendCents: bendCents))
        }

        // Extra notes: clear, sustained notes nobody asked for (slide transitions and noise excluded).
        let end = startTime + Double(exercise.loops) * exercise.beatsPerLoop * beatSec
        let extras = played.enumerated().filter { i, p in
            !used.contains(i) && p.duration > 0.09 && p.clarity > 0.8 && p.start >= startTime - 0.2 && p.start <= end
        }.count

        let timed = results.filter { $0.correctPitch && !$0.expected.isLegato }.compactMap(\.offsetMs)
        let timing = timingStats(timed)
        let hits = Double(results.filter(\.hit).count)
        let hitRate = expected.isEmpty ? 0 : hits / Double(expected.count)
        let techs = results.filter { $0.technique.applies }
        let techScore = techs.isEmpty ? 1 : Double(techs.filter { $0.technique.isGood }.count) / Double(techs.count)
        let extraPenalty = min(0.15, Double(extras) / Double(max(1, expected.count)) * 0.3)
        let score = max(0, 100 * (0.62 * hitRate + 0.23 * timing.score * hitRate + 0.15 * techScore * hitRate - extraPenalty))
        let centsList = results.compactMap { $0.correctPitch ? $0.cents : nil }
        return ScoreReport(exerciseID: exercise.id, bpm: bpm, date: date, score: score,
                           stars: stars(score: score, bpm: bpm, target: exercise.targetBpm),
                           notes: results, chords: [], improv: nil, extraNotes: extras,
                           meanOffsetMs: timing.mean, sdOffsetMs: timing.sd,
                           meanCents: centsList.isEmpty ? nil : centsList.reduce(0, +) / Double(centsList.count))
    }

    /// Chord exercise. `chroma` is a stream of (time, chroma) samples; `onsets` are strum attack times.
    public static func scoreChords(_ exercise: Exercise, bpm: Double, startTime: Double, chroma: [(Double, [Double])],
                                   onsets: [Double], date: Date = Date()) -> ScoreReport {
        let beatSec = 60 / bpm
        var results: [ChordResult] = []
        for h in exercise.expandedChords() {
            let t = startTime + h.beat * beatSec
            let from = t + 0.07, to = t + max(0.12, h.length * beatSec - 0.04)
            let slice = chroma.filter { $0.0 >= from && $0.0 <= to }.map(\.1)
            var avg = [Double](repeating: 0, count: 12)
            for c in slice { for k in 0..<12 { avg[k] += c[k] } }
            let n = avg.reduce(0) { $0 + $1 * $1 }.squareRoot()
            if n > 0 { avg = avg.map { $0 / n } }
            let m = (h.shape != nil && n > 0) ? ChromaAnalyzer.matches(avg, expected: h.shape!) : (false, 0)
            let window = min(0.3, max(0.13, 0.45 * beatSec))
            let onset = onsets.min(by: { abs($0 - t) < abs($1 - t) }).flatMap { abs($0 - t) <= window ? $0 : nil }
            results.append(ChordResult(hit: h, expectedTime: t, recognized: m.0, similarity: m.1,
                                       offsetMs: onset.map { ($0 - t) * 1000 }))
        }
        let rec = results.isEmpty ? 0 : Double(results.filter(\.recognized).count) / Double(results.count)
        let timing = timingStats(results.filter(\.recognized).compactMap(\.offsetMs))
        let struck = results.isEmpty ? 0 : Double(results.filter { $0.offsetMs != nil }.count) / Double(results.count)
        let score = 100 * (0.7 * rec + 0.2 * timing.score * rec + 0.1 * struck)
        return ScoreReport(exerciseID: exercise.id, bpm: bpm, date: date, score: score,
                           stars: stars(score: score, bpm: bpm, target: exercise.targetBpm),
                           notes: [], chords: results, improv: nil, extraNotes: 0,
                           meanOffsetMs: timing.mean, sdOffsetMs: timing.sd, meanCents: nil)
    }

    /// Improvisation: graded on note choice, rhythm, expression and phrasing.
    public static func scoreImprov(_ exercise: Exercise, bpm: Double, startTime: Double, played: [NoteEvent],
                                   date: Date = Date()) -> ScoreReport {
        guard case .improvise(let im) = exercise.content else {
            return scoreNotes(exercise, bpm: bpm, startTime: startTime, played: played, date: date)
        }
        let beatSec = 60 / bpm
        let barSec = beatSec * Double(exercise.beatsPerBar)
        let totalBars = im.bars.count * exercise.loops
        let end = startTime + Double(totalBars) * barSec
        let notes = played.filter { $0.start >= startTime - 0.1 && $0.start < end && $0.duration > 0.05 }

        let scalePCs = im.scale.pitchClasses(root: im.root)
        let inScale = notes.isEmpty ? 0 : Double(notes.filter { scalePCs.contains(Music.pitchClass($0.midi)) }.count) / Double(notes.count)
        let eighth = beatSec / 2
        let onGrid = notes.isEmpty ? 0 : Double(notes.filter { n in
            let pos = (n.start - startTime) / eighth
            return abs(pos - pos.rounded()) * eighth <= 0.06
        }.count) / Double(notes.count)
        let bends = notes.filter { Expression.isBend($0) }.count
        let vibratos = notes.filter { Expression.vibrato($0).map { $0.depthCents >= 20 } ?? false }.count

        // Phrases: groups separated by at least a beat of silence.
        var phrases = notes.isEmpty ? 0 : 1
        for (a, b) in zip(notes, notes.dropFirst()) where b.start - a.end >= beatSec { phrases += 1 }

        // Target notes: the first note in the first beat after a chord change should be a chord tone.
        var chances = 0, targetHits = 0
        if im.targetChordTones {
            for bar in 0..<totalBars {
                let chord = im.bars[bar % im.bars.count]
                let prev = bar == 0 ? nil : im.bars[(bar - 1) % im.bars.count]
                guard chord != prev, let shape = ChordShape.named(chord) else { continue }
                chances += 1
                let t0 = startTime + Double(bar) * barSec
                if let n = notes.first(where: { $0.start >= t0 - 0.1 && $0.start < t0 + beatSec }),
                   shape.pitchClasses.union([shape.root, (shape.root + (shape.quality == .minor ? 3 : 4)) % 12]).contains(Music.pitchClass(n.midi)) {
                    targetHits += 1
                }
            }
        }

        let perBar = Double(notes.count) / Double(max(1, totalBars))
        let densityOK = perBar >= 1.5 && perBar <= 12 ? 1.0 : perBar < 1.5 ? perBar / 1.5 : 0.6
        let expression = min(1, Double(bends + vibratos) / max(1, Double(totalBars) * 0.5))
        let phrasing = min(1, Double(phrases) / max(1, Double(totalBars) / 3))
        let targets = chances == 0 ? 1 : Double(targetHits) / Double(chances)
        var score = 100 * (0.35 * inScale + 0.15 * onGrid + 0.2 * expression + 0.15 * phrasing + 0.15 * targets) * densityOK
        if notes.count < 4 { score = min(score, 20) }
        let stats = ImprovStats(notes: notes.count, inScale: inScale, onGrid: onGrid, bends: bends, vibratos: vibratos,
                                phrases: phrases, targetHits: targetHits, targetChances: chances, notesPerBar: perBar)
        return ScoreReport(exerciseID: exercise.id, bpm: bpm, date: date, score: score,
                           stars: stars(score: score, bpm: bpm, target: exercise.targetBpm),
                           notes: [], chords: [], improv: stats, extraNotes: 0,
                           meanOffsetMs: nil, sdOffsetMs: nil, meanCents: nil)
    }
}

// MARK: - Expression analysis

public enum Expression {
    public struct Vibrato: Equatable { public var rateHz: Double; public var depthCents: Double }

    /// A gradual rise of at least 0.8 semitone above the starting pitch.
    public static func isBend(_ n: NoteEvent) -> Bool {
        guard n.contour.count >= 5 else { return false }
        return n.maxMidi - Double(n.midi) >= 0.8
    }

    /// Rate and peak-to-peak depth of periodic pitch wobble after the attack, if any.
    public static func vibrato(_ n: NoteEvent) -> Vibrato? {
        let pts = n.contour.filter { $0.t >= n.start + 0.12 }
        guard pts.count >= 12, let first = pts.first, let last = pts.last, last.t - first.t >= 0.3 else { return nil }
        // Remove the slow trend with a ~120 ms moving average.
        let span = max(2, Int(0.06 / max(0.001, (last.t - first.t) / Double(pts.count))))
        var detrended: [Double] = []
        for i in pts.indices {
            let lo = max(0, i - span), hi = min(pts.count - 1, i + span)
            let avg = pts[lo...hi].map(\.midi).reduce(0, +) / Double(hi - lo + 1)
            detrended.append(pts[i].midi - avg)
        }
        var crossings = 0
        for (a, b) in zip(detrended, detrended.dropFirst()) where (a < 0) != (b < 0) { crossings += 1 }
        let rate = Double(crossings) / 2 / (last.t - first.t)
        let sorted = detrended.sorted()
        let lo = sorted[sorted.count / 10], hi = sorted[sorted.count * 9 / 10]
        let depth = (hi - lo) * 100
        guard depth >= 8, crossings >= 3 else { return nil }
        return Vibrato(rateHz: rate, depthCents: depth)
    }
}
