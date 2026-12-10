import Foundation

/// One analysis hop (about 10 ms).
public struct Frame: Equatable, Sendable {
    public var time: Double
    /// Level in dBFS.
    public var level: Double
    public var pitch: PitchEstimate?
    public var flux: Double
    /// A pick attack started in this frame.
    public var onset: Bool
    /// The frame is above the noise gate.
    public var active: Bool
    /// Level rise over the previous few frames, in dB. Pick attacks jump; hammer-ons and slides barely move.
    public var rise: Double = 0
}

/// Streams audio in, frames out. Feed it whatever buffer sizes the audio hardware delivers.
public final class FrameAnalyzer {
    public let sampleRate: Double
    public let hop: Int
    public let window: Int
    public let pitch: PitchDetector
    public let chroma: ChromaAnalyzer
    private let fluxFFT: FFT

    /// Seconds added to every frame time (align to the host clock and subtract input latency).
    public var timeOffset: Double = 0
    /// Lowest level treated as playing. Rises with the measured room noise floor.
    public var gateDB: Double = -56
    /// Estimated room noise: a low percentile of the last few seconds of levels, capped so that
    /// continuous playing can never be mistaken for noise.
    public private(set) var noiseFloorDB: Double = -70
    private var levelHistory: [Double] = []
    private var framesSinceFloor = 0

    private var buffer: [Float] = []
    private let keep: Int
    private var processedSamples = 0
    private var samplesSinceHop = 0
    private var prevLogMags: [Float]?
    private var fluxHistory: [Double] = []
    private var lastOnsetTime = -1.0
    private var prevFlux = 0.0
    private var prevLevel = -120.0
    private var recentLevels: [Double] = []
    // Level is measured below ~2.5 kHz so the app's high-pitched click doesn't read as a pick attack.
    private var lowpass: Float = 0
    private var lowpassEnergy: Float = 0
    public var sampleCount: Int { processedSamples }

    public init(sampleRate: Double, hop: Int? = nil) {
        self.sampleRate = sampleRate
        self.hop = hop ?? (sampleRate > 30000 ? 512 : 256)
        window = sampleRate > 30000 ? 2048 : 1024
        pitch = PitchDetector(sampleRate: sampleRate, windowSize: window)
        chroma = ChromaAnalyzer(sampleRate: sampleRate, fftSize: sampleRate > 30000 ? 8192 : 4096)
        fluxFFT = FFT(size: 1024)
        keep = chroma.fft.size
        buffer.reserveCapacity(keep * 2)
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: true)
        processedSamples = 0
        samplesSinceHop = 0
        prevLogMags = nil
        lowpass = 0
        lowpassEnergy = 0
        fluxHistory.removeAll()
        lastOnsetTime = -1
        prevFlux = 0
        prevLevel = -120
        levelHistory.removeAll()
        recentLevels.removeAll()
    }

    /// Latest audio for chord analysis.
    public func chromaNow() -> [Double] {
        chroma.chroma(buffer.suffix(chroma.fft.size)[...])
    }

    public func process(_ samples: [Float]) -> [Frame] {
        var out: [Frame] = []
        for x in samples {
            lowpass += 0.28 * (x - lowpass)
            lowpassEnergy += lowpass * lowpass
            buffer.append(x)
            processedSamples += 1
            samplesSinceHop += 1
            if samplesSinceHop >= hop {
                samplesSinceHop = 0
                if buffer.count > keep { buffer.removeFirst(buffer.count - keep) }
                out.append(analyze())
            }
        }
        return out
    }

    private func analyze() -> Frame {
        let time = Double(processedSamples) / sampleRate + timeOffset
        let ms = lowpassEnergy / Float(hop)
        lowpassEnergy = 0
        let level = 10 * log10(Double(max(ms, 1e-12)))

        // Track the room's noise floor from the quietest frames of the last ~6 s.
        levelHistory.append(level)
        if levelHistory.count > Int(6 * sampleRate / Double(hop)) { levelHistory.removeFirst() }
        framesSinceFloor += 1
        if framesSinceFloor >= 25 {
            framesSinceFloor = 0
            let sorted = levelHistory.sorted()
            noiseFloorDB = min(-58, sorted[sorted.count / 20])
        }
        let gate = max(gateDB, noiseFloorDB + 10)
        let active = level > gate

        // Spectral flux on log-compressed magnitudes.
        let mags = fluxFFT.magnitudes(buffer.suffix(1024)[...])
        let logMags = mags.map { log1p(100 * $0) }
        var flux = 0.0
        if let prev = prevLogMags {
            for k in 2..<min(logMags.count, 54) { // up to ~2.5 kHz
                let d = logMags[k] - prev[k]
                if d > 0 { flux += Double(d) }
            }
        }
        prevLogMags = logMags
        fluxHistory.append(flux)
        if fluxHistory.count > 30 { fluxHistory.removeFirst() }
        let mean = fluxHistory.reduce(0, +) / Double(fluxHistory.count)
        let threshold = mean * 1.6 + 8

        var onset = false
        let refractory = time - lastOnsetTime > 0.06
        let levelJump = level - prevLevel > 6 && level > gate
        if refractory && level > gate - 3 && ((flux > threshold && flux > prevFlux * 1.15) || levelJump) {
            onset = true
            lastOnsetTime = time
        }
        let rise = level - (recentLevels.max() ?? -120)
        recentLevels.append(level)
        if recentLevels.count > 3 { recentLevels.removeFirst() }
        prevFlux = flux
        prevLevel = level

        var p: PitchEstimate? = nil
        if active { p = pitch.estimate(buffer.suffix(window)[...]) }
        return Frame(time: time, level: level, pitch: p, flux: flux, onset: onset, active: active, rise: rise)
    }
}

