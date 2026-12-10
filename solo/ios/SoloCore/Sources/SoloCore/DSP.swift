import Foundation

// MARK: - FFT

/// In-place iterative radix-2 complex FFT. Portable (no Accelerate) so the same code runs in tests on Linux;
/// at the sizes used here (1024 to 4096) it is a small fraction of an iPhone core.
public final class FFT {
    public let size: Int
    private let log2n: Int
    private let cosTable: [Float]
    private let sinTable: [Float]
    private let bitrev: [Int]

    public init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "FFT size must be a power of two")
        self.size = size
        log2n = Int(log2(Double(size)))
        cosTable = (0..<size / 2).map { Float(cos(-2 * Double.pi * Double($0) / Double(size))) }
        sinTable = (0..<size / 2).map { Float(sin(-2 * Double.pi * Double($0) / Double(size))) }
        var br = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i, r = 0
            for _ in 0..<Int(log2(Double(size))) { r = (r << 1) | (x & 1); x >>= 1 }
            br[i] = r
        }
        bitrev = br
    }

    /// Forward transform (inverse = true for the unscaled inverse).
    public func transform(re: inout [Float], im: inout [Float], inverse: Bool = false) {
        let n = size
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                for i in 0..<n {
                    let j = bitrev[i]
                    if j > i { rp.swapAt(i, j); ip.swapAt(i, j) }
                }
                var len = 2
                while len <= n {
                    let half = len / 2
                    let step = n / len
                    var start = 0
                    while start < n {
                        var k = 0
                        for j in 0..<half {
                            let wr = cosTable[k]
                            let wi = inverse ? -sinTable[k] : sinTable[k]
                            let a = start + j, b = a + half
                            let tr = rp[b] * wr - ip[b] * wi
                            let ti = rp[b] * wi + ip[b] * wr
                            rp[b] = rp[a] - tr; ip[b] = ip[a] - ti
                            rp[a] += tr; ip[a] += ti
                            k += step
                        }
                        start += len
                    }
                    len <<= 1
                }
            }
        }
    }

    /// Magnitude spectrum (size/2 bins) of a real frame with a Hann window.
    public func magnitudes(_ frame: ArraySlice<Float>) -> [Float] {
        var re = [Float](repeating: 0, count: size)
        var im = [Float](repeating: 0, count: size)
        let count = min(frame.count, size)
        var i = 0
        for x in frame.prefix(count) {
            let w = 0.5 - 0.5 * cos(2 * Float.pi * Float(i) / Float(count - 1))
            re[i] = x * w
            i += 1
        }
        transform(re: &re, im: &im)
        return (0..<size / 2).map { (re[$0] * re[$0] + im[$0] * im[$0]).squareRoot() }
    }
}

// MARK: - Pitch (YIN)

public struct PitchEstimate: Equatable, Sendable {
    public var frequency: Double
    /// 0...1, 1 - the YIN aperiodicity at the chosen lag. Above ~0.85 is a clean single note.
    public var clarity: Double

    public var midi: Double { Music.midi(frequency: frequency) }
}

/// YIN fundamental-frequency estimator (de Cheveigné & Kawahara, 2002) with the difference function
/// computed through an FFT autocorrelation, so a 2048-sample window costs O(N log N) instead of O(N²).
public final class PitchDetector {
    public let sampleRate: Double
    public let windowSize: Int
    public var threshold: Float = 0.15
    public var minFrequency: Double = 60
    public var maxFrequency: Double = 1400
    private let fft: FFT

    public init(sampleRate: Double, windowSize: Int = 2048) {
        self.sampleRate = sampleRate
        self.windowSize = windowSize
        fft = FFT(size: windowSize * 2)
    }

    public func estimate(_ x: ArraySlice<Float>) -> PitchEstimate? {
        let n = min(x.count, windowSize)
        guard n >= 256 else { return nil }
        let w = n / 2
        let samples = Array(x.suffix(n))
        let tauMax = min(w - 1, Int(sampleRate / minFrequency))
        let tauMin = max(2, Int(sampleRate / maxFrequency))
        guard tauMax > tauMin + 2 else { return nil }

        // r(tau) = sum_{j<w} x[j] * x[j + tau], from FFT(a) * conj(FFT(b)) with a = x[0..w), b = x[0..n).
        let m = fft.size
        var ar = [Float](repeating: 0, count: m), ai = [Float](repeating: 0, count: m)
        var br = [Float](repeating: 0, count: m), bi = [Float](repeating: 0, count: m)
        for j in 0..<w { ar[j] = samples[j] }
        for j in 0..<n { br[j] = samples[j] }
        fft.transform(re: &ar, im: &ai)
        fft.transform(re: &br, im: &bi)
        var cr = [Float](repeating: 0, count: m), ci = [Float](repeating: 0, count: m)
        for k in 0..<m {
            // conj(A) * B gives sum_j a[j] b[j + tau]
            cr[k] = ar[k] * br[k] + ai[k] * bi[k]
            ci[k] = ar[k] * bi[k] - ai[k] * br[k]
        }
        fft.transform(re: &cr, im: &ci, inverse: true)
        let scale = 1 / Float(m)

        // Energy terms via prefix sums of squares.
        var prefix = [Float](repeating: 0, count: n + 1)
        for j in 0..<n { prefix[j + 1] = prefix[j] + samples[j] * samples[j] }
        let e0 = prefix[w]
        guard e0 > 1e-7 else { return nil }

        // Cumulative mean normalized difference d'(tau).
        var dPrime = [Float](repeating: 1, count: tauMax + 2)
        var running: Float = 0
        for tau in 1...(tauMax + 1) {
            let etau = prefix[tau + w] - prefix[tau]
            let d = max(0, e0 + etau - 2 * cr[tau] * scale)
            running += d
            dPrime[tau] = running > 0 ? d * Float(tau) / running : 1
        }

        // First dip below the threshold, then walk to its local minimum.
        var tau = tauMin
        var found = -1
        while tau <= tauMax {
            if dPrime[tau] < threshold {
                while tau + 1 <= tauMax && dPrime[tau + 1] < dPrime[tau] { tau += 1 }
                found = tau
                break
            }
            tau += 1
        }
        if found < 0 {
            // No confident dip: take the global minimum but report its (low) clarity.
            var best = tauMin
            for t in tauMin...tauMax where dPrime[t] < dPrime[best] { best = t }
            found = best
            if dPrime[best] > 0.45 { return nil }
        }

        // Parabolic interpolation around the minimum.
        var refined = Double(found)
        if found > 1 && found < tauMax {
            let s0 = Double(dPrime[found - 1]), s1 = Double(dPrime[found]), s2 = Double(dPrime[found + 1])
            let denom = s0 - 2 * s1 + s2
            if abs(denom) > 1e-12 { refined += 0.5 * (s0 - s2) / denom }
        }
        let f = sampleRate / refined
        guard f >= minFrequency * 0.97, f <= maxFrequency * 1.03 else { return nil }
        return PitchEstimate(frequency: f, clarity: Double(max(0, 1 - dPrime[found])))
    }
}

