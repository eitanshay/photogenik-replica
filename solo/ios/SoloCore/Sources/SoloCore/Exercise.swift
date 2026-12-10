import Foundation

// MARK: - Tab notes

public enum Technique: Codable, Equatable, Hashable, Sendable {
    case none
    case hammerOn, pullOff, slide
    /// Bend up by semitones; optionally release back down.
    case bend(semitones: Int, release: Bool)
    case vibrato

    public var label: String {
        switch self {
        case .none: return ""
        case .hammerOn: return "h"
        case .pullOff: return "p"
        case .slide: return "/"
        case .bend(let s, let r): return "b\(s == 1 ? "½" : s == 2 ? "1" : "\(s)")\(r ? "r" : "")"
        case .vibrato: return "~"
        }
    }
}

public struct TabNote: Codable, Equatable, Hashable, Sendable {
    /// 1 = high e ... 6 = low E.
    public var string: Int
    public var fret: Int
    /// Start, in beats from the start of the exercise.
    public var beat: Double
    public var length: Double
    public var technique: Technique

    public init(string: Int, fret: Int, beat: Double, length: Double, technique: Technique = .none) {
        self.string = string
        self.fret = fret
        self.beat = beat
        self.length = length
        self.technique = technique
    }

    public func midi(_ tuning: Tuning = .standard) -> Int { tuning.midi(string: string, fret: fret) }

    /// The pitch that should be heard at the peak (bend target included).
    public func targetMidi(_ tuning: Tuning = .standard) -> Int {
        if case .bend(let s, _) = technique { return midi(tuning) + s }
        return midi(tuning)
    }

    /// Legato notes are sounded by the fretting hand, not picked.
    public var isLegato: Bool { technique == .hammerOn || technique == .pullOff || technique == .slide }
}

public enum TabError: Error, Equatable, CustomStringConvertible {
    case badToken(String)
    public var description: String {
        switch self { case .badToken(let t): return "Can't read \"\(t)\". Write notes as string.fret, e.g. 3.7 or 2.8b10." }
    }
}

/// A tiny tab language for writing exercises (and for entering your own tabs in the app).
///
///     3.7        string 3, fret 7
///     3.5h7      pick fret 5, hammer on to 7       3.7p5   pull off 7 to 5
///     3.5/7      slide 5 up to 7 (or 3.7/5 down)
///     3.7b9      bend fret 7 up to the pitch of fret 9;  3.7b9r7  bend and release
///     1.5~       vibrato
///     -          rest
///     :2         hold for 2 steps (append to any note or rest)
///     |          bar line (ignored)
///
/// Every token takes one `step` (in beats) unless it has a :multiplier.
public enum Tab {
    public static func parse(_ text: String, step: Double = 1, startBeat: Double = 0) throws -> [TabNote] {
        var notes: [TabNote] = []
        var beat = startBeat
        for raw in text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            var token = String(raw)
            if token == "|" { continue }
            var mult = 1.0
            if let colon = token.firstIndex(of: ":") {
                guard let m = Double(token[token.index(after: colon)...]), m > 0 else { throw TabError.badToken(token) }
                mult = m
                token = String(token[..<colon])
            }
            let len = step * mult
            if token == "-" { beat += len; continue }
            notes.append(contentsOf: try parseNote(token, beat: beat, length: len))
            beat += len
        }
        return notes
    }

    private static func parseNote(_ token: String, beat: Double, length: Double) throws -> [TabNote] {
        let parts = token.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, let s = Int(parts[0]), (1...6).contains(s) else { throw TabError.badToken(token) }
        var rest = Substring(parts[1])
        func number() -> Int? {
            let digits = rest.prefix(while: { $0.isNumber })
            guard !digits.isEmpty else { return nil }
            rest = rest.dropFirst(digits.count)
            return Int(digits)
        }
        guard let fret = number(), fret <= 24 else { throw TabError.badToken(token) }
        guard let op = rest.first else { return [TabNote(string: s, fret: fret, beat: beat, length: length)] }
        rest = rest.dropFirst()
        switch op {
        case "~":
            guard rest.isEmpty else { throw TabError.badToken(token) }
            return [TabNote(string: s, fret: fret, beat: beat, length: length, technique: .vibrato)]
        case "h", "p", "/", "\\":
            guard let to = number(), rest.isEmpty else { throw TabError.badToken(token) }
            let tech: Technique = op == "h" ? .hammerOn : op == "p" ? .pullOff : .slide
            if op == "h" && to <= fret { throw TabError.badToken(token) }
            if op == "p" && to >= fret { throw TabError.badToken(token) }
            let half = length / 2
            return [TabNote(string: s, fret: fret, beat: beat, length: half),
                    TabNote(string: s, fret: to, beat: beat + half, length: half, technique: tech)]
        case "b":
            guard let to = number(), to > fret, to - fret <= 3 else { throw TabError.badToken(token) }
            var release = false
            if rest.first == "r" {
                rest = rest.dropFirst()
                guard let back = number(), back == fret else { throw TabError.badToken(token) }
                release = true
            }
            guard rest.isEmpty else { throw TabError.badToken(token) }
            return [TabNote(string: s, fret: fret, beat: beat, length: length, technique: .bend(semitones: to - fret, release: release))]
        default:
            throw TabError.badToken(token)
        }
    }

    /// Back to text (one token per note, steps not reconstructed). Used to display custom tabs.
    public static func format(_ notes: [TabNote]) -> String {
        notes.map { n in
            switch n.technique {
            case .bend(let s, let r): return "\(n.string).\(n.fret)b\(n.fret + s)" + (r ? "r\(n.fret)" : "")
            case .vibrato: return "\(n.string).\(n.fret)~"
            default: return "\(n.string).\(n.fret)"
            }
        }.joined(separator: " ")
    }
}

