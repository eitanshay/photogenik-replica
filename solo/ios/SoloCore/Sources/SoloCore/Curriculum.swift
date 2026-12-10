import Foundation

public struct Lesson: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String
    /// What the teacher says before you play. Short paragraphs, read (or spoken) one at a time.
    public var teach: [String]
    public var exercises: [Exercise]
    /// A visual for the lesson: a scale box, chord charts, or nothing.
    public var diagram: Diagram?
}

public enum Diagram: Equatable, Hashable, Sendable {
    case box(root: PitchClass, scale: Scale, fromFret: Int, toFret: Int)
    case chords([String])
    case strings
}

public struct CourseUnit: Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var number: Int
    public var title: String
    public var goal: String
    public var lessons: [Lesson]
}

// MARK: - Builders

private func notes(_ id: String, _ title: String, _ instruction: String, _ tab: String, step: Double = 1,
                   bpm: Double = 60, target: Double? = nil, loops: Int = 2, backing: [String]? = nil) -> Exercise {
    Exercise(id: id, title: title, instruction: instruction,
             content: .notes(try! Tab.parse(tab, step: step)), bpm: bpm, targetBpm: target, loops: loops, backing: backing)
}

private func chords(_ id: String, _ title: String, _ instruction: String, _ text: String, every: Double? = 1,
                    bpm: Double = 60, target: Double? = nil, loops: Int = 1, backing: [String]? = nil) -> Exercise {
    Exercise(id: id, title: title, instruction: instruction, content: .chords(ChordHit.parse(text, strumEvery: every)),
             bpm: bpm, targetBpm: target, loops: loops, backing: backing)
}

private func improv(_ id: String, _ title: String, _ instruction: String, root: String, scale: Scale, bars: [String],
                    targets: Bool = false, bpm: Double = 70, target: Double? = nil, loops: Int = 1, shuffleBacking: Bool = true) -> Exercise {
    Exercise(id: id, title: title, instruction: instruction,
             content: .improvise(Improv(root: Music.pitchClass(named: root)!, scale: scale, bars: bars, targetChordTones: targets)),
             bpm: bpm, targetBpm: target, loops: loops, backing: bars)
}

private func tabFor(_ positions: [(Int, Int)]) -> String { positions.map { "\($0.0).\($0.1)" }.joined(separator: " ") }

/// A minor pentatonic, position 1 (5th fret), low to high.
let boxOne: [(Int, Int)] = [(6, 5), (6, 8), (5, 5), (5, 7), (4, 5), (4, 7), (3, 5), (3, 7), (2, 5), (2, 8), (1, 5), (1, 8)]
/// A minor pentatonic, position 2 (7th-10th fret).
let boxTwo: [(Int, Int)] = [(6, 8), (6, 10), (5, 7), (5, 10), (4, 7), (4, 10), (3, 7), (3, 9), (2, 8), (2, 10), (1, 8), (1, 10)]
/// E minor pentatonic, open position.
let openEm: [(Int, Int)] = [(6, 0), (6, 3), (5, 0), (5, 2), (4, 0), (4, 2), (3, 0), (3, 2), (2, 0), (2, 3), (1, 0), (1, 3)]

private func bars(_ chordsPerBar: [String], _ patterns: [String: String]) -> String {
    chordsPerBar.map { patterns[$0]! }.joined(separator: " | ")
}

// MARK: - The course

