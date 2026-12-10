# solo (ES-12)

A private guitar teacher on the iPhone: tuner, a 13-unit path from "which string is which" to a full
12-bar solo over a backing band, and live listening that grades every note (pitch, timing, bends,
vibrato, legato, chords) and tells you the one thing to fix next.

- `SoloCore/` the teaching engine in pure Swift: YIN pitch detection, chroma chord matching, onset
  and note tracking, the tab language, curriculum, scoring, coach and planner. `swift test` runs on
  Linux or macOS; the end-to-end tests synthesize guitar audio and grade it.
- `Solo/` the SwiftUI app. The core sources are compiled straight into it.
- `scripts/generate_project.rb` regenerates `Solo.xcodeproj` (`gem install xcodeproj`).

Built and uploaded to TestFlight by the `solo-ios-testflight` workflow in the repo's `codemagic.yaml`.
App Store Connect record: "solo ES-12" (Apple ID 6845747722), bundle `com.eitanshay.solo`, TestFlight internal group "Me" with automatic distribution.