// MARK: - Chroma and chords

/// 12-bin pitch-class energy from a magnitude spectrum, 70 Hz to 2.5 kHz.
public struct ChromaAnalyzer {
    public let sampleRate: Double
    public let fft: FFT
    /// MIDI note each FFT bin belongs to (-1 outside 70 Hz...2 kHz).
    private let binNote: [Int]

    public init(sampleRate: Double, fftSize: Int = 8192) {
        self.sampleRate = sampleRate
        fft = FFT(size: fftSize)
        binNote = (0..<fftSize / 2).map { k in
            let f = Double(k) * sampleRate / Double(fftSize)
            guard f >= 70, f <= 2000 else { return -1 }
            return Int(Music.midi(frequency: f).rounded())
        }
    }

    public func chroma(_ frame: ArraySlice<Float>) -> [Double] {
        let mags = fft.magnitudes(frame)
        // Peak magnitude per semitone, so high notes (many FFT bins per semitone) don't outweigh low ones.
        var peak = [Double](repeating: 0, count: 128)
        for (k, m) in mags.enumerated() where binNote[k] >= 0 { peak[binNote[k]] = max(peak[binNote[k]], Double(m)) }
        var c = [Double](repeating: 0, count: 12)
        for (note, m) in peak.enumerated() where m > 0 {
            // Square-root compression keeps one loud string from drowning the others.
            c[note % 12] += m.squareRoot()
        }
        let norm = c.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return norm > 0 ? c.map { $0 / norm } : c
    }

    /// Chroma a plucked note produces, harmonics included (the 3rd harmonic is a fifth up, the 5th a major third).
    static let harmonicProfile: [(offset: Int, weight: Double)] = [(0, 1), (0, 0.7), (7, 0.5), (0, 0.4), (4, 0.25), (7, 0.2)]

    static func template(root: PitchClass, quality: ChordQuality) -> [Double] {
        var t = [Double](repeating: 0, count: 12)
        for (i, iv) in quality.intervals.enumerated() {
            let pc = (root + iv) % 12
            let w = i == 0 ? 1.3 : 1.0
            for h in harmonicProfile { t[(pc + h.offset) % 12] += w * h.weight }
        }
        let n = t.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return t.map { $0 / n }
    }

    private static let templates: [String: [Double]] = {
        var d: [String: [Double]] = [:]
        for r in 0..<12 { for q in ChordQuality.allCases { d["\(r)\(q.rawValue)"] = template(root: r, quality: q) } }
        return d
    }()

    /// Cosine similarity between a chroma vector and a chord's expected chroma.
    public static func similarity(_ chroma: [Double], root: PitchClass, quality: ChordQuality) -> Double {
        let t = templates["\(root)\(quality.rawValue)"]!
        return zip(chroma, t).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// Best-matching chord among all roots and qualities.
    public static func bestChord(_ chroma: [Double]) -> (root: PitchClass, quality: ChordQuality, score: Double) {
        var best = (root: 0, quality: ChordQuality.power, score: -1.0)
        for r in 0..<12 {
            for q in ChordQuality.allCases {
                // Power chords are a subset of triads; penalize them slightly so a full triad wins when present.
                let s = similarity(chroma, root: r, quality: q) - (q == .power ? 0.04 : 0)
                if s > best.score { best = (r, q, s) }
            }
        }
        return best
    }

    /// Does this chroma match the expected chord? A power chord accepts any triad on the same root
    /// (its notes are a subset); a triad must match its quality.
    public static func matches(_ chroma: [Double], expected: ChordShape) -> (ok: Bool, score: Double) {
        let s = similarity(chroma, root: expected.root, quality: expected.quality)
        let best = bestChord(chroma)
        let rootOK = best.root == expected.root
        let qualityOK = expected.quality == .power || best.quality == expected.quality || best.quality == .power
        // Relative minor / major share notes; also accept when the expected template is within 0.03 of the best.
        let closeEnough = s >= best.score - 0.03
        return ((rootOK && qualityOK) || closeEnough) && s > 0.62 ? (true, s) : (false, s)
    }
}
