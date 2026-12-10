import SwiftUI

struct PathView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Screen(title: "The path", subtitle: "\(Curriculum.units.count) units · from zero to your first solo") {
            ForEach(Curriculum.units) { unit in unitCard(unit) }
        }
    }

    private func unitCard(_ u: CourseUnit) -> some View {
        let done = u.lessons.filter { model.progress.lessonDone($0) }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%02d", u.number)).font(ESFont.model).foregroundStyle(ES.signal)
                Text(u.title).font(ESFont.h3).foregroundStyle(ES.ink)
                Spacer()
                Text("\(done)/\(u.lessons.count)").font(ESFont.mono(12)).foregroundStyle(ES.ink3)
            }
            Text(u.goal).font(ESFont.small).foregroundStyle(ES.ink2)
            VStack(spacing: 6) {
                ForEach(u.lessons) { l in
                    let unlocked = model.progress.isUnlocked(l, in: Curriculum.units)
                    NavigationLink(value: Route.lesson(l.id)) {
                        HStack {
                            Image(systemName: model.progress.lessonDone(l) ? "checkmark.circle.fill" : unlocked ? "circle" : "lock.fill")
                                .foregroundStyle(model.progress.lessonDone(l) ? ES.ok : unlocked ? ES.ink3 : ES.ink4)
                            Text(l.title).font(ESFont.sans(15, .medium)).foregroundStyle(unlocked ? ES.ink : ES.ink3)
                            Spacer()
                            if model.progress.lessonDone(l) { Stars(count: model.progress.lessonStars(l), size: 10) }
                            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(ES.ink4)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: ES.radiusMd, style: .continuous).fill(ES.paper))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .panelSurface(padding: 16)
    }
}

struct LessonView: View {
    @Environment(AppModel.self) private var model
    @Environment(Teacher.self) private var teacher
    let lesson: Lesson

    var body: some View {
        let unlocked = model.progress.isUnlocked(lesson, in: Curriculum.units)
        Screen(title: lesson.title, subtitle: Curriculum.unit(of: lesson.id).map { "Unit \($0.number) · \($0.title)" }) {
            if !unlocked {
                Badge(text: "ahead of your path: finish the previous lesson first (you can still try it)", tone: .warn)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    MonoLabel("Your teacher")
                    Spacer()
                    Button {
                        teacher.speaking ? teacher.stop() : teacher.say(lesson.teach)
                    } label: {
                        Label(teacher.speaking ? "Stop" : "Read it to me", systemImage: teacher.speaking ? "stop.fill" : "speaker.wave.2.fill")
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
                }
                ForEach(Array(lesson.teach.enumerated()), id: \.offset) { _, p in
                    Text(p).font(ESFont.body).foregroundStyle(ES.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            .panelSurface()

            if let d = lesson.diagram {
                DiagramView(diagram: d).panelSurface(padding: 16)
            }

            VStack(alignment: .leading, spacing: 8) {
                MonoLabel("Exercises")
                ForEach(lesson.exercises) { e in
                    NavigationLink(value: Route.exercise(e.id)) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(e.title).font(ESFont.sans(16, .semibold)).foregroundStyle(ES.ink)
                                Text(e.instruction).font(ESFont.small).foregroundStyle(ES.ink3).lineLimit(2)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Stars(count: model.progress.stars(e.id), size: 11)
                                if e.isTimed {
                                    Text("\(Int(model.progress.bpm(for: e))) → \(Int(e.targetBpm)) bpm").font(ESFont.mono(10)).foregroundStyle(ES.ink3)
                                }
                            }
                        }
                        .raisedSurface(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onDisappear { teacher.stop() }
    }
}
