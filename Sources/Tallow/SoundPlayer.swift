import AppKit
import TallowCore

@MainActor final class SoundPlayer {
    private var current: NSSound?

    func play(_ sound: AlarmSound, volume: Double) {
        current?.stop()
        guard sound != .none, let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav") else { return }
        current = NSSound(contentsOf: url, byReference: true)
        current?.volume = Float(volume)
        current?.play()
    }
}
