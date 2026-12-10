import Foundation

/// A user-defined circuit (MVP.md §4, WORKOUT_FLOW.md §2). Times are whole seconds.
public struct WorkoutTemplate: Codable, Identifiable, Equatable, Sendable {
    public struct Exercise: Codable, Identifiable, Equatable, Sendable {
        public var id = UUID()
        public var name: String
        public var work: Int
        public var rest: Int
        public init(name: String, work: Int, rest: Int) { self.name = name; self.work = work; self.rest = rest }
    }

    public enum Issue: String, Equatable, Sendable {
        case emptyName, noExercises, tooManyExercises, rounds, preparation, roundRest, exerciseName, work, rest
    }

    public static let limits = (name: 1...80, rounds: 1...30, preparation: 0...60, roundRest: 0...600,
                                exercises: 1...30, work: 1...600, rest: 0...600)

    public var id = UUID()
    public var name = ""
    public var rounds = 4
    public var preparation = 10
    public var roundRest = 90
    public var defaultWork = 45
    public var defaultRest = 15
    public var exercises: [Exercise] = []
    public var created = Date()
    public var modified = Date()

    public init() {}

    public mutating func addExercise(named name: String = "") {
        exercises.append(Exercise(name: name, work: defaultWork, rest: defaultRest))
    }

    public var issues: [Issue] {
        var result: [Issue] = []
        let trimmed = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !Self.limits.name.contains(trimmed(name).count) { result.append(.emptyName) }
        if exercises.isEmpty { result.append(.noExercises) }
        if exercises.count > Self.limits.exercises.upperBound { result.append(.tooManyExercises) }
        if !Self.limits.rounds.contains(rounds) { result.append(.rounds) }
        if !Self.limits.preparation.contains(preparation) { result.append(.preparation) }
        if !Self.limits.roundRest.contains(roundRest) { result.append(.roundRest) }
        if exercises.contains(where: { !Self.limits.name.contains(trimmed($0.name).count) }) { result.append(.exerciseName) }
        if exercises.contains(where: { !Self.limits.work.contains($0.work) }) { result.append(.work) }
        if exercises.contains(where: { !Self.limits.rest.contains($0.rest) }) { result.append(.rest) }
        return result
    }

    public var isValid: Bool { issues.isEmpty }

    /// T = P + R × (ΣW + ΣA without the last exercise's rest) + (R − 1) × B
    public var totalSeconds: Int { Int(stages.reduce(0) { $0 + $1.duration }) }

    /// Expanded sequence; zero-length intervals and the last exercise's rest are dropped.
    public var stages: [Stage] {
        guard !exercises.isEmpty, rounds > 0 else { return [] }
        let names = exercises.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
        var result: [Stage] = []
        if preparation > 0 { result.append(Stage(.preparation, names[0], 1, Double(preparation))) }
        for round in 1...rounds {
            for (i, exercise) in exercises.enumerated() {
                if exercise.work > 0 { result.append(Stage(.work, names[i], round, Double(exercise.work))) }
                if i < exercises.count - 1, exercise.rest > 0 {
                    result.append(Stage(.rest, names[i + 1], round, Double(exercise.rest)))
                }
            }
            if round < rounds, roundRest > 0 { result.append(Stage(.roundRest, names[0], round, Double(roundRest))) }
        }
        return result
    }

    /// The example from MVP.md §5.
    public static var example: WorkoutTemplate {
        var t = WorkoutTemplate()
        t.name = "Kettlebell circuit"
        for name in ["Thrusters", "Kettlebell swings", "Kettlebell press", "Goblet squats"] { t.addExercise(named: name) }
        return t
    }
}
