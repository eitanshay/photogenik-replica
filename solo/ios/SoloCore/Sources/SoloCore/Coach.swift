import Foundation

/// The teacher's read on one attempt: what happened, what to fix first, and what to do next.
public struct Feedback: Equatable, Sendable {
    public enum Next: Equatable, Sendable {
        case repeatSame
        case slower(Double)
        case faster(Double)
        case moveOn
    }

    public var headline: String
    /// Most important first. Two or three at most: a teacher fixes one thing at a time.
    public var tips: [String]
    public var next: Next
    public var nextBpm: Double
}

public enum Coach {
    /// Tempo rules: drop 10 when it falls apart, add 5 when it's clean, hold otherwise.
    public static func nextBpm(_ r: ScoreReport, exercise: Exercise) -> Double {
        let floor = max(40, (exercise.bpm * 0.6).rounded())
        if r.score < 60 { return max(floor, r.bpm - 10) }
        if r.score >= 90 && r.bpm < exercise.targetBpm { return min(exercise.targetBpm, r.bpm + 5) }
        return r.bpm
    }

    public static func feedback(for r: ScoreReport, exercise: Exercise, tuning: Tuning = .standard) -> Feedback {
        var tips: [String] = []
        let bpm = nextBpm(r, exercise: exercise)

        if let im = r.improv { return improvFeedback(r, im, exercise: exercise, bpm: bpm) }

        // 1. Is anything getting through at all?
        let played = r.notes.filter { $0.playedMidi != nil }.count + r.chords.filter { $0.offsetMs != nil }.count
        let total = r.notes.count + r.chords.count
        if total > 0 && played == 0 {
            return Feedback(headline: "I didn't hear you.",
                            tips: ["Check the input meter on the play screen moves when you pick a string. With the phone's mic, put it near the amp; with an interface, turn up the input gain.",
                                   "Start after the count-in: the first note lands on the fifth click."],
                            next: .repeatSame, nextBpm: r.bpm)
        }

        // 2. Wrong notes, with the most common confusion named.
        let wrong = r.notes.filter { $0.playedMidi != nil && !$0.correctPitch }
        if !wrong.isEmpty && Double(wrong.count) >= Double(r.notes.count) * 0.12 {
            var diffs: [Int: Int] = [:]
            for w in wrong { diffs[w.playedMidi! - w.expected.midi(tuning), default: 0] += 1 }
            if let (d, _) = diffs.max(by: { $0.value < $1.value }) {
                if abs(d) == 1 || abs(d) == 2 {
                    tips.append("You're often \(abs(d)) fret\(abs(d) > 1 ? "s" : "") \(d > 0 ? "too high" : "too low"). Count frets from the dots on the neck (3, 5, 7, 9, double dot at 12).")
                } else if abs(d) == 5 || abs(d) == 4 {
                    tips.append("Some notes came out on the neighbouring string. Keep your eyes on which string the tab line names: the top line is the thin high e.")
                } else if abs(d) == 12 {
                    tips.append("Right note, wrong octave. Check the string number in the tab.")
                } else {
                    tips.append("Several wrong notes. Slow down and say each fret number out loud as you play it.")
                }
            }
        }

        // 3. Missed notes (nothing heard where a note was due).
        let missed = r.notes.filter { $0.playedMidi == nil }.count
        if r.notes.count > 0 && Double(missed) >= Double(r.notes.count) * 0.2 {
            tips.append("About \(Int((Double(missed) / Double(r.notes.count) * 100).rounded()))% of the notes didn't sound. Press with the fingertip right behind the fret wire, and let each note ring until the next one.")
        }
        let chordMisses = r.chords.filter { $0.offsetMs != nil && !$0.recognized }
        if !chordMisses.isEmpty, let worst = Dictionary(grouping: chordMisses, by: { $0.hit.chord }).max(by: { $0.value.count < $1.value.count }) {
            tips.append("\(worst.key) isn't ringing clearly. Strum it slowly one string at a time and find the dead or buzzing string; usually a finger is leaning on the string below it.")
        }

        // 4. Time.
        if let mean = r.meanOffsetMs, let sd = r.sdOffsetMs {
            if mean < -35 { tips.append(String(format: "You're rushing, about %.0f ms ahead of the click. Feel the click land, then play.", -mean)) }
            else if mean > 35 { tips.append(String(format: "You're behind the click by about %.0f ms. Look one note ahead in the tab so your fingers are already there.", mean)) }
            else if sd > 50 { tips.append("Your timing wanders. Tap your foot and count out loud: \"one and two and\".") }
        }

        // 5. Intonation and technique.
        if let c = r.meanCents, c > 15 {
            tips.append(String(format: "Notes are sharp on average (%.0f cents). You're squeezing too hard; press only as hard as it takes to stop buzzing.", c))
        }
        let bends = r.notes.compactMap(\.bendCents)
        if bends.count >= 2 {
            let avg = bends.reduce(0, +) / Double(bends.count)
            if avg < -30 { tips.append(String(format: "Bends fall short by about %.0f cents. Push further, with two fingers behind the bending finger, and turn the wrist like a door handle.", -avg)) }
            else if avg > 35 { tips.append("Bends overshoot. Play the target fret first, hum it, then bend until it matches.") }
        }
        let vib = r.notes.filter { if case .vibrato = $0.expected.technique { return true } else { return false } }
        if let v = vib.first(where: { !$0.technique.isGood }), case .needsWork(let why) = v.technique {
            tips.append("Vibrato: \(why). Aim for a slow, even, small bend-and-release, about five wobbles a second.")
        }
        if r.notes.contains(where: { $0.technique == .needsWork("picked instead of legato") }) {
            tips.append("On hammer-ons, pull-offs and slides only the first note is picked. Hammer with the fingertip like a little hammer; pull off by flicking the string slightly downward.")
        }
        if r.extraNotes >= 3 {
            tips.append("I'm hearing extra notes. Mute strings you're not playing: the side of the picking hand on the low strings, a relaxed fretting finger on the high ones.")
        }

        let headline: String
        let next: Feedback.Next
        switch r.stars {
        case 3:
            headline = "That's it. Clean and in time at \(Int(r.bpm)) bpm."
            next = .moveOn
        case 2:
            headline = r.bpm < exercise.targetBpm ? "Solid. Let's push the tempo." : "Close. One more clean pass for three stars."
            next = bpm > r.bpm ? .faster(bpm) : .repeatSame
        case 1:
            headline = "Getting there. Fix the first thing below and go again."
            next = .repeatSame
        default:
            headline = bpm < r.bpm ? "Let's slow it down. Speed comes from playing it right slowly." : "Not yet. Go again, slower in your head."
            next = bpm < r.bpm ? .slower(bpm) : .repeatSame
        }
        if tips.isEmpty && r.stars < 3 {
            tips.append(r.bpm < exercise.targetBpm ? "Nothing wrong to fix: it's tempo now. \(Int(exercise.targetBpm)) bpm is the target." : "Keep it relaxed. Tension, not speed, is what makes notes uneven.")
        }
        return Feedback(headline: headline, tips: Array(tips.prefix(3)), next: next, nextBpm: bpm)
    }

