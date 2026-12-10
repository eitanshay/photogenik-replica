import Foundation

// MARK: - Notes and pitch

/// A pitch class 0...11 with C = 0.
public typealias PitchClass = Int

public enum Music {
    public static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    public static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    /// Concert pitch reference, A4 = 440 Hz (MIDI 69).
    public static var a4: Double = 440

    public static func frequency(midi: Double) -> Double {
        a4 * pow(2, (midi - 69) / 12)
    }

    /// Fractional MIDI number for a frequency (69.0 = A4).
    public static func midi(frequency: Double) -> Double {
        69 + 12 * log2(frequency / a4)
    }

    public static func pitchClass(_ midi: Int) -> PitchClass { ((midi % 12) + 12) % 12 }

    public static func name(pitchClass pc: PitchClass, flats: Bool = false) -> String {
        (flats ? flatNames : sharpNames)[((pc % 12) + 12) % 12]
    }

    /// "A2", "C#4"...
    public static func name(midi: Int, flats: Bool = false) -> String {
        name(pitchClass: pitchClass(midi), flats: flats) + String(midi / 12 - 1)
    }

    public static func pitchClass(named raw: String) -> PitchClass? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if let i = sharpNames.firstIndex(of: s) { return i }
        if let i = flatNames.firstIndex(of: s) { return i }
        return nil
    }
}

// MARK: - Guitar

/// Standard tab convention: string 1 is the thin high e, string 6 is the thick low E.
public struct Tuning: Codable, Equatable, Sendable {
    public var name: String
    /// Open-string MIDI notes indexed by string number - 1 (index 0 = string 1, high e).
    public var openMidi: [Int]

    public init(name: String, openMidi: [Int]) {
        self.name = name
        self.openMidi = openMidi
    }

    public static let standard = Tuning(name: "Standard E", openMidi: [64, 59, 55, 50, 45, 40])
    public static let halfStepDown = Tuning(name: "Half step down (Eb)", openMidi: [63, 58, 54, 49, 44, 39])
    public static let dropD = Tuning(name: "Drop D", openMidi: [64, 59, 55, 50, 45, 38])
    public static let all: [Tuning] = [.standard, .halfStepDown, .dropD]

    public var stringCount: Int { openMidi.count }

    public func midi(string: Int, fret: Int) -> Int { openMidi[string - 1] + fret }

    /// Name printed on a string, low to high reading order: "E A D G B e".
    public func stringName(_ string: Int) -> String {
        let n = Music.name(pitchClass: Music.pitchClass(openMidi[string - 1]), flats: true)
        return string == 1 ? n.lowercased() : n
    }

    /// Every (string, fret) that plays this MIDI note within `maxFret`.
    public func positions(of midi: Int, maxFret: Int = 22) -> [(string: Int, fret: Int)] {
        (1...stringCount).compactMap { s in
            let f = midi - openMidi[s - 1]
            return (0...maxFret).contains(f) ? (s, f) : nil
        }
    }

    /// The open string nearest a frequency, with the cents offset from it (tuner mode).
    public func nearestString(to frequency: Double) -> (string: Int, cents: Double) {
        let m = Music.midi(frequency: frequency)
        var best = (string: 1, cents: Double.infinity)
        for s in 1...stringCount {
            let c = (m - Double(openMidi[s - 1])) * 100
            if abs(c) < abs(best.cents) { best = (s, c) }
        }
        return best
    }
}

// MARK: - Scales

public struct Scale: Codable, Equatable, Hashable, Sendable {
    public var name: String
    /// Semitones above the root.
    public var intervals: [Int]

    public init(name: String, intervals: [Int]) {
        self.name = name
        self.intervals = intervals
    }

    public static let minorPentatonic = Scale(name: "minor pentatonic", intervals: [0, 3, 5, 7, 10])
    public static let blues = Scale(name: "blues", intervals: [0, 3, 5, 6, 7, 10])
    public static let majorPentatonic = Scale(name: "major pentatonic", intervals: [0, 2, 4, 7, 9])
    public static let naturalMinor = Scale(name: "natural minor", intervals: [0, 2, 3, 5, 7, 8, 10])
    public static let major = Scale(name: "major", intervals: [0, 2, 4, 5, 7, 9, 11])
    public static let chromatic = Scale(name: "chromatic", intervals: Array(0..<12))

    public func pitchClasses(root: PitchClass) -> Set<PitchClass> {
        Set(intervals.map { (root + $0) % 12 })
    }

    public func contains(midi: Int, root: PitchClass) -> Bool {
        pitchClasses(root: root).contains(Music.pitchClass(midi))
    }
}

// MARK: - Chords

public enum ChordQuality: String, Codable, CaseIterable, Sendable {
    case power = "5", major = "", minor = "m"

    public var intervals: [Int] {
        switch self {
        case .power: return [0, 7]
        case .major: return [0, 4, 7]
        case .minor: return [0, 3, 7]
        }
    }
}

public struct ChordShape: Codable, Equatable, Hashable, Sendable {
    public var root: PitchClass
    public var quality: ChordQuality
    /// Frets from string 6 (low E) to string 1 (high e), like a chord chart. nil = don't play that string.
    public var frets: [Int?]

    public init(root: PitchClass, quality: ChordQuality, frets: [Int?]) {
        self.root = root
        self.quality = quality
        self.frets = frets
    }

    public var name: String { Music.name(pitchClass: root) + quality.rawValue }

    /// MIDI notes sounded, low to high.
    public func midiNotes(tuning: Tuning = .standard) -> [Int] {
        frets.enumerated().compactMap { i, f in
            guard let f else { return nil }
            return tuning.midi(string: 6 - i, fret: f)
        }
    }

    public var pitchClasses: Set<PitchClass> { Set(quality.intervals.map { (root + $0) % 12 }) }

    /// "x02210" style chart string.
    public var chart: String { frets.map { $0.map { $0 > 9 ? "(\($0))" : String($0) } ?? "x" }.joined() }

    public static func named(_ n: String) -> ChordShape? { Chords.library[n] }
}

public enum Chords {
    private static func c(_ root: String, _ q: ChordQuality, _ frets: [Int?]) -> (String, ChordShape) {
        let shape = ChordShape(root: Music.pitchClass(named: root)!, quality: q, frets: frets)
        return (shape.name, shape)
    }

    /// Keyed by display name ("E5", "Am", "G").
    public static let library: [String: ChordShape] = Dictionary(uniqueKeysWithValues: [
        // Power chords: open, then movable shapes rooted on string 6 or 5.
        c("E", .power, [0, 2, 2, nil, nil, nil]),
        c("A", .power, [nil, 0, 2, 2, nil, nil]),
        c("D", .power, [nil, nil, 0, 2, 3, nil]),
        c("F", .power, [1, 3, 3, nil, nil, nil]),
        c("G", .power, [3, 5, 5, nil, nil, nil]),
        c("C", .power, [nil, 3, 5, 5, nil, nil]),
        c("B", .power, [nil, 2, 4, 4, nil, nil]),
        // Open chords.
        c("E", .minor, [0, 2, 2, 0, 0, 0]),
        c("A", .minor, [nil, 0, 2, 2, 1, 0]),
        c("D", .minor, [nil, nil, 0, 2, 3, 1]),
        c("E", .major, [0, 2, 2, 1, 0, 0]),
        c("A", .major, [nil, 0, 2, 2, 2, 0]),
        c("D", .major, [nil, nil, 0, 2, 3, 2]),
        c("G", .major, [3, 2, 0, 0, 0, 3]),
        c("C", .major, [nil, 3, 2, 0, 1, 0]),
    ])
}