// MARK: - Notes

public enum Attack: String, Codable, Sendable { case picked, legato }

/// A detected note: pick attack (or legato change) to release.
public struct NoteEvent: Equatable, Codable, Sendable {
    public var start: Double
    public var end: Double
    /// Rounded MIDI of the note's settled starting pitch (before any bend).
    public var midi: Int
    /// Average cents offset from `midi` over the settled start (intonation).
    public var cents: Double
    public var attack: Attack
    /// Smoothed pitch over time: (seconds, fractional MIDI).
    public var contour: [ContourPoint]
    public var peakLevel: Double
    public var clarity: Double

    public var duration: Double { end - start }
    /// Highest sustained pitch (85th percentile, so one glitchy frame can't fake a bend).
    public var maxMidi: Double {
        let v = contour.map(\.midi).sorted()
        guard !v.isEmpty else { return Double(midi) }
        return v.count < 8 ? v[v.count - 1] : v[Int(Double(v.count - 1) * 0.85)]
    }
    public var lastMidi: Double { contour.last?.midi ?? Double(midi) }
}

public struct ContourPoint: Equatable, Codable, Sendable {
    public var t: Double
    public var midi: Double
}

/// Turns frames into notes: splits on pick attacks, on sudden pitch jumps (hammer-ons, pull-offs, slides)
/// and ends notes on release. Gradual pitch changes (bends, vibrato) stay inside one note's contour.
public final class NoteTracker {
    private struct Open {
        var start: Double
        var attack: Attack
        var points: [ContourPoint] = []
        var lastActive: Double
        var peak: Double
        var clarities: [Double] = []
    }

    private var open: Open?
    private var silentFrames = 0
    private var jumpCandidate: (start: Double, midi: Double, count: Int)?
    public private(set) var finished: [NoteEvent] = []
    /// The note being played right now, for live display.
    public var currentPitch: Double? { open?.points.last?.midi }

    public init() {}

    public func reset() {
        open = nil
        finished.removeAll()
        jumpCandidate = nil
        silentFrames = 0
    }

    /// Feed frames; returns notes that just finished.
    @discardableResult
    public func feed(_ frames: [Frame]) -> [NoteEvent] {
        var done: [NoteEvent] = []
        for f in frames { step(f, &done) }
        finished.append(contentsOf: done)
        return done
    }

    /// Close any note still sounding.
    @discardableResult
    public func flush(at time: Double) -> [NoteEvent] {
        var done: [NoteEvent] = []
        if let o = open, let n = close(o, end: time) { done.append(n) }
        open = nil
        finished.append(contentsOf: done)
        return done
    }

