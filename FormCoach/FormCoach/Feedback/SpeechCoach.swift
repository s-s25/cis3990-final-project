import AVFoundation
import FormCoachCore
import Foundation

/// Speaks the cue for a rep's highest-priority error, without repeating the same cue every rep.
final class SpeechCoach {
    private let synthesizer = AVSpeechSynthesizer()
    private var cooldown = CueCooldown()
    private var isAudioReady = false

    func speak(_ error: FormError) {
        guard cooldown.shouldSpeak(error, at: ProcessInfo.processInfo.systemUptime) else { return }
        prepareAudio()
        // The newest rep's cue matters more than finishing the last one.
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .word)
        }
        synthesizer.speak(AVSpeechUtterance(string: error.spokenCue))
    }

    func reset() {
        cooldown.reset()
    }

    /// Plays through the silent switch, since the phone is usually propped up across the room.
    private func prepareAudio() {
        guard !isAudioReady else { return }
        isAudioReady = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers])
        try? session.setActive(true)
    }
}
