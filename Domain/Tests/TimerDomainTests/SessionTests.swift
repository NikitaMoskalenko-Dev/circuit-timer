import Testing
@testable import TimerDomain

@Test func referencePlan() {
    let p = Preset.standard.stages
    #expect(p.reduce(0) { $0 + $1.duration } == 1180)
    #expect(p.filter { $0.phase == .work }.count == 16)
    #expect(p.filter { $0.phase == .rest }.count == 12)
    #expect(p.last?.phase == .work)
}
@Test func delayedTickPreservesScheduleAndMeasuresLateness() {
    var s = Session(stages: [Stage(.work, "A", 1, 10), Stage(.rest, "B", 1, 5), Stage(.work, "B", 1, 10)], now: 100)
    let changes = s.advance(to: 118)
    #expect(changes.count == 2)
    #expect(changes.map(\.delay) == [8, 3])
    #expect(s.index == 2 && s.remaining == 7 && s.elapsed == 18)
    s.advance(to: 130)
    #expect(s.status == .completed && s.elapsed == 25)
    #expect(s.advance(to: 150).isEmpty)
}
@Test func pausedTimeExcludedAndFractionRetained() {
    var s = Session(stages: [Stage(.work, "A", 1, 10)], now: 0)
    s.pause(at: 3.25); s.advance(to: 20)
    #expect(s.remaining == 6.75)
    s.resume(at: 30); s.advance(to: 31)
    #expect(s.remaining == 5.75 && s.elapsed == 4.25)
}
@Test func skipOnPauseDoesNotResumeOrCreditWork() {
    var s = Session(stages: [Stage(.work, "A", 1, 10), Stage(.work, "B", 1, 10)], now: 0)
    s.pause(at: 2); s.skip(at: 20)
    #expect(s.status == .paused && s.skippedWork == 1 && s.elapsed == 2)
    s.resume(at: 30); s.advance(to: 40)
    #expect(s.fullRounds == 0 && s.elapsed == 12)
}
@Test func skipRestKeepsFullRound() {
    var s = Session(stages: [Stage(.work, "A", 1, 2), Stage(.rest, "B", 1, 5), Stage(.work, "B", 1, 2)], now: 0)
    s.advance(to: 2); s.skip(at: 2); s.advance(to: 4)
    #expect(s.fullRounds == 1)
}
@Test func recoveryDoesNotCreditUnknownTime() {
    var s = Session(stages: Preset.standard.stages, now: 100)
    s.advance(to: 105); s.recoverOnPause(at: 500)
    #expect(s.elapsed == 5 && s.remaining == 5 && s.status == .paused)
}
@Test func exactBoundaryAndBackwardTime() {
    var s = Session(stages: [Stage(.work, "A", 1, 1), Stage(.work, "B", 1, 2)], now: 10)
    s.advance(to: 9); #expect(s.remaining == 1)
    s.advance(to: 11); #expect(s.index == 1 && s.remaining == 2)
    s.skip(at: 11); #expect(s.status == .completed && s.skippedWork == 1)
}
@Test func upcomingBoundariesFollowSchedule() {
    var s = Session(stages: [Stage(.work, "A", 1, 10), Stage(.rest, "B", 1, 5), Stage(.work, "B", 1, 10)], now: 0)
    s.advance(to: 4)
    let b = s.upcomingBoundaries
    #expect(b.map(\.offset) == [6, 11, 21])
    #expect(b.map(\.nextIndex) == [1, 2, nil])
    #expect(b.map(\.endingDuration) == [10, 5, 10])
    s.pause(at: 5)
    #expect(s.upcomingBoundaries.first?.offset == 5)
    s.stop(at: 6)
    #expect(s.upcomingBoundaries.isEmpty)
}
@Test func referencePlanBoundariesEndAtTotal() {
    let s = Session(stages: Preset.standard.stages, now: 0)
    #expect(s.upcomingBoundaries.last?.offset == 1180)
    #expect(s.upcomingBoundaries.count == Preset.standard.stages.count)
}