    private func step(_ f: Frame, _ done: inout [NoteEvent]) {
        if f.onset {
            // An attack while a note is sounding, with no jump in level, is the fretting hand (legato).
            let attack: Attack = (open != nil && silentFrames == 0 && f.rise < 2.5) ? .legato : .picked
            if let o = open, let n = close(o, end: f.time) { done.append(n) }
            open = Open(start: f.time, attack: attack, lastActive: f.time, peak: f.level)
            jumpCandidate = nil
            silentFrames = 0
        }
        guard var o = open else {
            // Some soft notes start without a detected onset: start on the first clear pitch.
            if f.active, let p = f.pitch, p.clarity > 0.85 {
                open = Open(start: f.time, attack: .picked, points: [ContourPoint(t: f.time, midi: p.midi)],
                            lastActive: f.time, peak: f.level, clarities: [p.clarity])
            }
            return
        }

        if f.active {
            silentFrames = 0
            o.lastActive = f.time
            o.peak = max(o.peak, f.level)
        } else {
            silentFrames += 1
        }
        // Release: a few silent frames, or decayed 35 dB below the peak.
        if silentFrames >= 4 || f.level < o.peak - 35 {
            if let n = close(o, end: o.lastActive) { done.append(n) }
            open = nil
            jumpCandidate = nil
            return
        }

        if let p = f.pitch, p.clarity > 0.7 {
            var m = p.midi
            // Fold octave errors back toward the running pitch.
            if let last = o.points.last?.midi {
                if abs(m - 12 - last) < 0.6 { m -= 12 } else if abs(m + 12 - last) < 0.6 { m += 12 }
            }
            let last = o.points.last?.midi
            if let last, abs(m - last) > 0.6 {
                // Sudden change: a legato note if it holds for three frames.
                if var j = jumpCandidate, abs(j.midi - m) < 0.5 {
                    j.count += 1
                    jumpCandidate = j
                    if j.count >= 3 {
                        // A pick attack whose first frames still carried the previous string's pitch:
                        // keep the attack time, take the new pitch. Not a real legato note.
                        if o.attack == .picked && j.start - o.start < 0.08 && o.points.count <= 4 {
                            o.points = [ContourPoint(t: f.time, midi: m)]
                            o.clarities = [p.clarity]
                            jumpCandidate = nil
                            open = o
                            return
                        }
                        if let n = close(o, end: j.start) { done.append(n) }
                        var fresh = Open(start: j.start, attack: .legato, lastActive: f.time, peak: f.level)
                        fresh.points = [ContourPoint(t: f.time, midi: m)]
                        fresh.clarities = [p.clarity]
                        open = fresh
                        jumpCandidate = nil
                        return
                    }
                } else {
                    jumpCandidate = (f.time, m, 1)
                }
            } else {
                jumpCandidate = nil
                o.points.append(ContourPoint(t: f.time, midi: m))
                o.clarities.append(p.clarity)
            }
        }
        open = o
    }

    private func close(_ o: Open, end: Double) -> NoteEvent? {
        guard !o.points.isEmpty else { return nil }
        // Smooth with a 3-point median.
        var smooth: [ContourPoint] = []
        for i in o.points.indices {
            let lo = max(0, i - 1), hi = min(o.points.count - 1, i + 1)
            let v = o.points[lo...hi].map(\.midi).sorted()
            smooth.append(ContourPoint(t: o.points[i].t, midi: v[v.count / 2]))
        }
        // Settled starting pitch: median of the first few points after the attack transient.
        let settle = Array(smooth.dropFirst(smooth.count > 6 ? 1 : 0).prefix(4)).map(\.midi).sorted()
        let base = settle[settle.count / 2]
        let midi = Int(base.rounded())
        let cents = (base - Double(midi)) * 100
        let clarity = o.clarities.reduce(0, +) / Double(max(1, o.clarities.count))
        return NoteEvent(start: o.start, end: max(end, o.start + 0.01), midi: midi, cents: cents, attack: o.attack,
                         contour: smooth, peakLevel: o.peak, clarity: clarity)
    }
}
