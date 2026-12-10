import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    @State private var calibrating = false
    @State private var calibrationResult: String?
    @State private var confirmReset = false

    var body: some View {
        @Bindable var m = model
        Form {
            Section("You") {
                TextField("Name", text: $m.settings.name)
            }
            Section {
                Toggle("Teacher reads lessons aloud", isOn: $m.settings.voice)
                Toggle("Teacher speaks feedback after each try", isOn: $m.settings.speakFeedback)
            } header: { Text("Voice") }
            Section {
                Picker("Tuning", selection: $m.settings.tuningName) {
                    ForEach(Tuning.all, id: \.name) { Text($0.name).tag($0.name) }
                }
                Stepper("A4 = \(Int(m.settings.a4)) Hz", value: $m.settings.a4, in: 430...450, step: 1)
            } header: { Text("Tuning") }
            Section {
                LabeledContent("Route", value: audio.routeName)
                LabeledContent("Latency", value: String(format: "%.0f ms", audio.roundTrip * 1000))
                Button(calibrating ? "Listening…" : "Calibrate latency") {
                    calibrating = true
                    Task {
                        let ms = await audio.calibrate()
                        calibrating = false
                        if let ms {
                            m.settings.latencyAdjustMs = audio.latencyAdjust * 1000
                            m.settings.calibrated = true
                            calibrationResult = String(format: "Measured %.0f ms round trip. Saved.", ms)
                        } else {
                            calibrationResult = "Couldn't hear the pulses. Take headphones off, turn the volume up, and keep the room quiet."
                        }
                    }
                }
                .disabled(calibrating || !audio.running)
                if let calibrationResult { Text(calibrationResult).font(ESFont.small).foregroundStyle(ES.ink2) }
                Toggle("Backing band on the speaker", isOn: $m.settings.backingOnSpeaker)
            } header: {
                Text("Audio")
            } footer: {
                Text("Calibration plays eight pulses through the speaker and times them on the mic, so your timing is measured against what you actually hear. Run it once per setup (phone alone, interface, Bluetooth). The backing band on the speaker leaks into the mic and can be graded as your playing; leave it off unless you use an interface.")
            }
            Section {
                Button("Reset all progress", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Settings")
        .onAppear { audio.acquire() }
        .onDisappear { audio.release() }
        .confirmationDialog("Reset all progress? Stars, tempos and streak are deleted.", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { model.progress = PracticeProgress() }
        }
    }
}
