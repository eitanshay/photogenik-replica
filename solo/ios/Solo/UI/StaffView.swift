import SwiftUI

/// Tab staff that scrolls past a fixed playhead. High e on top, as tab is written.
/// Notes turn green when heard right, red when wrong, grey-red when missed.
struct StaffView: View {
    let exercise: Exercise
    /// Current beat (negative before the start).
    let beat: Double
    let results: [NoteResult]
    let tuning: Tuning

    var body: some View {
        Canvas { ctx, size in
            draw(&ctx, size)
        }
        .background(RoundedRectangle(cornerRadius: ES.radiusXl, style: .continuous).fill(ES.paper))
        .clipShape(RoundedRectangle(cornerRadius: ES.radiusXl, style: .continuous))
        .accessibilityLabel("Tab for \(exercise.title)")
    }

    private var pxPerBeat: CGFloat {
        if case .notes(let n) = exercise.content, let minLen = n.map(\.length).min() {
            return minLen < 0.4 ? 120 : minLen < 0.9 ? 84 : 64
        }
        return 64
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let top: CGFloat = 44, bottom: CGFloat = 26
        let gap = (size.height - top - bottom) / 5
        let labelW: CGFloat = 26
        let head = labelW + (size.width - labelW) * 0.22
        let b = max(beat, -1.2)
        func x(_ beatPos: Double) -> CGFloat { head + CGFloat(beatPos - b) * pxPerBeat }
        func y(_ string: Int) -> CGFloat { top + CGFloat(string - 1) * gap }
        let total = Double(exercise.loops) * exercise.beatsPerLoop

        // Strings.
        for s in 1...6 {
            var p = Path()
            p.move(to: CGPoint(x: labelW, y: y(s)))
            p.addLine(to: CGPoint(x: size.width, y: y(s)))
            ctx.stroke(p, with: .color(ES.line), lineWidth: s >= 4 ? 1.4 : 1)
        }
        // Bar lines and beat numbers.
        var bar = 0.0
        while bar <= total + 0.01 {
            let bx = x(bar)
            if bx > labelW - 2 && bx < size.width + 2 {
                var p = Path()
                p.move(to: CGPoint(x: bx, y: y(1)))
                p.addLine(to: CGPoint(x: bx, y: y(6)))
                ctx.stroke(p, with: .color(ES.ink4), lineWidth: 1)
                let n = Int(bar / Double(exercise.beatsPerBar)) + 1
                if bar < total {
                    ctx.draw(Text("\(n)").font(ESFont.mono(9)).foregroundColor(ES.ink4), at: CGPoint(x: bx + 8, y: size.height - 12))
                }
            }
            bar += Double(exercise.beatsPerBar)
        }

        switch exercise.content {
        case .notes:
            let notes = exercise.expandedNotes()
            for (i, n) in notes.enumerated() {
                let nx = x(n.beat)
                guard nx > labelW - 30 && nx < size.width + 30 else { continue }
                let r = i < results.count ? results[i] : nil
                let fill: Color, ink: Color
                switch r {
                case .some(let res) where res.hit && (res.technique.isGood || !res.technique.applies):
                    fill = ES.ok; ink = .white
                case .some(let res) where res.hit:
                    fill = ES.warn; ink = .white
                case .some(let res) where res.playedMidi != nil:
                    fill = ES.error; ink = .white
                case .some:
                    fill = ES.badgeErrorBG; ink = ES.badgeErrorFG
                case .none:
                    fill = ES.paper; ink = ES.ink
                }
                // Sustain line.
                if n.length >= 1 {
                    var p = Path()
                    p.move(to: CGPoint(x: nx, y: y(n.string)))
                    p.addLine(to: CGPoint(x: x(n.beat + n.length) - 6, y: y(n.string)))
                    ctx.stroke(p, with: .color(ES.signal.opacity(0.35)), lineWidth: 3)
                }
                let label = "\(n.fret)"
                let w: CGFloat = label.count > 1 ? 26 : 20
                let rect = CGRect(x: nx - w / 2, y: y(n.string) - 10, width: w, height: 20)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(fill))
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(r == nil ? ES.ink : fill), lineWidth: 1.2)
                ctx.draw(Text(label).font(ESFont.mono(12, .bold)).foregroundColor(ink), at: CGPoint(x: nx, y: y(n.string)))
                let tech = n.technique.label
                if !tech.isEmpty {
                    ctx.draw(Text(tech).font(ESFont.mono(10, .bold)).foregroundColor(ES.signal),
                             at: CGPoint(x: nx - (n.isLegato ? pxPerBeat * CGFloat(n.length) / 2 : 0), y: y(n.string) - 18))
                }
                if let cents = r?.bendCents {
                    ctx.draw(Text(String(format: "%+.0f¢", cents)).font(ESFont.mono(9)).foregroundColor(abs(cents) <= 30 ? ES.ok : ES.error),
                             at: CGPoint(x: nx + 4, y: top - 30))
                }
            }
        case .chords:
            for h in exercise.expandedChords() {
                let hx = x(h.beat)
                guard hx > labelW - 60 && hx < size.width + 10 else { continue }
                let w = max(28, CGFloat(h.length) * pxPerBeat - 6)
                let rect = CGRect(x: hx, y: y(1), width: w, height: y(6) - y(1))
                let current = beat >= h.beat && beat < h.beat + h.length
                ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(current ? ES.signalSoft : ES.base.opacity(0.7)))
                ctx.draw(Text(h.chord).font(ESFont.sans(18, .semibold)).foregroundColor(ES.ink), at: CGPoint(x: hx + 8, y: y(3) + gap / 2), anchor: .leading)
                ctx.draw(Text("↓").font(ESFont.mono(14, .bold)).foregroundColor(ES.signal), at: CGPoint(x: hx + 4, y: top - 22))
            }
        case .improvise(let im):
            let barBeats = Double(exercise.beatsPerBar)
            for i in 0..<(im.bars.count * exercise.loops) {
                let bx = x(Double(i) * barBeats)
                guard bx > labelW - 300 && bx < size.width + 10 else { continue }
                let name = im.bars[i % im.bars.count]
                ctx.draw(Text(name.isEmpty ? "solo" : name).font(ESFont.sans(16, .semibold)).foregroundColor(ES.ink2),
                         at: CGPoint(x: bx + 10, y: top - 22), anchor: .leading)
            }
            ctx.draw(Text("Solo in \(Music.name(pitchClass: im.root)) \(im.scale.name)").font(ESFont.sans(15, .medium)).foregroundColor(ES.ink3),
                     at: CGPoint(x: (labelW + size.width) / 2, y: y(3) + gap / 2))
        default:
            break
        }

        // Playhead.
        var ph = Path()
        ph.move(to: CGPoint(x: head, y: top - 36))
        ph.addLine(to: CGPoint(x: head, y: y(6) + 12))
        ctx.stroke(ph, with: .color(ES.signal), lineWidth: 2)

        // String names over a solid column.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: labelW, height: size.height)), with: .color(ES.paper))
        for s in 1...6 {
            ctx.draw(Text(tuning.stringName(s)).font(ESFont.mono(12, .bold)).foregroundColor(ES.ink3), at: CGPoint(x: labelW / 2 + 2, y: y(s)))
        }
    }
}

