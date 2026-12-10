import HealthKit
import Foundation

@MainActor final class WorkoutRuntime: NSObject, HKWorkoutSessionDelegate {
    private let store = HKHealthStore()
    private var workout: HKWorkoutSession?
    var onEvent: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    func start() async throws {
        guard #available(iOS 26.0, *), HKHealthStore.isHealthDataAvailable() else {
            throw RuntimeError.unavailable
        }
        let type = HKObjectType.workoutType()
        try await store.requestAuthorization(toShare: [type], read: [])
        guard store.authorizationStatus(for: type) == .sharingAuthorized else { throw RuntimeError.denied }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .functionalStrengthTraining
        configuration.locationType = .indoor
        let workout = try HKWorkoutSession(healthStore: store, configuration: configuration)
        workout.delegate = self
        self.workout = workout
        workout.startActivity(with: Date())
    }
    func pause() { workout?.pause() }
    func resume() { workout?.resume() }
    func end() { workout?.end(); workout = nil }
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in onEvent?("HealthKit \(fromState.rawValue) → \(toState.rawValue)") }
    }
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let message = error.localizedDescription
        Task { @MainActor in onFailure?(message) }
    }
    enum RuntimeError: LocalizedError {
        case unavailable, denied
        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "Workout sessions require iOS 26 or later.")
            case .denied: String(localized: "Workout permission was not granted.")
            }
        }
    }
}
