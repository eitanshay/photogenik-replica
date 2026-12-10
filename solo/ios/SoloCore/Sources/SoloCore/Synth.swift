import Foundation

/// Small offline synthesizer: plucked strings (Karplus-Strong, with bends, vibrato and legato), a click,
/// and a bass-and-drums backing. Used to play lessons back ("hear it first"), for the backing band,
/// and by the tests to drive the detectors with realistic guitar-like audio.
public struct Synth {
    public let sampleRate: Double
    private var seed: UInt64

    public init(sampleRate: Double, seed: UInt64 = 0x5EED) {
        self.sampleRate = sampleRate
        self.seed = seed
    }

    private mutating func noise() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(Int64(bitPattern: seed >> 11) % 2_000_000) / 1_000_000 - 1
    }

    /// Pitch path for one note: fractional MIDI as a function of seconds since the note started.
    public typealias PitchPath = (Double) -> Double

    /// Mix one plucked note into `out` starting at sample `at`.
    public mutating func pluck(into out: inout [Float], at: Int, duration: Double, gain: Float = 0.5,
                               brightness: Float = 0.5, pitch: PitchPath) {
        let maxDelay = Int(sampleRate / 50) + 4
        var line = [Float](repeating: 0, count: maxDelay)
        let d0 = sampleRate / Music.frequency(midi: pitch(0))
        // Excite with filtered noise of one period.
        var prev: Float = 0
        for i in 0..<min(maxDelay, Int(d0)) {
            let n = noise()
            prev = prev + brightness * (n - prev)
            line[i] = prev
        }
        var write = Int(d0 + 0.5) % maxDelay
        let total = Int(duration * sampleRate)
        let decay: Float = 0.9965
        for i in 0..<total {
            let idx = at + i
            guard idx < out.count else { break }
            let t = Double(i) / sampleRate
            let delay = sampleRate / Music.frequency(midi: pitch(t))
            // The two-point average adds half a sample of delay; compensate so the pitch is exact.
            var readPos = Double(write) - (delay + 0.5)
            while readPos < 0 { readPos += Double(maxDelay) }
            let i0 = Int(readPos) % maxDelay, i1 = (i0 + 1) % maxDelay, i2 = (i0 + 2) % maxDelay
            let frac = Float(readPos - floor(readPos))
            let a = line[i0] + frac * (line[i1] - line[i0])
            let b = line[i1] + frac * (line[i2] - line[i1])
            let y = decay * 0.5 * (a + b)
            line[write] = y
            write = (write + 1) % maxDelay
            // Short fade at the end so notes stop cleanly.
            let fadeStart = total - Int(0.01 * sampleRate)
            let fade: Float = i > fadeStart ? Float(total - i) / Float(max(1, total - fadeStart)) : 1
            out[idx] += y * gain * fade
        }
    }

    /// Render tab notes (one exercise pass, or expanded loops). Legato notes continue the previous string.
    public mutating func render(notes: [TabNote], bpm: Double, tuning: Tuning = .standard, gain: Float = 0.5,
                                lead: Double = 0, tail: Double = 0.6, timingJitterMs: Double = 0) -> [Float] {
        let beatSec = 60 / bpm
        let end = (notes.map { $0.beat + $0.length }.max() ?? 0) * beatSec + lead + tail
        var out = [Float](repeating: 0, count: Int(end * sampleRate))
        // Group legato chains into one excitation with a stepped pitch path.
        var i = 0
        while i < notes.count {
            var chain = [notes[i]]
            var j = i + 1
            while j < notes.count && notes[j].isLegato && notes[j].string == notes[i].string { chain.append(notes[j]); j += 1 }
            let first = chain[0]
            let t0 = lead + first.beat * beatSec + (timingJitterMs == 0 ? 0 : Double(noise()) * timingJitterMs / 1000)
            let last = chain.last!
            var dur = (last.beat + last.length - first.beat) * beatSec + 0.05
            // Picking a string again stops what it was playing, like a real string.
            if let next = notes[j...].first(where: { $0.string == first.string && !$0.isLegato }) {
                dur = min(dur, (next.beat - first.beat) * beatSec + 0.008)
            }
            let steps = chain.map { (offset: ($0.beat - first.beat) * beatSec, note: $0) }
            let path: PitchPath = { t in
                var current = steps[0]
                for s in steps where t >= s.offset { current = s }
                let n = current.note
                let base = Double(n.midi(tuning))
                let local = t - current.offset
                let len = n.length * beatSec
                switch n.technique {
                case .bend(let semis, let release):
                    let rise = min(1, max(0, (local - 0.05) / 0.12))
                    var amount = rise * Double(semis)
                    if release, local > len * 0.6 { amount *= max(0, 1 - (local - len * 0.6) / 0.12) }
                    return base + amount
                case .vibrato:
                    return base + (local > 0.12 ? 0.3 * sin(2 * .pi * 5.5 * local) : 0)
                default:
                    return base
                }
            }
            pluck(into: &out, at: Int(t0 * sampleRate), duration: dur, gain: gain, pitch: path)
            i = j
        }
        return out
    }

    /// A strummed chord: strings struck low to high a few milliseconds apart.
    public mutating func strum(into out: inout [Float], at: Int, chord: ChordShape, duration: Double,
                               tuning: Tuning = .standard, gain: Float = 0.22) {
        for (k, m) in chord.midiNotes(tuning: tuning).enumerated() {
            let offset = Int(Double(k) * 0.012 * sampleRate)
            pluck(into: &out, at: at + offset, duration: duration, gain: gain, brightness: 0.6) { _ in Double(m) }
        }
    }

    public mutating func render(chords: [ChordHit], bpm: Double, tuning: Tuning = .standard, lead: Double = 0) -> [Float] {
        let beatSec = 60 / bpm
        let end = (chords.map { $0.beat + $0.length }.max() ?? 0) * beatSec + lead + 0.6
        var out = [Float](repeating: 0, count: Int(end * sampleRate))
        for h in chords {
            guard let shape = h.shape else { continue }
            strum(into: &out, at: Int((lead + h.beat * beatSec) * sampleRate), chord: shape, duration: h.length * beatSec + 0.1, tuning: tuning)
        }
        return out
    }

    // MARK: Click and backing

    public func click(into out: inout [Float], at: Int, accent: Bool, gain: Float = 0.35) {
        // High enough to sit above the pitch detector's range and the onset band.
        let f = accent ? 4200.0 : 3500.0
        let n = Int(0.03 * sampleRate)
        for i in 0..<n where at + i < out.count && at + i >= 0 {
            let t = Double(i) / sampleRate
            out[at + i] += gain * Float(sin(2 * .pi * f * t) * exp(-t * 160))
        }
    }

    private func kick(into out: inout [Float], at: Int, gain: Float = 0.6) {
        let n = Int(0.18 * sampleRate)
        var phase = 0.0
        for i in 0..<n where at + i < out.count {
            let t = Double(i) / sampleRate
            phase += 2 * .pi * (45 + 90 * exp(-t * 30)) / sampleRate
            out[at + i] += gain * Float(sin(phase) * exp(-t * 18))
        }
    }

    private mutating func hat(into out: inout [Float], at: Int, gain: Float = 0.08) {
        let n = Int(0.04 * sampleRate)
        var prev: Float = 0
        for i in 0..<n where at + i < out.count {
            let x = noise()
            let hp = x - prev
            prev = x
            out[at + i] += gain * hp * Float(exp(-Double(i) / sampleRate * 90))
        }
    }

    private mutating func snare(into out: inout [Float], at: Int, gain: Float = 0.18) {
        let n = Int(0.12 * sampleRate)
        for i in 0..<n where at + i < out.count {
            let t = Double(i) / sampleRate
            out[at + i] += gain * (noise() * Float(exp(-t * 28)) + 0.5 * Float(sin(2 * .pi * 190 * t) * exp(-t * 35)))
        }
    }

    public struct TrackOptions: Equatable, Sendable {
        public var countInBeats: Int = 4
        public var click: Bool = true
        /// Shuffle feel for the backing (swung eighths).
        public var shuffle: Bool = false
        public var guitar: Bool = false
        public var guitarGain: Float = 0.45
        public init(countInBeats: Int = 4, click: Bool = true, shuffle: Bool = false, guitar: Bool = false) {
            self.countInBeats = countInBeats
            self.click = click
            self.shuffle = shuffle
            self.guitar = guitar
        }
    }

    /// The full practice track: count-in, click, optional bass+drums backing, optional demo guitar.
    /// Beat 0 of the exercise lands at `countInBeats * 60 / bpm` seconds.
    public mutating func practiceTrack(_ e: Exercise, bpm: Double, options: TrackOptions = TrackOptions(),
                                       tuning: Tuning = .standard) -> [Float] {
        let beatSec = 60 / bpm
        let lead = Double(options.countInBeats) * beatSec
        let beats = Double(e.loops) * e.beatsPerLoop
        var out = [Float](repeating: 0, count: Int((lead + beats * beatSec + 1.2) * sampleRate))
        let totalBeats = options.countInBeats + Int(beats.rounded(.up))
        for b in 0..<totalBeats {
            let at = Int(Double(b) * beatSec * sampleRate)
            let inCount = b < options.countInBeats
            if options.click || inCount {
                let beatInBar = inCount ? b : (b - options.countInBeats) % e.beatsPerBar
                click(into: &out, at: at, accent: beatInBar == 0, gain: inCount ? 0.45 : 0.3)
            }
        }
        if let bars = e.backing, !bars.isEmpty {
            let totalBars = Int((beats / Double(e.beatsPerBar)).rounded(.up))
            for bar in 0..<totalBars {
                guard let shape = ChordShape.named(bars[bar % bars.count]) else { continue }
                let bass = 28 + ((shape.root - 4 + 12) % 12) // root around E1..D#2
                for beat in 0..<e.beatsPerBar {
                    let t = lead + Double(bar * e.beatsPerBar + beat) * beatSec
                    let at = Int(t * sampleRate)
                    if beat % 2 == 0 { kick(into: &out, at: at) } else { snare(into: &out, at: at) }
                    hat(into: &out, at: at)
                    let off = options.shuffle ? beatSec * 2 / 3 : beatSec / 2
                    hat(into: &out, at: Int((t + off) * sampleRate), gain: 0.05)
                    // Walking root-fifth-sixth bass, the classic shuffle shape.
                    let pattern = [0, 7, 9, 7]
                    let m = bass + pattern[beat % pattern.count]
                    pluck(into: &out, at: at, duration: beatSec * 0.9, gain: 0.35, brightness: 0.25) { _ in Double(m) }
                }
            }
        }
        if options.guitar {
            switch e.content {
            case .notes:
                let g = render(notes: e.expandedNotes(), bpm: bpm, tuning: tuning, gain: options.guitarGain, lead: lead)
                for i in 0..<min(g.count, out.count) { out[i] += g[i] }
            case .chords:
                let g = render(chords: e.expandedChords(), bpm: bpm, tuning: tuning, lead: lead)
                for i in 0..<min(g.count, out.count) { out[i] += g[i] }
            default: break
            }
        }
        // Soft clip.
        for i in out.indices { out[i] = tanh(out[i]) }
        return out
    }
}
