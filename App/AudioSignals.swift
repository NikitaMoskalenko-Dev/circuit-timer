import AVFoundation
import Foundation

/// Workout signals.
///
/// iOS refuses to *activate* an audio session from the background, so the session is
/// activated once in the foreground when a workout starts and kept active until pause,
/// finish or stop. Nothing plays between signals: an active but silent session does not
/// keep the process alive, it only allows a later `play()` if the process is still running.
@MainActor final class AudioSignals {
    private var players: [String: AVAudioPlayer] = [:]
    private(set) var isActive = false

    func activate() throws {
        guard !isActive else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        isActive = true
        for name in ["tick", "transition", "finish"] where players[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            players[name] = player
        }
    }

    func play(_ name: String) throws {
        try activate()
        guard let player = players[name] else { throw CocoaError(.fileNoSuchFile) }
        player.currentTime = 0
        guard player.play() else { throw AudioError.playRefused(name) }
    }

    func stop() { players.values.forEach { $0.stop() } }

    /// Called on pause, finish, stop and after the system deactivated the session (interruption).
    func deactivate(systemAlreadyDeactivated: Bool = false) {
        stop()
        guard isActive else { return }
        isActive = false
        if !systemAlreadyDeactivated {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    enum AudioError: LocalizedError {
        case playRefused(String)
        var errorDescription: String? {
            switch self { case .playRefused(let name): "AVAudioPlayer.play() returned false for \(name)" }
        }
    }
}