// MARK: - Diagrams

struct DiagramView: View {
    let diagram: Diagram

    var body: some View {
        switch diagram {
        case .box(let root, let scale, let from, let to):
            VStack(alignment: .leading, spacing: 8) {
                MonoLabel("\(Music.name(pitchClass: root)) \(scale.name)")
                FretboardBox(root: root, scale: scale, from: from, to: to).frame(height: 170)
                HStack(spacing: 14) {
                    legend(ES.signal, "root (\(Music.name(pitchClass: root)))")
                    legend(ES.ink, "scale note")
                }
            }
        case .chords(let names):
            VStack(alignment: .leading, spacing: 8) {
                MonoLabel("Chord shapes")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(names, id: \.self) { n in
                            if let shape = ChordShape.named(n) { ChordChart(name: n, shape: shape).frame(width: 96, height: 150) }
                        }
                    }
                }
            }
        case .strings:
            VStack(alignment: .leading, spacing: 8) {
                MonoLabel("Thick to thin")
                HStack(spacing: 8) {
                    ForEach(Array(zip([6, 5, 4, 3, 2, 1], ["E", "A", "D", "G", "B", "e"])), id: \.0) { pair in
                        VStack(spacing: 2) {
                            Text(pair.1).font(ESFont.sans(22, .semibold)).foregroundStyle(ES.ink)
                            Text("\(pair.0)").font(ESFont.mono(11)).foregroundStyle(ES.ink3)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: ES.radiusSm).fill(ES.paper))
                    }
                }
            }
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 10, height: 10)
            Text(t).font(ESFont.mono(11)).foregroundStyle(ES.ink2)
        }
    }
}

/// A horizontal neck segment: high e on top, as in tab. Dots on every scale note in the fret range.
struct FretboardBox: View {
    let root: PitchClass
    let scale: Scale
    let from: Int
    let to: Int
    var tuning: Tuning = .standard

