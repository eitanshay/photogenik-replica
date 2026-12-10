import Foundation

/// A real song to listen to and jam over. solo can't ship the recordings or their tabs (both are licensed),
/// so each card says what the guitar part is built from, which lesson prepares you for it, opens the track
/// in Spotify, and offers a jam mode that grades your note choice in the song's key.
public struct SongCard: Identifiable, Equatable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var keyName: String
    public var jamRoot: PitchClass
    public var jamScale: Scale
    public var skills: [String]
    /// Finish this lesson first.
    public var afterLesson: String
    public var notes: String

    public var id: String { "\(artist)-\(title)" }

    /// Universal link: opens the Spotify app's search on the phone, or the web player.
    public var spotifyURL: URL {
        let q = "\(title) \(artist)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        return URL(string: "https://open.spotify.com/search/\(q)")!
    }

    /// A 16-bar jam in the song's key, graded on scale, phrasing and expression.
    public func jamExercise(bpm: Double = 90) -> Exercise {
        Exercise(id: "jam-\(id)", title: "Jam: \(title)", instruction: "Play the song in Spotify (headphones), solo over it in \(keyName).",
                 content: .improvise(Improv(root: jamRoot, scale: jamScale, bars: Array(repeating: "", count: 16))),
                 bpm: bpm, targetBpm: bpm, loops: 1, backing: nil)
    }
}

public enum Songs {
    private static func card(_ title: String, _ artist: String, key: String, root: String, scale: Scale,
                             skills: [String], after: String, _ notes: String) -> SongCard {
        SongCard(title: title, artist: artist, keyName: key, jamRoot: Music.pitchClass(named: root)!, jamScale: scale,
                 skills: skills, afterLesson: after, notes: notes)
    }

    /// Ordered roughly by when you can start on them.
    public static let library: [SongCard] = [
        card("Seven Nation Army", "The White Stripes", key: "E minor", root: "E", scale: .minorPentatonic,
             skills: ["single-note riff", "low strings"], after: "riffs-one",
             "One of the most famous riffs ever, and it's single notes on the low strings. Jack White plays it through an octave pedal so it sounds like a bass. Work it out by ear from the open E minor pentatonic."),
        card("Smoke on the Water", "Deep Purple", key: "G minor", root: "G", scale: .minorPentatonic,
             skills: ["two-note riff", "moving shapes"], after: "power-movable",
             "The riff is two-note chords (fourths) moving up and down the D and G strings. Use the power-chord habit of locking a shape and moving it."),
        card("Enter Sandman", "Metallica", key: "E minor", root: "E", scale: .minorPentatonic,
             skills: ["palm muting", "power chords"], after: "power-chug",
             "Palm-muted low E with notes on top, then big power chords. A real test of your muting."),
        card("Back in Black", "AC/DC", key: "E", root: "E", scale: .minorPentatonic,
             skills: ["power chords", "pentatonic fills", "rests"], after: "power-riff",
             "Chord hits with fast pentatonic fills in between. The silences matter as much as the notes. The solo lives in E minor pentatonic."),
        card("Wish You Were Here", "Pink Floyd", key: "G", root: "G", scale: .majorPentatonic,
             skills: ["open-position melody", "bends"], after: "riffs-scale",
             "The intro solo uses the same notes as your open E minor pentatonic, heard as G major. Simple, slow, perfect to learn by ear."),
        card("Sunshine of Your Love", "Cream", key: "D", root: "D", scale: .blues,
             skills: ["blues-scale riff"], after: "riffs-one",
             "A riff built on the D blues scale, including the blue note. Clapton's solo is a masterclass in pentatonic phrasing."),
        card("Pride and Joy", "Stevie Ray Vaughan", key: "E♭", root: "D#", scale: .blues,
             skills: ["shuffle", "12-bar blues"], after: "blues-shuffle",
             "A Texas shuffle played with E shapes, but SRV tuned down a half step, so the record sounds in E♭. To play along in standard tuning, jam in E♭ (box at the 11th fret) or pick the half-step-down tuning in the tuner."),
        card("Johnny B. Goode", "Chuck Berry", key: "B♭", root: "A#", scale: .blues,
             skills: ["double stops", "bends", "12-bar"], after: "bends-up",
             "Rock and roll's founding guitar intro: two-string bends and double stops over a fast 12-bar. Same box shape, at the 6th fret."),
        card("Stairway to Heaven", "Led Zeppelin", key: "A minor", root: "A", scale: .minorPentatonic,
             skills: ["the box", "bends", "repetition"], after: "licks-4",
             "The solo is built around your A minor pentatonic box at the 5th fret, with excursions higher up. Listen for repeated licks building intensity."),
        card("Comfortably Numb", "Pink Floyd", key: "B minor", root: "B", scale: .minorPentatonic,
             skills: ["slow bends", "vibrato", "phrasing"], after: "bends-vibrato",
             "Two of the most loved solos in rock, both in B minor. Not fast: every note is a perfectly pitched bend or a wide vibrato. Your bend meter is the tool here."),
        card("Hotel California", "Eagles", key: "B minor", root: "B", scale: .minorPentatonic,
             skills: ["position shifts", "melodic soloing"], after: "shapes-box2",
             "The outro is two guitars trading and harmonising over a B minor progression. It follows the chords note by note, which is your next step after pentatonics."),
        card("Sultans of Swing", "Dire Straits", key: "D minor", root: "D", scale: .minorPentatonic,
             skills: ["fast pentatonic runs", "clean tone"], after: "solo-full",
             "Knopfler plays with his fingers, no pick, and the final solo is a sprint. A long-term goal after your first solo."),
    ]
}

/// A song you add: its Spotify link plus the tab you're learning, in solo's tab language.
public struct UserSong: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var artist: String
    public var spotifyURL: String?
    public var tab: String
    public var stepBeats: Double
    public var bpm: Double
    public var targetBpm: Double

    public init(id: UUID = UUID(), title: String, artist: String, spotifyURL: String? = nil, tab: String,
                stepBeats: Double = 0.5, bpm: Double = 60, targetBpm: Double = 90) {
        self.id = id
        self.title = title
        self.artist = artist
        self.spotifyURL = spotifyURL
        self.tab = tab
        self.stepBeats = stepBeats
        self.bpm = bpm
        self.targetBpm = targetBpm
    }

    public func exercise() throws -> Exercise {
        Exercise(id: "user-\(id.uuidString)", title: title, instruction: "Your tab for \(title).",
                 content: .notes(try Tab.parse(tab, step: stepBeats)), bpm: bpm, targetBpm: targetBpm, loops: 1)
    }
}