    private static func improvFeedback(_ r: ScoreReport, _ im: ImprovStats, exercise: Exercise, bpm: Double) -> Feedback {
        var tips: [String] = []
        if im.notes < 4 {
            return Feedback(headline: "Play more. Mistakes are free in a solo.",
                            tips: ["Start with three notes from the box and just repeat a rhythm. Simple beats silent."],
                            next: .repeatSame, nextBpm: r.bpm)
        }
        if im.inScale < 0.85 { tips.append("\(Int(((1 - im.inScale) * 100).rounded()))% of your notes were outside the scale. Stay inside the box shape on screen for now; outside notes are a later lesson.") }
        if im.bends + im.vibratos < 2 { tips.append("Add the voice: at least one bend and a vibrato on the last note of each phrase.") }
        if im.notesPerBar > 8 { tips.append("Lots of notes. Try playing half as many and leaving space; the best solos breathe.") }
        if im.phrases < 3 { tips.append("Break it into phrases: play for a bar, rest for a bar, like a conversation.") }
        if im.targetChances > 0 && im.targetHits * 2 < im.targetChances {
            tips.append("When the chord changes, land on its root. Over D that's any D in the box (string 5 fret 5, string 3 fret 7).")
        }
        if im.onGrid < 0.5 { tips.append("Your notes float off the beat. Lock the first note of each phrase to a click.") }
        let headline: String
        switch r.stars {
        case 3: headline = "That was a solo. Record it next time; you'll want to hear it."
        case 2: headline = "Real phrases in there. Tighten the one thing below."
        case 1: headline = "Good start. Make it sound like sentences, not scales."
        default: headline = "Keep going. Use the licks from the last unit as your words."
        }
        return Feedback(headline: headline, tips: Array(tips.prefix(3)), next: r.stars >= 3 ? .moveOn : .repeatSame, nextBpm: bpm)
    }
}

// MARK: - PracticeProgress

public struct Attempt: Codable, Equatable, Sendable {
    public var date: Date
    public var bpm: Double
    public var score: Double
    public var stars: Int
}

public struct ExerciseProgress: Codable, Equatable, Sendable {
    public var bestStars: Int = 0
    public var bestScore: Double = 0
    public var currentBpm: Double?
    public var history: [Attempt] = []
    public var lastPlayed: Date?

    public init() {}

