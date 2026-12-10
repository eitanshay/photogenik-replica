import SwiftUI

@main
struct SoloApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .environment(AudioEngine.shared)
                .environment(Teacher.shared)
                .tint(ES.signal)
        }
    }
}

/// Navigation targets shared by every tab.
enum Route: Hashable {
    case lesson(String)
    case exercise(String)
    case jam(String, Double)
    case userSong(UUID)
    case settings
}

extension View {
    func soloDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .lesson(let id):
                if let l = Curriculum.lesson(id) { LessonView(lesson: l) }
            case .exercise(let id):
                if let e = Curriculum.exercises.first(where: { $0.id == id }) { ExerciseDestination(exercise: e) }
            case .jam(let songID, let bpm):
                if let s = Songs.library.first(where: { $0.id == songID }) { PlayView(exercise: s.jamExercise(bpm: bpm), jamSong: s) }
            case .userSong(let id):
                if let s = AppModel.shared.userSongs.first(where: { $0.id == id }), let e = try? s.exercise() { PlayView(exercise: e) }
            case .settings:
                SettingsView()
            }
        }
    }
}

/// Picks the right screen for an exercise type.
struct ExerciseDestination: View {
    let exercise: Exercise
    var body: some View {
        switch exercise.content {
        case .tune: TunerView(lessonExercise: exercise)
        case .findNotes: NoteFinderView(exercise: exercise)
        default: PlayView(exercise: exercise)
        }
    }
}
