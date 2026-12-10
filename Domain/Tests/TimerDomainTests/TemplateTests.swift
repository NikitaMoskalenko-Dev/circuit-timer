import Testing
@testable import TimerDomain

private func template(rounds: Int, prep: Int, roundRest: Int, _ exercises: [(Int, Int)]) -> WorkoutTemplate {
    var t = WorkoutTemplate()
    t.name = "T"; t.rounds = rounds; t.preparation = prep; t.roundRest = roundRest
    t.exercises = exercises.enumerated().map { .init(name: "E\($0.offset)", work: $0.element.0, rest: $0.element.1) }
    return t
}

@Test func exampleMatchesSpec() {
    let t = WorkoutTemplate.example
    #expect(t.totalSeconds == 1180)
    #expect(t.stages.filter { $0.phase == .work }.count == 16)
    #expect(t.stages.filter { $0.phase == .rest }.count == 12)
    #expect(t.stages.filter { $0.phase == .roundRest }.count == 3)
    #expect(t.stages.filter { $0.phase == .preparation }.count == 1)
    #expect(t.isValid)
}
@Test func acceptanceTable() {
    #expect(template(rounds: 1, prep: 0, roundRest: 90, [(45, 15)]).totalSeconds == 45)
    let two = template(rounds: 2, prep: 10, roundRest: 90, [(45, 15)])
    #expect(two.totalSeconds == 190)
    #expect(two.stages.map(\.phase) == [.preparation, .work, .roundRest, .work])
    let zeros = template(rounds: 2, prep: 0, roundRest: 0, [(10, 0), (10, 0)])
    #expect(zeros.totalSeconds == 40 && zeros.stages.count == 4)
    #expect(template(rounds: 2, prep: 0, roundRest: 30, [(10, 5), (10, 60)]).totalSeconds == 2 * 25 + 30)
}
@Test func validation() {
    var t = WorkoutTemplate()
    #expect(Set(t.issues) == [.emptyName, .noExercises])
    t.name = "  "; t.addExercise(named: "A")
    #expect(t.issues == [.emptyName])
    t.name = "Ok"; t.exercises[0].work = 0; t.rounds = 31
    #expect(Set(t.issues) == [.rounds, .work])
    t.exercises[0].work = 600; t.rounds = 30; t.preparation = 60; t.roundRest = 600; t.exercises[0].rest = 600
    #expect(t.isValid)
}
@Test func defaultsApplyOnlyToNewExercises() {
    var t = WorkoutTemplate()
    t.addExercise(named: "A"); t.defaultWork = 30; t.addExercise(named: "B")
    #expect(t.exercises.map(\.work) == [45, 30])
}
