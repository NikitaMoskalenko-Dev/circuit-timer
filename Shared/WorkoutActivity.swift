import ActivityKit
import AppIntents
import Foundation

struct WorkoutActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var revision: Int
        var phase: String
        var exercise: String
        var round: Int
        var rounds: Int
        var deadline: Date
        var remaining: Double
        var paused: Bool
        var ended: Bool
        var next: String
    }
    var sessionID: String
}

struct SetWorkoutPausedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Pause or resume workout" }
    static var openAppWhenRun: Bool { false }
    @Parameter(title: "Session") var sessionID: String
    @Parameter(title: "Revision") var revision: Int
    @Parameter(title: "Pause") var pause: Bool
    init() {}
    init(sessionID: String, revision: Int, pause: Bool) {
        self.sessionID = sessionID; self.revision = revision; self.pause = pause
    }
    @MainActor func perform() async throws -> some IntentResult {
        #if CIRCUIT_APP
        await SessionController.shared.setPaused(pause, sessionID: sessionID, revision: revision)
        #endif
        return .result()
    }
}
