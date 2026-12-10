import Foundation

public struct Stage: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case preparation, work, rest, roundRest }
    public var phase: Phase
    public var name: String
    public var round: Int
    public var duration: Double
    public init(_ phase: Phase, _ name: String, _ round: Int, _ duration: Double) {
        self.phase = phase; self.name = name; self.round = round; self.duration = duration
    }
}

public enum Preset: String, CaseIterable, Codable, Sendable {
    case standard, quick, short, longRest
    public var stages: [Stage] {
        let work: Double = self == .short ? 2 : self == .quick ? 10 : 45
        let rest: Double = self == .short ? 1 : self == .quick ? 5 : 15
        let rounds = self == .standard ? 4 : 2
        let between: Double = self == .longRest ? 180 : self == .short ? 3 : self == .quick ? 10 : 90
        let names = ["Thrusters", "Kettlebell swings", "Kettlebell press", "Goblet squats"]
        var result = [Stage(.preparation, "Get ready", 1, self == .standard ? 10 : 3)]
        for round in 1...rounds {
            for (index, name) in names.enumerated() {
                result.append(Stage(.work, name, round, work))
                if index < names.count - 1 { result.append(Stage(.rest, names[index + 1], round, rest)) }
            }
            if round < rounds { result.append(Stage(.roundRest, names[0], round, between)) }
        }
        return result
    }
}

public struct Transition: Sendable {
    public var from: Int
    public var expected: Double
    public var observed: Double
    public var delay: Double { max(0, observed - expected) }
}

/// The end of a stage, measured in active (unpaused) seconds from the session's current position.
public struct Boundary: Equatable, Sendable {
    public var offset: Double
    /// Index of the stage that starts here; `nil` means the session finishes.
    public var nextIndex: Int?
    public var endingDuration: Double
}

public struct Session: Codable, Sendable {
    public enum Status: String, Codable, Sendable { case running, paused, completed, stopped }
    public let id: UUID
    public let stages: [Stage]
    public private(set) var index = 0
    public private(set) var remaining: Double
    public private(set) var anchor: Double
    public private(set) var elapsed: Double = 0
    public private(set) var status: Status = .running
    public private(set) var revision = 0
    public private(set) var skippedWork = 0
    public private(set) var completedWork: Set<Int> = []
    public var active: Bool { status == .running || status == .paused }
    public var current: Stage { stages[index] }
    public var totalRemaining: Double { remaining + stages.dropFirst(index + 1).reduce(0) { $0 + $1.duration } }
    public var fullRounds: Int {
        Set(stages.map(\.round)).filter { round in
            stages.indices.filter { stages[$0].round == round && stages[$0].phase == .work }.allSatisfy { completedWork.contains($0) }
        }.count
    }
    /// Every remaining stage end, assuming no pause or skip. Empty unless active.
    public var upcomingBoundaries: [Boundary] {
        guard active else { return [] }
        var offset = remaining
        var result: [Boundary] = []
        for i in index..<stages.count {
            let next = i + 1 < stages.count ? i + 1 : nil
            result.append(Boundary(offset: offset, nextIndex: next, endingDuration: stages[i].duration))
            if let next { offset += stages[next].duration }
        }
        return result
    }
    public init(stages: [Stage], now: Double) {
        precondition(!stages.isEmpty && stages.allSatisfy { $0.duration > 0 })
        id = UUID(); self.stages = stages; remaining = stages[0].duration; anchor = now
    }
    @discardableResult public mutating func advance(to now: Double) -> [Transition] {
        guard status == .running, now >= anchor else { return [] }
        var delta = now - anchor
        var boundary = anchor
        var changes: [Transition] = []
        while status == .running && delta >= remaining {
            delta -= remaining; elapsed += remaining; boundary += remaining
            changes.append(Transition(from: index, expected: boundary, observed: now))
            if current.phase == .work { completedWork.insert(index) }
            revision += 1
            if index == stages.count - 1 { remaining = 0; status = .completed }
            else { index += 1; remaining = current.duration }
        }
        if status == .running { remaining -= delta; elapsed += delta }
        anchor = now
        return changes
    }
    public mutating func pause(at now: Double) {
        advance(to: now)
        guard status == .running else { return }
        status = .paused; revision += 1
    }
    public mutating func resume(at now: Double) {
        guard status == .paused else { return }
        anchor = now; status = .running; revision += 1
    }
    public mutating func skip(at now: Double) {
        advance(to: now)
        guard active else { return }
        if current.phase == .work { skippedWork += 1 }
        if index == stages.count - 1 { remaining = 0; status = .completed }
        else { index += 1; remaining = current.duration }
        anchor = now; revision += 1
    }
    public mutating func stop(at now: Double) {
        advance(to: now)
        guard active else { return }
        status = .stopped; revision += 1
    }
    public mutating func recoverOnPause(at now: Double) {
        guard active else { return }
        status = .paused; anchor = now; revision += 1
    }
}