// MARK: - Exercises

public struct ChordHit: Codable, Equatable, Hashable, Sendable {
    public var chord: String
    public var beat: Double
    public var length: Double

    public init(chord: String, beat: Double, length: Double) {
        self.chord = chord
        self.beat = beat
        self.length = length
    }

    public var shape: ChordShape? { ChordShape.named(chord) }

    /// "E5:4 A5:4 E5:2 G5:2" -> hits, each lasting its count of beats, struck `strums` times.
    public static func parse(_ text: String, strumEvery: Double? = nil) -> [ChordHit] {
        var beat = 0.0
        var hits: [ChordHit] = []
        for raw in text.split(separator: " ") where raw != "|" {
            let p = raw.split(separator: ":")
            let name = String(p[0])
            let len = p.count > 1 ? Double(p[1]) ?? 4 : 4
            if let every = strumEvery {
                var b = 0.0
                while b < len - 1e-9 {
                    hits.append(ChordHit(chord: name, beat: beat + b, length: min(every, len - b)))
                    b += every
                }
            } else {
                hits.append(ChordHit(chord: name, beat: beat, length: len))
            }
            beat += len
        }
        return hits
    }
}

/// Improvisation over a progression: graded on note choice, rhythm and expression rather than exact notes.
public struct Improv: Codable, Equatable, Hashable, Sendable {
    public var root: PitchClass
    public var scale: Scale
    /// One chord name per bar, for the backing track and for target-note checks.
    public var bars: [String]
    /// Land on a chord tone at each chord change.
    public var targetChordTones: Bool

    public init(root: PitchClass, scale: Scale, bars: [String], targetChordTones: Bool = false) {
        self.root = root
        self.scale = scale
        self.bars = bars
        self.targetChordTones = targetChordTones
    }

    public static let twelveBarA = ["A5", "A5", "A5", "A5", "D5", "D5", "A5", "A5", "E5", "D5", "A5", "E5"]
}

public enum ExerciseContent: Codable, Equatable, Hashable, Sendable {
    /// Play these notes in time.
    case notes([TabNote])
    /// Strum these chords in time.
    case chords([ChordHit])
    /// Tune every string.
    case tune
    /// Find each note name anywhere (untimed). Optional string restriction.
    case findNotes([PitchClass], string: Int?)
    /// Free solo over a progression.
    case improvise(Improv)
}

public struct Exercise: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var instruction: String
    public var content: ExerciseContent
    public var bpm: Double
    /// Tempo that earns three stars.
    public var targetBpm: Double
    public var beatsPerBar: Int
    /// Times through the pattern per attempt.
    public var loops: Int
    /// Backing: chords per bar while playing (bass + drums), or nil for click only.
    public var backing: [String]?

    public init(id: String, title: String, instruction: String, content: ExerciseContent, bpm: Double = 60,
                targetBpm: Double? = nil, beatsPerBar: Int = 4, loops: Int = 2, backing: [String]? = nil) {
        self.id = id
        self.title = title
        self.instruction = instruction
        self.content = content
        self.bpm = bpm
        self.targetBpm = targetBpm ?? bpm
        self.beatsPerBar = beatsPerBar
        self.loops = loops
        self.backing = backing
    }

    /// Length of one pass, rounded up to whole bars.
    public var beatsPerLoop: Double {
        let raw: Double
        switch content {
        case .notes(let n): raw = n.map { $0.beat + $0.length }.max() ?? 0
        case .chords(let c): raw = c.map { $0.beat + $0.length }.max() ?? 0
        case .improvise(let i): raw = Double(i.bars.count * beatsPerBar)
        case .tune, .findNotes: raw = 0
        }
        let bar = Double(beatsPerBar)
        return max(bar, (raw / bar).rounded(.up) * bar)
    }

    public var isTimed: Bool {
        switch content { case .tune, .findNotes: return false; default: return true }
    }

    /// Notes repeated for every loop.
    public func expandedNotes() -> [TabNote] {
        guard case .notes(let n) = content else { return [] }
        return (0..<loops).flatMap { l in n.map { var c = $0; c.beat += Double(l) * beatsPerLoop; return c } }
    }

    public func expandedChords() -> [ChordHit] {
        guard case .chords(let c) = content else { return [] }
        return (0..<loops).flatMap { l in c.map { var h = $0; h.beat += Double(l) * beatsPerLoop; return h } }
    }

    public func seconds(beats: Double, bpm: Double? = nil) -> Double { beats * 60 / (bpm ?? self.bpm) }
}