    public mutating func record(_ r: ScoreReport, nextBpm: Double) {
        bestStars = max(bestStars, r.stars)
        bestScore = max(bestScore, r.score)
        currentBpm = nextBpm
        lastPlayed = r.date
        history.append(Attempt(date: r.date, bpm: r.bpm, score: r.score, stars: r.stars))
        if history.count > 40 { history.removeFirst(history.count - 40) }
    }
}

public struct PracticeProgress: Codable, Equatable, Sendable {
    public var exercises: [String: ExerciseProgress] = [:]
    public var practiceDays: [String] = []
    public var minutesByDay: [String: Double] = [:]
    public var tuningName: String = Tuning.standard.name
    public var latencyMs: Double = 0

    public init() {}

    public static func dayKey(_ d: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public func stars(_ id: String) -> Int { exercises[id]?.bestStars ?? 0 }

    public func lessonDone(_ l: Lesson) -> Bool { l.exercises.allSatisfy { stars($0.id) >= 1 } }
    public func lessonStars(_ l: Lesson) -> Int { l.exercises.map { stars($0.id) }.min() ?? 0 }

    /// A lesson opens when the one before it is done. The first lesson of each unit also needs the previous unit done.
    public func isUnlocked(_ lesson: Lesson, in curriculum: [CourseUnit]) -> Bool {
        let all = curriculum.flatMap(\.lessons)
        guard let i = all.firstIndex(where: { $0.id == lesson.id }) else { return false }
        return i == 0 || lessonDone(all[i - 1])
    }

    public func bpm(for e: Exercise) -> Double { exercises[e.id]?.currentBpm ?? e.bpm }

    public mutating func record(_ r: ScoreReport, exercise: Exercise, minutes: Double) {
        exercises[r.exerciseID, default: ExerciseProgress()].record(r, nextBpm: Coach.nextBpm(r, exercise: exercise))
        let day = PracticeProgress.dayKey(r.date)
        if practiceDays.last != day { practiceDays.append(day) }
        minutesByDay[day, default: 0] += minutes
    }

    /// Consecutive practice days ending today or yesterday.
    public func streak(today: Date = Date()) -> Int {
        let days = Set(practiceDays)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        var d = today
        if !days.contains(PracticeProgress.dayKey(d)) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(PracticeProgress.dayKey(d)) {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }
}

// MARK: - Today's plan

public struct PlanItem: Equatable, Sendable {
    public enum Kind: String, Sendable { case warmup = "Warm up", review = "Review", new = "New", jam = "Jam" }
    public var kind: Kind
    public var lessonID: String
    public var exercise: Exercise
    public var minutes: Int
    public var why: String
}

public enum Planner {
    /// About 20 minutes: warm up, fix the weakest thing, learn one new thing, then play for fun.
    public static func today(_ p: PracticeProgress, curriculum: [CourseUnit], now: Date = Date()) -> [PlanItem] {
        var plan: [PlanItem] = []
        let lessons = curriculum.flatMap(\.lessons)
        let unlocked = lessons.filter { p.isUnlocked($0, in: curriculum) }

        if let spider = lessons.first(where: { $0.id == "fretting-spider" }), p.lessonDone(lessons.first!) {
            plan.append(PlanItem(kind: .warmup, lessonID: spider.id, exercise: spider.exercises[0], minutes: 3,
                                 why: "Wakes up both hands. Every session starts here."))
        }
        // Review: a done exercise with the fewest stars, oldest first.
        let reviewable = unlocked.flatMap { l in l.exercises.filter { (1...2).contains(p.stars($0.id)) }.map { (l, $0) } }
        if let (l, e) = reviewable.min(by: { a, b in
            let pa = p.exercises[a.1.id], pb = p.exercises[b.1.id]
            if pa?.bestStars != pb?.bestStars { return (pa?.bestStars ?? 0) < (pb?.bestStars ?? 0) }
            return (pa?.lastPlayed ?? .distantPast) < (pb?.lastPlayed ?? .distantPast)
        }), e.id != plan.first?.exercise.id {
            plan.append(PlanItem(kind: .review, lessonID: l.id, exercise: e, minutes: 5,
                                 why: "\(p.stars(e.id)) star\(p.stars(e.id) == 1 ? "" : "s") so far. Get it to three."))
        }
        if let l = unlocked.first(where: { !p.lessonDone($0) }), let e = l.exercises.first(where: { p.stars($0.id) == 0 }) {
            plan.append(PlanItem(kind: .new, lessonID: l.id, exercise: e, minutes: 8, why: l.title))
        }
        if let l = unlocked.last(where: { l in l.exercises.contains { if case .improvise = $0.content { return true }; return false } }),
           let e = l.exercises.first(where: { if case .improvise = $0.content { return true }; return false }) {
            plan.append(PlanItem(kind: .jam, lessonID: l.id, exercise: e, minutes: 5, why: "Make some noise. This is why you're here."))
        }
        return plan
    }
}