    var body: some View {
        Canvas { ctx, size in
            let startFret = from == 0 ? 1 : from
            let cols = max(1, to - startFret + 1)
            let left: CGFloat = from == 0 ? 44 : 26, top: CGFloat = 12, bottom: CGFloat = 26
            let w = (size.width - left - 8) / CGFloat(cols)
            let gap = (size.height - top - bottom) / 5
            func y(_ s: Int) -> CGFloat { top + CGFloat(s - 1) * gap }
            for s in 1...6 {
                var p = Path()
                p.move(to: CGPoint(x: left, y: y(s))); p.addLine(to: CGPoint(x: size.width - 8, y: y(s)))
                ctx.stroke(p, with: .color(ES.line), lineWidth: 1)
                ctx.draw(Text(tuning.stringName(s)).font(ESFont.mono(10, .bold)).foregroundColor(ES.ink3), at: CGPoint(x: 8, y: y(s)))
            }
            for i in 0...cols {
                var p = Path()
                let fx = left + CGFloat(i) * w
                p.move(to: CGPoint(x: fx, y: y(1))); p.addLine(to: CGPoint(x: fx, y: y(6)))
                let nut = i == 0 && from == 0
                ctx.stroke(p, with: .color(nut ? ES.ink : ES.ink4), lineWidth: nut ? 3 : 1)
            }
            for j in 0..<cols {
                ctx.draw(Text("\(startFret + j)").font(ESFont.mono(10)).foregroundColor(ES.ink3),
                         at: CGPoint(x: left + (CGFloat(j) + 0.5) * w, y: size.height - 10))
            }
            let pcs = scale.pitchClasses(root: root)
            for s in 1...6 {
                for fret in from...to {
                    let m = tuning.midi(string: s, fret: fret)
                    guard pcs.contains(Music.pitchClass(m)) else { continue }
                    let cx = fret == 0 ? left - 13 : left + (CGFloat(fret - startFret) + 0.5) * w
                    let isRoot = Music.pitchClass(m) == root
                    let r: CGFloat = 11
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: y(s) - r, width: 2 * r, height: 2 * r)), with: .color(isRoot ? ES.signal : ES.ink))
                    ctx.draw(Text(Music.name(pitchClass: Music.pitchClass(m), flats: true)).font(ESFont.mono(9, .bold))
                        .foregroundColor(isRoot ? ES.onSignal : ES.panel), at: CGPoint(x: cx, y: y(s)))
                }
            }
        }
    }
}

/// Classic vertical chord chart: low E on the left.
struct ChordChart: View {
    let name: String
    let shape: ChordShape

    var body: some View {
        VStack(spacing: 4) {
            Text(name).font(ESFont.sans(16, .semibold)).foregroundStyle(ES.ink)
            Canvas { ctx, size in
                let played = shape.frets.compactMap { $0 }.filter { $0 > 0 }
                let base = (played.max() ?? 0) > 4 ? (played.min() ?? 1) : 1
                let left: CGFloat = 12, top: CGFloat = 16
                let colW = (size.width - 2 * left) / 5
                let rowH = (size.height - top - 6) / 4
                for i in 0..<6 {
                    var p = Path()
                    p.move(to: CGPoint(x: left + CGFloat(i) * colW, y: top)); p.addLine(to: CGPoint(x: left + CGFloat(i) * colW, y: size.height - 6))
                    ctx.stroke(p, with: .color(ES.ink3), lineWidth: 1)
                }
                for r in 0...4 {
                    var p = Path()
                    p.move(to: CGPoint(x: left, y: top + CGFloat(r) * rowH)); p.addLine(to: CGPoint(x: size.width - left, y: top + CGFloat(r) * rowH))
                    ctx.stroke(p, with: .color(r == 0 && base == 1 ? ES.ink : ES.ink4), lineWidth: r == 0 && base == 1 ? 3 : 1)
                }
                if base > 1 {
                    ctx.draw(Text("\(base)fr").font(ESFont.mono(9)).foregroundColor(ES.ink3), at: CGPoint(x: size.width - 4, y: top + rowH / 2), anchor: .leading)
                }
                for (i, f) in shape.frets.enumerated() {
                    let cx = left + CGFloat(i) * colW
                    switch f {
                    case .none:
                        ctx.draw(Text("×").font(ESFont.mono(11, .bold)).foregroundColor(ES.ink3), at: CGPoint(x: cx, y: 6))
                    case .some(0):
                        ctx.stroke(Path(ellipseIn: CGRect(x: cx - 4, y: 2, width: 8, height: 8)), with: .color(ES.ink3), lineWidth: 1.2)
                    case .some(let fret):
                        let row = CGFloat(fret - base) + 0.5
                        let cy = top + row * rowH
                        let isRoot = Music.pitchClass(Tuning.standard.midi(string: 6 - i, fret: fret)) == shape.root
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - 7, y: cy - 7, width: 14, height: 14)), with: .color(isRoot ? ES.signal : ES.ink))
                    }
                }
            }
            Text(shape.chart).font(ESFont.mono(10)).foregroundStyle(ES.ink3)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: ES.radiusMd).fill(ES.paper))
    }
}
