import AVFoundation
import Foundation

/// Workout signals.
///
/// Device run 2 (HKWorkoutSession, iOS 27.2.1): the process stays alive in the background, but
/// `AVAudioPlayer.play()` on a session activated once in the foreground returns false there.
/// Two strategies are compared on the device:
/// - `mix`:  session activated at start, kept active; on refusal it is re-activated and play retried.
/// - `duck`: navigation-app pattern — activate with `.duckOthers` right before each signal and
///           deactivate with `notifyOthersOnDeactivation` after it, so music dips only for the beep.
/// Nothing plays between signals: no silent keep-alive audio.
@MainActor final class AudioSignals {
    enum Mode: String, CaseIterable { case mix, duck }

    var mode: Mode = .mix
    private var players: [String: AVAudioPlayer] = [:]
    private var release: Task<Void, Never>?
    private(set) var isActive = false

    func activate() throws {
        guard !isActive else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: mode == .duck ? [.duckOthers] : [.mixWithOthers])
        try session.setActive(true)
        isActive = true
        for name in ["tick", "transition", "finish"] where players[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            players[name] = player
        }
    }

    /// Returns how the signal got out, for the log: "ok" or "reactivated".
    func play(_ name: String) throws -> String {
        release?.cancel()
        try activate()
        guard let player = players[name] else { throw CocoaError(.fileNoSuchFile) }
        player.currentTime = 0
        var path = "ok"
        if !player.play() {
            // The system may have dropped our idle session without telling us: force activation and retry.
            let session = AVAudioSession.sharedInstance()
            do { try session.setActive(true) }
            catch { throw AudioError.activationRefused(name, Self.describe(error), Self.state()) }
            guard player.play() else { throw AudioError.playRefused(name, Self.state()) }
            path = "reactivated"
        }
        if mode == .duck { scheduleRelease(after: player.duration + 0.15) }
        return path
    }

    func stop() { release?.cancel(); players.values.forEach { $0.stop() } }

    /// Called on pause, finish, stop and after the system deactivated the session (interruption).
    func deactivate(systemAlreadyDeactivated: Bool = false) {
        stop()
        guard isActive else { return }
        isActive = false
        if !systemAlreadyDeactivated {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Duck mode: give the music its volume back once the beep is over.
    private func scheduleRelease(after seconds: Double) {
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.players.values.allSatisfy({ !$0.isPlaying }) else { return }
            self.deactivate()
        }
    }

    static func describe(_ error: any Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) \(ns.code) '\(fourCC(ns.code))'"
    }

    private static func state() -> String {
        let s = AVAudioSession.sharedInstance()
        let route = s.currentRoute.outputs.map(\.portType.rawValue).joined(separator: ",")
        return "category=\(s.category.rawValue); otherAudio=\(s.isOtherAudioPlaying); route=\(route)"
    }

    private static func fourCC(_ code: Int) -> String {
        let value = UInt32(truncatingIfNeeded: code)
        let bytes = [24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) }
        guard bytes.allSatisfy({ (32...126).contains($0) }) else { return "-" }
        return String(decoding: bytes, as: UTF8.self)
    }

    enum AudioError: LocalizedError {
        case playRefused(String, String)
        case activationRefused(String, String, String)
        var errorDescription: String? {
            switch self {
            case .playRefused(let name, let state): "play() refused for \(name) after re-activation; \(state)"
            case .activationRefused(let name, let error, let state): "setActive refused for \(name): \(error); \(state)"
            }
        }
    }
}