public enum Curriculum {
    public static let units: [CourseUnit] = [
        CourseUnit(id: "u1", number: 1, title: "First sounds", goal: "Know the strings, tune up, read tab, pick in time.", lessons: [
            Lesson(id: "basics-strings", title: "The six strings", teach: [
                "Welcome. Before anything else: the strings are numbered 1 to 6. String 1 is the thinnest, closest to the floor. String 6 is the thick one, closest to your face.",
                "Their names, thick to thin, are E A D G B E. A way to remember it: Eddie Ate Dynamite, Good Bye Eddie. The thin one is written as a small e.",
                "Your first job is to pluck each one, open, without touching the neck. I'll listen and check each string.",
            ], exercises: [
                notes("strings-open", "Each open string", "Pick each open string, thick to thin, two clicks each.",
                      "6.0:2 5.0:2 4.0:2 3.0:2 2.0:2 1.0:2", bpm: 60, target: 80),
            ], diagram: .strings),
            Lesson(id: "basics-tune", title: "Tune up", teach: [
                "An out-of-tune guitar makes everything sound wrong, even when you play it right. You'll tune at the start of every session; it becomes a ten-second habit.",
                "Pluck one string and let it ring. If the needle is left of centre the string is flat: tighten it. Right of centre is sharp: loosen it. Small turns.",
                "Tip: always tune up to the note. If you're sharp, go below and come back up; the string holds its pitch better.",
            ], exercises: [
                Exercise(id: "tune-all", title: "Tune all six", instruction: "Tune each string until it turns green and stays green.", content: .tune),
            ]),
            Lesson(id: "basics-tab", title: "Reading tab", teach: [
                "You don't need to read music notation to play rock guitar. Almost every rock and blues player learns from tab.",
                "Tab has six lines, one per string. The top line is the thin high e; the bottom line is the thick low E. It looks upside down until you notice it's how you see the neck when you look down at the guitar on your lap.",
                "A number on a line tells you which fret to press on that string. 0 means open. Press just behind the metal fret wire, not on top of it.",
                "Use one finger per fret: fret 1 is your index finger, fret 3 your ring finger.",
            ], exercises: [
                notes("tab-first", "First frets", "High e string: open, fret 1, fret 3. Read it left to right.",
                      "1.0 1.1 1.3 1.1 | 1.0 1.3 1.1 1.0", bpm: 60, target: 80),
                notes("tab-two-strings", "Two strings", "Now the B string joins in.",
                      "2.0 2.1 2.3 2.1 | 1.0 1.1 1.3 -", bpm: 60, target: 80),
            ]),
            Lesson(id: "basics-picking", title: "Alternate picking", teach: [
                "Hold the pick between the side of your index finger and your thumb, with only a few millimetres showing.",
                "Alternate: down, up, down, up. The pick moves like a pendulum, from the wrist, not the elbow. This is the single habit that makes fast solos possible later.",
                "Two notes per click now. Count \"one and two and\": down on the number, up on the \"and\".",
            ], exercises: [
                notes("pick-low-e", "Down-up on the low E", "Eighth notes, down-up, on the open low E then the A.",
                      "6.0 6.0 6.0 6.0 6.0 6.0 6.0 6.0 | 5.0 5.0 5.0 5.0 5.0 5.0 5.0 5.0", step: 0.5, bpm: 60, target: 100),
            ]),
        ]),

        CourseUnit(id: "u2", number: 2, title: "The fretting hand", goal: "Four fingers, four frets, and the names of the notes.", lessons: [
            Lesson(id: "fretting-spider", title: "The spider", teach: [
                "This is the warm-up you'll do for years. One finger per fret, frets 1 to 4, on every string.",
                "Keep each finger down until you need it elsewhere, and keep your thumb behind the neck, roughly behind your middle finger.",
                "Slow and clean beats fast and messy. I'll raise the tempo when you're ready.",
            ], exercises: [
                notes("spider-up", "Spider, up", "Frets 1-2-3-4 on each string, low E to high e.",
                      (1...6).reversed().map { s in (1...4).map { "\(s).\($0)" }.joined(separator: " ") }.joined(separator: " | "),
                      step: 0.5, bpm: 50, target: 100, loops: 1),
                notes("spider-down", "Spider, down", "4-3-2-1 on each string, high e back to low E.",
                      (1...6).map { s in (1...4).reversed().map { "\(s).\($0)" }.joined(separator: " ") }.joined(separator: " | "),
                      step: 0.5, bpm: 50, target: 100, loops: 1),
            ]),
            Lesson(id: "fretting-notes", title: "Note names", teach: [
                "Notes are named with letters A to G, then it starts again. Between most neighbours there's a note in between, a sharp (#). Except between B and C, and between E and F: they're next door.",
                "Each fret is one step (a semitone). So on the low E: fret 1 is F, fret 3 is G, fret 5 is A, fret 7 is B, fret 8 is C, fret 10 is D, fret 12 is E again.",
                "Knowing where the notes live is how you'll find the key of any song. Find each note I ask for on the string shown.",
            ], exercises: [
                Exercise(id: "find-low-e", title: "Notes on the low E", instruction: "Play the note shown, on the low E string.",
                         content: .findNotes([4, 5, 7, 9, 11, 0, 2], string: 6)),
                Exercise(id: "find-a", title: "Notes on the A string", instruction: "Play the note shown, on the A string.",
                         content: .findNotes([9, 11, 0, 2, 4, 5, 7], string: 5)),
            ]),
        ]),

        CourseUnit(id: "u3", number: 3, title: "Power chords", goal: "Two- and three-note chords: the sound of rock.", lessons: [
            Lesson(id: "power-open", title: "E5 and A5", teach: [
                "A power chord is a root note plus the note five steps up. No major or minor, just weight. With distortion it's the whole sound of rock.",
                "E5: open low E, plus fret 2 on the A and D strings. A5: open A, plus fret 2 on the D and G strings. Only strike the strings in the shape.",
            ], exercises: [
                chords("power-e-a", "E5 to A5", "One strum per click, four of each.", "E5:4 A5:4 E5:4 A5:4", bpm: 60, target: 90),
            ], diagram: .chords(["E5", "A5"])),
            Lesson(id: "power-movable", title: "Moving shapes", teach: [
                "Here's the trick: the power chord shape works anywhere. Put your index finger on the low E string, ring finger two frets up on the A string, pinky on the D string at the same fret.",
                "Index on fret 3 of the low E is G5. Move the same shape to the A string at fret 3 and it's C5. You now know every power chord there is.",
            ], exercises: [
                chords("power-g-c-d", "G5, C5, D5", "Two clicks each, keep the shape locked as you move.", "G5:2 C5:2 D5:2 C5:2", bpm: 60, target: 90, loops: 2),
            ], diagram: .chords(["G5", "C5", "D5"])),
            Lesson(id: "power-chug", title: "Palm muting", teach: [
                "Rest the edge of your picking hand on the strings right where they meet the bridge. Strings still sound, but tight and percussive. That's the chug.",
                "Too far forward and the notes die; too far back and there's no mute. Find the spot.",
            ], exercises: [
                notes("chug-riff", "Chug riff", "Palm-muted low E, with G and A accents.", "6.0 6.0 6.3 6.0 6.0 6.5 6.0 6.3",
                      step: 0.5, bpm: 70, target: 120),
            ]),
            Lesson(id: "power-riff", title: "Your first riff", teach: [
                "Put it together. This one's yours: E5 held, then a quick G5 to A5, back home.",
            ], exercises: [
                chords("first-riff", "First riff", "Follow the chord names, one strum each.", "E5:2 G5:1 A5:1 E5:2 G5:1 E5:1",
                       every: nil, bpm: 70, target: 110, loops: 2),
            ], diagram: .chords(["E5", "G5", "A5"])),
        ]),

        CourseUnit(id: "u4", number: 4, title: "Time", goal: "Play with the click, not near it.", lessons: [
            Lesson(id: "rhythm-basics", title: "Quarters and eighths", teach: [
                "Great guitarists aren't the ones who play the most notes. They're the ones whose notes land exactly on time.",
                "I measure every note against the click in milliseconds. Under 30 ms off is tight. Over 60 and people hear it.",
            ], exercises: [
                notes("quarters", "Quarter notes", "One note per click on the open A. Land on it.", "5.0 5.0 5.0 5.0 | 5.0 5.0 5.0 5.0",
                      bpm: 70, target: 110),
                notes("eighths", "Eighth notes", "Two per click, down-up.", String(repeating: "6.0 ", count: 16), step: 0.5, bpm: 60, target: 110),
            ]),
            Lesson(id: "rhythm-rests", title: "Rests and shuffle", teach: [
                "Silence is part of the rhythm. Keep your picking hand moving through the rests, just miss the string.",
                "Then the shuffle: long-short, long-short, the heartbeat of the blues. Each click splits into three; play on the first and third.",
            ], exercises: [
                notes("rests", "Rests", "Play the notes, ghost the rests.", "6.0 - 6.0 6.0 - 6.0 6.0 - | 6.0 6.0 - 6.0 - 6.0 6.0 -",
                      step: 0.5, bpm: 60, target: 100),
                notes("shuffle", "Shuffle feel", "Long-short on the open A.", "5.0:2 5.0 5.0:2 5.0 5.0:2 5.0 5.0:2 5.0",
                      step: 1.0 / 3.0, bpm: 70, target: 110),
            ]),
        ]),

        CourseUnit(id: "u5", number: 5, title: "Open chords", goal: "The chords under every song you know.", lessons: [
            Lesson(id: "chords-em-g", title: "Em and G", teach: [
                "Em is the easiest chord on guitar: two fingers on fret 2 of the A and D strings, strum all six.",
                "G: ring finger on fret 3 of the low E, middle on fret 2 of the A, pinky on fret 3 of the high e. Arch your fingers so they don't touch the open strings.",
            ], exercises: [chords("em-g", "Em to G", "Four strums each.", "Em:4 G:4 Em:4 G:4", bpm: 60, target: 90)],
                   diagram: .chords(["Em", "G"])),
            Lesson(id: "chords-c-d", title: "C and D", teach: [
                "C skips the low E string. D skips both the low E and A. Aim your strum.",
            ], exercises: [chords("c-d", "C to D", "Four strums each.", "C:4 D:4 C:4 D:4", bpm: 60, target: 90)],
                   diagram: .chords(["C", "D"])),
            Lesson(id: "chords-am-e", title: "Am and E", teach: [
                "Same shape, different strings: E is Am moved up one string. Feel that and the change becomes one movement.",
            ], exercises: [chords("am-e", "Am to E", "Four strums each.", "Am:4 E:4 Am:4 E:4", bpm: 60, target: 90)],
                   diagram: .chords(["Am", "E"])),
            Lesson(id: "chords-changes", title: "Changing on time", teach: [
                "G, D, Em, C: these four chords play thousands of songs. The secret to changing on time: start moving on the last strum of the old chord, not after it.",
            ], exercises: [
                chords("gdec-slow", "Four chords", "Four strums each.", "G:4 D:4 Em:4 C:4", bpm: 60, target: 90, loops: 2),
                chords("gdec-fast", "Four chords, faster changes", "Two strums each.", "G:2 D:2 Em:2 C:2", bpm: 60, target: 90, loops: 2),
            ], diagram: .chords(["G", "D", "Em", "C"])),
        ]),

        CourseUnit(id: "u6", number: 6, title: "Riffs", goal: "Single-note riffs from the open E minor pentatonic.", lessons: [
            Lesson(id: "riffs-scale", title: "Your first scale", teach: [
                "A scale is a set of notes that sound good together. The minor pentatonic has five notes, and it's the scale behind most rock riffs and solos.",
                "In open position it's frets 0 and 3 on the E strings, 0 and 2 on the middle four (except the B: 0 and 3).",
            ], exercises: [
                notes("em-pent-updown", "E minor pentatonic", "Up and back down.",
                      tabFor(openEm) + " " + tabFor(openEm.reversed().dropFirst().map { $0 }) + " -", step: 0.5, bpm: 50, target: 100, loops: 1),
            ], diagram: .box(root: 4, scale: .minorPentatonic, fromFret: 0, toFret: 4)),
            Lesson(id: "riffs-one", title: "Riff one", teach: [
                "Riffs repeat. Learn one bar perfectly and the rest is the same bar.",
            ], exercises: [
                notes("riff-one", "Riff one", "Low and heavy.", "6.0 6.0 6.3 6.0 5.0 6.3 6.0 -", step: 0.5, bpm: 70, target: 110),
                notes("riff-two", "Riff two", "Down from the A string.", "5.2 5.0 6.3 6.0 | 5.2 5.0 6.3 5.0:2", step: 0.5, bpm: 70, target: 110),
            ], diagram: .box(root: 4, scale: .minorPentatonic, fromFret: 0, toFret: 4)),
        ]),

        CourseUnit(id: "u7", number: 7, title: "The box", goal: "A minor pentatonic, position 1: home base for soloing.", lessons: [
            Lesson(id: "box-shape", title: "The box shape", teach: [
                "This is the most important shape in rock guitar. Same scale as the open riffs, moved up to the 5th fret, in the key of A.",
                "Index finger plays everything on fret 5. Ring finger takes fret 7; pinky takes fret 8. Look at the box: it's two notes per string.",
                "Most famous rock and blues solos live in this box, or start here.",
            ], exercises: [
                notes("box-up", "Up the box", "One note per click.", tabFor(boxOne), bpm: 60, target: 100, loops: 1),
                notes("box-down", "Down the box", "And back down.", tabFor(boxOne.reversed()), bpm: 60, target: 100, loops: 1),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
            Lesson(id: "box-speed", title: "Box in eighths", teach: [
                "Same box, two notes per click, alternate picking the whole way. This builds the speed you'll use in licks.",
            ], exercises: [
                notes("box-eighths", "Up and down", "Eighth notes, down-up.", tabFor(boxOne) + " " + tabFor(boxOne.reversed().dropFirst().map { $0 }) + " -",
                      step: 0.5, bpm: 60, target: 110, loops: 1),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
            Lesson(id: "box-threes", title: "Groups of three", teach: [
                "Playing scales straight up and down sounds like a scale. Sequences sound like music: play three notes, step back, play the next three.",
            ], exercises: [
                notes("box-3s", "Threes", "Triplets: three notes per click.",
                      (0..<(boxOne.count - 2)).map { tabFor(Array(boxOne[$0..<($0 + 3)])) }.joined(separator: " "),
                      step: 1.0 / 3.0, bpm: 50, target: 90, loops: 1),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
            Lesson(id: "box-roots", title: "Find home", teach: [
                "The root, A, is home. A solo feels finished when it lands on an A. In the box there are three: low E fret 5, D string fret 7, high e fret 5.",
            ], exercises: [notes("box-root-notes", "The three A's", "Low to high, let each ring.", "6.5:2 4.7:2 1.5:2 -:2", bpm: 60, target: 90)],
                   diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
        ]),

        CourseUnit(id: "u8", number: 8, title: "Legato", goal: "Hammer-ons, pull-offs and slides: notes without the pick.", lessons: [
            Lesson(id: "legato-hp", title: "Hammer-ons and pull-offs", teach: [
                "Pick the first note, then slam a fingertip onto the higher fret: that's a hammer-on. The note should sound as loud as a picked one.",
                "A pull-off is the reverse: both fingers down, pick, then flick the top finger off the string, slightly downward, so it plucks the lower note.",
                "I can tell when you pick the second note instead. Only pick once.",
            ], exercises: [
                notes("hammers", "Hammer-ons", "Pick once, hammer once.", "3.5h7:2 4.5h7:2 2.5h8:2 1.5h8:2", bpm: 60, target: 100),
                notes("pulls", "Pull-offs", "Pick once, pull off.", "1.8p5:2 2.8p5:2 3.7p5:2 4.7p5:2", bpm: 60, target: 100),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
            Lesson(id: "legato-slides", title: "Slides", teach: [
                "Pick, then keep pressure and glide to the new fret. Pressure is everything: ease off and the note dies mid-slide.",
            ], exercises: [
                notes("slides", "Slides", "Up two frets and back.", "3.7/9:2 3.9/7:2 2.8/10:2 2.10/8:2", bpm: 60, target: 90),
                notes("legato-run", "Legato run", "Hammer up the box, pull down.", "4.5h7 3.5h7 2.5h8 1.5h8 | 1.8p5 2.8p5 3.7p5 4.7p5",
                      bpm: 60, target: 100),
            ]),
        ]),

        CourseUnit(id: "u9", number: 9, title: "Bends and vibrato", goal: "The voice of the electric guitar.", lessons: [
            Lesson(id: "bends-up", title: "Bending", teach: [
                "This is the sound you came for. Push the string up toward the ceiling and the note rises. A good bend lands exactly on a target pitch.",
                "Use three fingers: ring finger on the note, middle and index behind it, all pushing. The power comes from turning your wrist, like a door handle, not from the fingers.",
                "Start with a half bend: one fret's worth. I'll show you exactly how close you get, in cents. Under 30 cents off is in tune.",
            ], exercises: [
                notes("bend-half", "Half-step bends", "Fret 7 on the G string, bend up one fret.", "3.7b8:2 3.5:2 3.7b8:2 3.5:2", bpm: 60, target: 70),
                notes("bend-whole", "Whole-step bends", "Two frets' worth. Play fret 9 first to hear the target.", "3.9:2 3.7b9:2 2.10:2 2.8b10:2",
                      bpm: 60, target: 70),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 10)),
            Lesson(id: "bends-release", title: "Bend and release", teach: [
                "Bend up, hold, then let it back down slowly without letting go. The release is half the expression.",
            ], exercises: [
                notes("bend-rel", "Bend and release", "Up, hold, down.", "3.7b9r7:3 3.5 2.8b10r8:3 2.5", bpm: 60, target: 75),
            ]),
            Lesson(id: "bends-vibrato", title: "Vibrato", teach: [
                "Vibrato is a fast, small, even bend-and-release on a held note. It's a player's fingerprint: you can recognise great guitarists by their vibrato alone.",
                "Aim for about five wobbles a second and a quarter-step wide. I measure both.",
            ], exercises: [
                notes("vibrato", "Vibrato", "Hold each note four clicks with vibrato.", "1.5~:4 2.8~:4 1.8~:4 1.5~:4", bpm: 60, target: 60, loops: 1),
            ]),
        ]),

        CourseUnit(id: "u10", number: 10, title: "Licks", goal: "Vocabulary: short phrases you can drop into any solo.", lessons: [
            Lesson(id: "licks-1", title: "The opener and the cry", teach: [
                "A lick is a word. Solos are sentences made of licks. These are your first words, all in the A box, played over a band.",
            ], exercises: [
                notes("lick-opener", "The opener", "Descend, bend, land.", "1.8 1.5 2.8 2.5 3.7b9:2 3.5:2", step: 0.5, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
                notes("lick-cry", "The cry", "A big bend that sings, then fall to E.", "2.8b10:2 1.5 2.8 2.5:2 -:2", step: 0.5, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 10)),
            Lesson(id: "licks-2", title: "Run and land", teach: [
                "A fast legato climb, and a descent that lands on the root with vibrato. Landing is what makes a lick sound finished.",
            ], exercises: [
                notes("lick-run", "Legato climb", "Hammer up, vibrato on top.", "4.5h7 3.5h7 2.5h8 1.5h8 1.5~:4", step: 0.5, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
                notes("lick-land", "Land on the root", "Down the box to the low A.", "3.7 3.5 4.7 4.5 5.7 5.5 6.8 6.5~:9", step: 0.5, bpm: 60, target: 90, loops: 2, backing: ["A5"]),
            ]),
            Lesson(id: "licks-3", title: "Blue note and triplets", teach: [
                "The blue note: bend the D up a half step, between D and E. It's the most blues sound there is.",
                "Then a rolling triplet pattern. Repetition is a trick the greats use constantly: same three notes, again and again, building tension.",
            ], exercises: [
                notes("lick-blue", "Blue note", "Half bend, then home.", "3.5 3.7b8 3.5 4.7:2 -:3", step: 0.5, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
                notes("lick-triplets", "Triplet roll", "Three notes per click, then vibrato.", "2.8 2.5 3.7 2.8 2.5 3.7 2.8 2.5 3.7 1.5~:3",
                      step: 1.0 / 3.0, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
            ]),
            Lesson(id: "licks-4", title: "Climb out and jam", teach: [
                "Slide up out of the box to reach higher notes. Then your first free jam: an A groove, eight bars, use any of your licks.",
            ], exercises: [
                notes("lick-climb", "Climb out", "Slide from 8 to 10 on the high e.", "1.5 1.8/10:2 1.10~:5", step: 0.5, bpm: 60, target: 90, loops: 4, backing: ["A5"]),
                improv("jam-a", "Jam in A", "Eight bars over A. Use the licks, leave space between them.", root: "A", scale: .minorPentatonic,
                       bars: Array(repeating: "A5", count: 8), bpm: 70, target: 90),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 10)),
        ]),

        CourseUnit(id: "u11", number: 11, title: "The blues", goal: "The 12-bar form every rock solo grew out of.", lessons: [
            Lesson(id: "blues-form", title: "Twelve bars", teach: [
                "Twelve bars, three chords: four bars of A, two of D, two of A, then E, D, A, E. It repeats forever. Learn to feel where you are in it.",
                "First as power chords, two strums per bar, with the band.",
            ], exercises: [
                chords("twelve-bar", "12-bar in A", "Follow the chord on screen.", Improv.twelveBarA.map { "\($0):4" }.joined(separator: " "),
                       every: 2, bpm: 70, target: 100, backing: Improv.twelveBarA),
            ], diagram: .chords(["A5", "D5", "E5"])),
            Lesson(id: "blues-shuffle", title: "The shuffle riff", teach: [
                "The rhythm part every blues player knows: root and fifth, then root and sixth, rocking back and forth. It moves with the chord.",
            ], exercises: [
                notes("shuffle-riff", "Shuffle riff", "A, D and E versions follow the chords.",
                      bars(Improv.twelveBarA, ["A5": "5.0 4.2 5.0 4.2 5.0 4.4 5.0 4.4", "D5": "4.0 3.2 4.0 3.2 4.0 3.4 4.0 3.4",
                                               "E5": "6.0 5.2 6.0 5.2 6.0 5.4 6.0 5.4"]),
                      step: 0.5, bpm: 70, target: 100, loops: 1, backing: Improv.twelveBarA),
            ]),
            Lesson(id: "blues-solo", title: "Solo over the blues", teach: [
                "Now you take the lead. The A minor pentatonic box works over all three chords. Play phrases, leave gaps, end on A.",
                "Second pass: land on the chord's root each time the chord changes. A over A, D over D, E over E. That's the difference between noodling and soloing.",
            ], exercises: [
                improv("blues-free", "Free solo", "One time through the 12 bars.", root: "A", scale: .minorPentatonic, bars: Improv.twelveBarA, bpm: 70, target: 90),
                improv("blues-targets", "Hit the changes", "Land on the root at each chord change.", root: "A", scale: .minorPentatonic,
                       bars: Improv.twelveBarA, targets: true, bpm: 70, target: 90, loops: 2),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 5, toFret: 8)),
        ]),

        CourseUnit(id: "u12", number: 12, title: "Beyond the box", goal: "The blue note, position 2, and moving between them.", lessons: [
            Lesson(id: "shapes-blues", title: "The blues scale", teach: [
                "Add one note to the box, the flat five (E flat in A), and the minor pentatonic becomes the blues scale. Use it as a passing note, never a place to rest.",
            ], exercises: [
                notes("blues-scale", "A blues scale", "Up the box with the extra notes.", "6.5 6.8 5.5 5.6 5.7 4.5 4.7 3.5 3.7 3.8 2.5 2.8 1.5 1.8 - -",
                      step: 0.5, bpm: 60, target: 100, loops: 1),
            ], diagram: .box(root: 9, scale: .blues, fromFret: 5, toFret: 8)),
            Lesson(id: "shapes-box2", title: "Position 2", teach: [
                "The next box up the neck starts where box one's upper notes are. Same notes, new shape, more room to bend.",
            ], exercises: [
                notes("box-two", "Box two", "Up and down.", tabFor(boxTwo) + " " + tabFor(boxTwo.reversed().dropFirst().map { $0 }) + " -",
                      step: 0.5, bpm: 60, target: 100, loops: 1),
                notes("connect", "Connect them", "Slide from box one into box two.", "3.5 3.7/9 2.8 2.10 1.8 1.10~:2", step: 0.5, bpm: 60, target: 90, loops: 2),
            ], diagram: .box(root: 9, scale: .minorPentatonic, fromFret: 7, toFret: 10)),
            Lesson(id: "shapes-jam", title: "Blues jam, faster", teach: [
                "Everything so far, at a faster shuffle. Mix box one, the blue note and box two.",
            ], exercises: [
                improv("blues-jam-80", "12 bars, two boxes", "Use both positions.", root: "A", scale: .blues, bars: Improv.twelveBarA,
                       targets: true, bpm: 80, target: 100, loops: 2),
            ]),
        ]),

        CourseUnit(id: "u13", number: 13, title: "Your first solo", goal: "A complete 12-bar solo, played over the band.", lessons: [
            Lesson(id: "solo-a", title: "Bars 1 to 4", teach: [
                "This is the goal. A real 12-bar solo, written for you, using everything: bends, legato, vibrato, the box, landing on the changes.",
                "First four bars, over A: a statement, an answer, a big bend and a run up into the D chord.",
            ], exercises: [notes("solo-part-1", "Bars 1-4", "Statement and answer.", SoloPiece.part1, step: 0.5, bpm: 60, target: 80, backing: ["A5"])]),
            Lesson(id: "solo-b", title: "Bars 5 to 8", teach: [
                "Over the D chord, land on D with a bend and release. Back to A: hold the root and let it sing.",
            ], exercises: [notes("solo-part-2", "Bars 5-8", "Bend-release over D, home to A.", SoloPiece.part2, step: 0.5, bpm: 60, target: 80,
                                 backing: ["D5", "D5", "A5", "A5"])]),
            Lesson(id: "solo-c", title: "Bars 9 to 12", teach: [
                "The turnaround: E, D, A, E. Bend over E, climb out over A, end on a long E with vibrato so the band can start again.",
            ], exercises: [notes("solo-part-3", "Bars 9-12", "The ending.", SoloPiece.part3, step: 0.5, bpm: 60, target: 80,
                                 backing: ["E5", "D5", "A5", "E5"])]),
            Lesson(id: "solo-full", title: "The whole solo", teach: [
                "All twelve bars with the band. Start slow. When you play this at 90 bpm with three stars, you play guitar solos. Then go learn the ones you love.",
            ], exercises: [notes("solo-whole", "Full solo", "Twelve bars.", SoloPiece.full, step: 0.5, bpm: 65, target: 90, loops: 1,
                                 backing: Improv.twelveBarA)]),
        ]),
    ]

    public static var lessons: [Lesson] { units.flatMap(\.lessons) }
    public static var exercises: [Exercise] { lessons.flatMap(\.exercises) }

    public static func lesson(_ id: String) -> Lesson? { lessons.first { $0.id == id } }
    public static func unit(of lessonID: String) -> CourseUnit? { units.first { $0.lessons.contains { $0.id == lessonID } } }
}

/// The capstone: an original 12-bar solo in A over A A A A | D D A A | E D A E. Eighth-note steps, 8 per bar.
public enum SoloPiece {
    static let bars = [
        "3.7b9:3 3.5 3.7 4.7:3",          // 1 A: bend D to E, answer
        "-:4 2.5 3.7 3.5 4.7",            // 2 A: reply
        "2.8b10:3 2.5 1.8 1.5~:3",        // 3 A: the cry, land on A
        "-:2 4.5h7 3.5h7 2.5h8 2.5 3.5:2", // 4 A: run up toward D
        "3.7b9r7:4 3.5 4.7 3.7:2",        // 5 D: bend and release on D
        "4.7 3.5 3.7 2.5 3.7:4",          // 6 D: rest on D
        "1.5~:6 -:2",                     // 7 A: hold the root
        "2.8 2.5 3.7 3.5 4.7 4.5 5.7:2",  // 8 A: walk down to E
        "2.5:2 2.8b10:4 2.5:2",           // 9 E: bend over E
        "3.7:2 3.5 4.7 3.7b9:4",          // 10 D
        "1.5 1.8/10:3 1.10 1.8 1.5:2",    // 11 A: climb out, come home
        "2.5~:8",                         // 12 E: long E with vibrato
    ]
    public static var part1: String { bars[0..<4].joined(separator: " | ") }
    public static var part2: String { bars[4..<8].joined(separator: " | ") }
    public static var part3: String { bars[8..<12].joined(separator: " | ") }
    public static var full: String { bars.joined(separator: " | ") }
}
