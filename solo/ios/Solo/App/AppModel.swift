import Foundation
import Observation

/// App state that outlives a screen: progress, your songs, settings. Saved as JSON in Application Support.
@Observable
final class AppModel {
    static let shared = AppModel()

    var progress = PracticeProgress() { didSet { save() } }
    var userSongs: [UserSong] = [] { didSet { save() } }
    var settings = Settings() { didSet { save(); apply() } }

    struct Settings: Codable, Equatable {
        var voice = true
        var speakFeedback = true
        var tuningName = Tuning.standard.name
        var a4: Double = 440
        var latencyAdjustMs: Double = 0
        var calibrated = false
        var backingOnSpeaker = false
        var name = "Eitan"
    }

    var tuning: Tuning { Tuning.all.first { $0.name == settings.tuningName } ?? .standard }

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("solo-state.json")
    }()

    private struct Stored: Codable {
        var progress: PracticeProgress
        var userSongs: [UserSong]
        var settings: Settings
    }

    private var loading = false

    init() {
        loading = true
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Stored.self, from: data) {
            progress = s.progress
            userSongs = s.userSongs
            settings = s.settings
        }
        loading = false
        apply()
    }

    private func save() {
        guard !loading else { return }
        let s = Stored(progress: progress, userSongs: userSongs, settings: settings)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
    }

    private func apply() {
        Music.a4 = settings.a4
        AudioEngine.shared.latencyAdjust = settings.latencyAdjustMs / 1000
    }

    // MARK: Lookups

    var units: [CourseUnit] { Curriculum.units }

    func lesson(containing exerciseID: String) -> Lesson? {
        Curriculum.lessons.first { $0.exercises.contains { $0.id == exerciseID } }
    }

    func nextExercise(after e: Exercise) -> (Lesson, Exercise)? {
        let all = Curriculum.lessons.flatMap { l in l.exercises.map { (l, $0) } }
        guard let i = all.firstIndex(where: { $0.1.id == e.id }), i + 1 < all.count else { return nil }
        return all[i + 1]
    }

    func record(_ r: ScoreReport, exercise: Exercise, minutes: Double) {
        progress.record(r, exercise: exercise, minutes: minutes)
    }

    /// Untimed exercises (tuning, note finding) report a plain score.
    func recordUntimed(_ e: Exercise, score: Double, minutes: Double) {
        let r = ScoreReport(exerciseID: e.id, bpm: e.bpm, date: Date(), score: score,
                            stars: Scorer.stars(score: score, bpm: e.targetBpm, target: e.targetBpm),
                            notes: [], chords: [], improv: nil, extraNotes: 0, meanOffsetMs: nil, sdOffsetMs: nil, meanCents: nil)
        progress.record(r, exercise: e, minutes: minutes)
    }

    var unitsDone: Int { Curriculum.units.filter { u in u.lessons.allSatisfy { progress.lessonDone($0) } }.count }
    var lessonsDone: Int { Curriculum.lessons.filter { progress.lessonDone($0) }.count }
    var minutesThisWeek: Double {
        let cal = Calendar.current
        return (0..<7).compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
            .map { progress.minutesByDay[PracticeProgress.dayKey($0)] ?? 0 }.reduce(0, +)
    }
}
