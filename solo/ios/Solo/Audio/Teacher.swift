import AVFoundation
import Observation

/// The teacher's voice: on-device speech, so lessons can be heard with the guitar in your hands.
@Observable
final class Teacher: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Teacher()

    private(set) var speaking = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private lazy var voice: AVSpeechSynthesisVoice? = {
        let en = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en-US") }
        return en.first { $0.quality == .premium } ?? en.first { $0.quality == .enhanced } ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    override init() {
        super.init()
        synth.delegate = self
    }

    func say(_ text: String) {
        guard AppModel.shared.settings.voice else { return }
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = 0.5
        u.pitchMultiplier = 0.95
        u.postUtteranceDelay = 0.15
        synth.speak(u)
    }

    func say(_ lines: [String]) { say(lines.joined(separator: " ")) }

    func stop() { synth.stopSpeaking(at: .immediate) }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) { speaking = true }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { speaking = false }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { speaking = false }
}
