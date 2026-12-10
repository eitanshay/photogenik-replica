import SwiftUI

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { TodayView(switchTab: { tab = $0 }).soloDestinations() }
                .tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
            NavigationStack { PathView().soloDestinations() }
                .tabItem { Label("Learn", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }.tag(1)
            NavigationStack { TunerView(lessonExercise: nil).soloDestinations() }
                .tabItem { Label("Tune", systemImage: "tuningfork") }.tag(2)
            NavigationStack { SongsView().soloDestinations() }
                .tabItem { Label("Songs", systemImage: "music.note.list") }.tag(3)
        }
    }
}

/// Screen scaffold in the design system: base background, large title.
struct Screen<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if let subtitle { MonoLabel(subtitle) }
                    Text(title).font(ESFont.h2).foregroundStyle(ES.ink)
                }
                .padding(.top, 8)
                content
            }
            .padding(.horizontal, ES.gutter)
            .padding(.bottom, 32)
        }
        .background(ES.base.ignoresSafeArea())
        .toolbarBackground(ES.base, for: .navigationBar)
    }
}

struct Stars: View {
    let count: Int
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(i < count ? ES.signal : ES.ink4)
            }
        }
        .accessibilityLabel("\(count) of 3 stars")
    }
}
