import SwiftUI

struct SongsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var adding = false
    @State private var jamBpm: [String: Double] = [:]

    var body: some View {
        Screen(title: "Songs", subtitle: "Real music, when you're ready for it") {
            Text("solo can't include the recordings or their tabs (they're licensed), so each song opens in Spotify, tells you what the guitar part is built from, and lets you jam over it in its key. Add your own tabs below and I'll grade you on them.")
                .font(ESFont.small).foregroundStyle(ES.ink2)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    MonoLabel("Your songs")
                    Spacer()
                    Button { adding = true } label: { Label("Add a tab", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
                }
                if model.userSongs.isEmpty {
                    Text("Found a tab for a solo you love? Type it in and practise it here with the same live grading.")
                        .font(ESFont.small).foregroundStyle(ES.ink3)
                }
                ForEach(model.userSongs) { s in
                    NavigationLink(value: Route.userSong(s.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(ESFont.sans(16, .semibold)).foregroundStyle(ES.ink)
                                Text(s.artist).font(ESFont.small).foregroundStyle(ES.ink3)
                            }
                            Spacer()
                            Stars(count: model.progress.stars("user-\(s.id.uuidString)"), size: 11)
                        }
                        .raisedSurface(padding: 14)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { model.userSongs.removeAll { $0.id == s.id } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
            .panelSurface(padding: 16)

            ForEach(Songs.library) { card($0) }
        }
        .sheet(isPresented: $adding) { AddSongView() }
    }

    private func card(_ s: SongCard) -> some View {
        let lesson = Curriculum.lesson(s.afterLesson)
        let ready = lesson.map { model.progress.lessonDone($0) } ?? true
        let bpm = jamBpm[s.id] ?? 90
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(ESFont.h3).foregroundStyle(ES.ink)
                    Text(s.artist).font(ESFont.body).foregroundStyle(ES.ink2)
                }
                Spacer()
                Badge(text: ready ? "ready" : "after \(lesson?.title ?? "")", tone: ready ? .ok : .neutral)
            }
            HStack(spacing: 6) {
                Text(s.keyName).font(ESFont.mono(11, .bold)).foregroundStyle(ES.ink)
                    .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(ES.signalSoft))
                ForEach(s.skills, id: \.self) { k in
                    Text(k).font(ESFont.mono(10)).foregroundStyle(ES.ink2)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(ES.base))
                }
            }
            Text(s.notes).font(ESFont.small).foregroundStyle(ES.ink2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { openURL(s.spotifyURL) } label: { Label("Spotify", systemImage: "arrow.up.right") }
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .sm))
                NavigationLink(value: Route.jam(s.id, bpm)) { Label("Jam over it", systemImage: "waveform") }
                    .buttonStyle(PillButtonStyle(kind: ready ? .primary : .secondary, size: .sm))
                Spacer()
                Menu {
                    ForEach([60.0, 75, 90, 105, 120, 140], id: \.self) { b in
                        Button("\(Int(b)) bpm") { jamBpm[s.id] = b }
                    }
                } label: {
                    Text("\(Int(bpm)) bpm").font(ESFont.mono(11)).foregroundStyle(ES.ink3)
                }
            }
        }
        .panelSurface(padding: 16)
    }
}

/// Add your own tab in solo's tab language, with a live parse check.
struct AddSongView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var link = ""
    @State private var tab = ""
    @State private var eighths = true
    @State private var bpm = 60.0
    @State private var target = 90.0

    private var parsed: Result<[TabNote], Error> {
        Result { try Tab.parse(tab, step: eighths ? 0.5 : 1) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Song") {
                    TextField("Title", text: $title)
                    TextField("Artist", text: $artist)
                    TextField("Spotify link (optional)", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
                }
                Section {
                    TextEditor(text: $tab).font(ESFont.mono(14)).frame(minHeight: 140)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    switch parsed {
                    case .success(let n):
                        Text(n.isEmpty ? "Type notes as string.fret" : "\(n.count) notes ✓").font(ESFont.mono(12)).foregroundStyle(n.isEmpty ? ES.ink3 : ES.ok)
                    case .failure(let e):
                        Text("\(e)").font(ESFont.mono(12)).foregroundStyle(ES.error)
                    }
                } header: {
                    Text("Tab")
                } footer: {
                    Text("One token per note: string.fret (3.7 = G string, fret 7; string 1 is the high e). Techniques: 3.5h7 hammer-on, 3.7p5 pull-off, 3.5/7 slide, 3.7b9 bend to fret 9's pitch, 3.7b9r7 bend and release, 1.5~ vibrato. - is a rest, :2 holds for two steps, | is a bar line.")
                }
                Section("Timing") {
                    Picker("Each token is", selection: $eighths) {
                        Text("an eighth note").tag(true)
                        Text("a quarter note").tag(false)
                    }
                    Stepper("Start at \(Int(bpm)) bpm", value: $bpm, in: 30...200, step: 5)
                    Stepper("Target \(Int(target)) bpm", value: $target, in: 30...240, step: 5)
                }
            }
            .navigationTitle("Add a tab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.userSongs.append(UserSong(title: title, artist: artist, spotifyURL: link.isEmpty ? nil : link,
                                                        tab: tab, stepBeats: eighths ? 0.5 : 1, bpm: bpm, targetBpm: max(bpm, target)))
                        dismiss()
                    }
                    .disabled(title.isEmpty || (try? parsed.get())?.isEmpty ?? true)
                }
            }
        }
    }
}
