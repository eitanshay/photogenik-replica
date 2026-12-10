import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    var switchTab: (Int) -> Void

    private var plan: [PlanItem] { Planner.today(model.progress, curriculum: Curriculum.units) }

    var body: some View {
        Screen(title: greeting, subtitle: Date().formatted(.dateTime.weekday(.wide).month().day())) {
            stats
            goalCard
            VStack(alignment: .leading, spacing: 10) {
                MonoLabel("Today's lesson plan · about \(plan.map(\.minutes).reduce(0, +)) min")
                ForEach(Array(plan.enumerated()), id: \.offset) { _, item in
                    NavigationLink(value: Route.exercise(item.exercise.id)) { planRow(item) }
                        .buttonStyle(.plain)
                }
            }
            tipCard
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.settings) { Image(systemName: "gearshape").foregroundStyle(ES.ink) }
            }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Morning" : h < 18 ? "Afternoon" : "Evening"
        return "\(part), \(model.settings.name)"
    }

    private var stats: some View {
        HStack(spacing: 10) {
            stat("\(model.progress.streak())", "day streak")
            stat("\(Int(model.minutesThisWeek.rounded()))", "min this week")
            stat("\(model.lessonsDone)/\(Curriculum.lessons.count)", "lessons")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(ESFont.sans(26, .semibold)).foregroundStyle(ES.ink)
            MonoLabel(label, color: ES.ink3)
        }
        .raisedSurface(padding: 14)
    }

    private var goalCard: some View {
        let soloLessons = Curriculum.units.last!.lessons
        let done = Double(model.lessonsDone) / Double(Curriculum.lessons.count)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                MonoLabel("Goal", color: ES.badgeSignalFG)
                Spacer()
                Text("\(Int((done * 100).rounded()))%").font(ESFont.model).foregroundStyle(ES.ink)
            }
            Text("Play a full 12-bar solo over a band").font(ESFont.h3).foregroundStyle(ES.ink)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(ES.base)
                    Capsule().fill(ES.signal).frame(width: max(8, g.size.width * done))
                }
            }
            .frame(height: 8)
            Text(model.progress.lessonDone(soloLessons.last!) ? "Done. Now go learn the solos you love in Songs." :
                    "Unit \(currentUnit.number) of \(Curriculum.units.count): \(currentUnit.title)")
                .font(ESFont.small).foregroundStyle(ES.ink2)
        }
        .panelSurface()
    }

    private var currentUnit: CourseUnit {
        Curriculum.units.first { u in !u.lessons.allSatisfy { model.progress.lessonDone($0) } } ?? Curriculum.units.last!
    }

    private func planRow(_ item: PlanItem) -> some View {
        HStack(spacing: 14) {
            Text(item.kind.rawValue.uppercased())
                .font(ESFont.mono(10, .bold))
                .foregroundStyle(item.kind == .new ? ES.onSignal : ES.ink)
                .frame(width: 70, height: 26)
                .background(Capsule().fill(item.kind == .new ? ES.signal : ES.base))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.exercise.title).font(ESFont.sans(16, .semibold)).foregroundStyle(ES.ink)
                Text(item.why).font(ESFont.small).foregroundStyle(ES.ink3).lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Stars(count: model.progress.stars(item.exercise.id), size: 10)
                Text("\(item.minutes) min").font(ESFont.mono(11)).foregroundStyle(ES.ink3)
            }
        }
        .raisedSurface(padding: 14)
    }

    private var tipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoLabel("Setup")
            Text("Best: guitar into a USB-C audio interface (or amp headphone-out into the phone) with headphones on. Fine for a start: phone mic about 30 cm from the amp, no backing band, quiet room.")
                .font(ESFont.small).foregroundStyle(ES.ink2)
            Button("Tune up first") { switchTab(2) }.buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
        }
        .panelSurface(padding: 16)
    }
}
