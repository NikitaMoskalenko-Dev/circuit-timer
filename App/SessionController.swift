@preconcurrency import ActivityKit
import AVFoundation
import Observation
import UIKit

@MainActor @Observable final class SessionController {
    static let shared = SessionController()
    var session: Session?
    var selectedPreset = Preset.quick
    var sessionTitle = ""
    var useHealthKit = UserDefaults.standard.object(forKey: "useHealthKit") as? Bool ?? SessionController.supportsWorkouts {
        didSet { UserDefaults.standard.set(useHealthKit, forKey: "useHealthKit") }
    }
    var sound = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sound, forKey: "sound") }
    }
    var duckMusic = false
    static var supportsWorkouts: Bool { if #available(iOS 26.0, *) { true } else { false } }
    var busy = false
    var errorMessage: String?
    var activityMessage = ""
    var recovered = false
    var maxDelay: Double = 0
    var heartbeatGaps = 0
    var events: [String] = []
    let diagnostics = Diagnostics()
    private let audio = AudioSignals()
    private let cues = NotificationSignals()
    private let runtime = WorkoutRuntime()
    private var activity: Activity<WorkoutActivity>?
    private var ticker: Task<Void, Never>?
    private var publication: Task<Void, Never>?
    private var lastTick = monotonicNow()
    private var lastHeartbeat = monotonicNow()
    private var sounded: Set<String> = []
    private var observers: [NSObjectProtocol] = []
    private let snapshotURL = URL.documentsDirectory.appendingPathComponent("session.json")

    private struct Snapshot: Codable { var session: Session; var healthKit: Bool; var sound: Bool; var title: String? }
    private init() {
        if FileManager.default.fileExists(atPath: snapshotURL.path) {
            do {
                let saved = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: snapshotURL))
                session = saved.session; sessionTitle = saved.title ?? ""
                if session?.active == true {
                    session?.recoverOnPause(at: monotonicNow()); recovered = true
                    log("recovered", "Last checkpoint only; unknown interval excluded")
                }
            } catch { errorMessage = error.localizedDescription }
        }
        if let id = session?.id.uuidString {
            activity = Activity<WorkoutActivity>.activities.first { $0.attributes.sessionID == id }
        }
        cues.onLog = { [weak self] name, detail in self?.log(name, detail) }
        if session?.status != .running { cues.cancel() }
        runtime.onEvent = { [weak self] value in self?.log("workout_state", value) }
        runtime.onFailure = { [weak self] value in
            guard let self else { return }
            self.errorMessage = value; self.pause(reason: "healthkit_failure"); self.log("healthkit_error", value)
        }
        observe(AVAudioSession.interruptionNotification) { [weak self] note in
            guard let self, note[AVAudioSessionInterruptionTypeKey] == AVAudioSession.InterruptionType.began.rawValue else { return }
            // The system already deactivated our session.
            self.audio.deactivate(systemAlreadyDeactivated: true)
            // Reason 1 = appWasSuspended (deprecated constant): the session was cut because the
            // process was suspended. That proves suspension but is not a call: do not pause.
            if note[AVAudioSessionInterruptionReasonKey] == 1 {
                self.log("audio_interrupted_app_was_suspended", "Process was suspended; audio session lost")
            } else {
                self.pause(reason: "audio_interruption")
            }
        }
        observe(AVAudioSession.routeChangeNotification) { [weak self] note in
            if (note[AVAudioSessionRouteChangeReasonKey]) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                self?.pause(reason: "headphones_disconnected")
            }
        }
        observe(UIApplication.significantTimeChangeNotification) { [weak self] _ in
            self?.tick(); self?.publish(); self?.log("wall_clock_changed")
        }
        if recovered { persist(); publish() }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }; self.tick()
            }
        }
        log("process_started", "iOS \(UIDevice.current.systemVersion); \(UIDevice.current.model)")
    }
    private func observe(_ name: Notification.Name, action: @escaping @MainActor ([String: UInt]) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
            let values = (note.userInfo ?? [:]).reduce(into: [String: UInt]()) { result, pair in
                if let key = pair.key as? String, let value = pair.value as? UInt { result[key] = value }
            }
            MainActor.assumeIsolated { action(values) }
        })
    }
    func start() async { await start(stages: selectedPreset.stages, title: "Lab · \(selectedPreset.rawValue)") }
    func repeatLast() async {
        guard let s = session, !s.active else { return }
        await start(stages: s.stages, title: sessionTitle)
    }
    func start(stages: [Stage], title: String) async {
        guard !busy, session?.active != true, !stages.isEmpty else { return }
        busy = true; defer { busy = false }
        errorMessage = nil; recovered = false; maxDelay = 0; heartbeatGaps = 0; sounded.removeAll()
        await publication?.value
        for old in Activity<WorkoutActivity>.activities { await old.end(nil, dismissalPolicy: .immediate) }
        activity = nil
        do { if useHealthKit { try await runtime.start() } }
        catch { errorMessage = error.localizedDescription; log("start_failed", error.localizedDescription); return }
        if sound { log("notifications_authorization", await cues.authorize()) }
        session = Session(stages: stages, now: monotonicNow()); sessionTitle = title
        markInitialCountdown()
        lastTick = monotonicNow(); lastHeartbeat = lastTick
        audio.deactivate(); audio.mode = duckMusic ? .duck : .mix
        persist(); rescheduleCues()
        log("session_started", "title=\(title); stages=\(stages.count); healthKit=\(useHealthKit); sound=\(sound); audio=\(audio.mode.rawValue)")
        activateAudio("start")
        if ActivityAuthorizationInfo().areActivitiesEnabled, let s = session {
            do {
                activity = try Activity.request(attributes: WorkoutActivity(sessionID: s.id.uuidString), content: content(s), pushType: nil)
                activityMessage = String(localized: "Live Activity requested")
                log("activity_requested", activity?.id ?? "")
            } catch { activityMessage = error.localizedDescription; log("activity_error", error.localizedDescription) }
        } else { activityMessage = String(localized: "Live Activities are disabled in Settings"); log("activity_disabled") }
        play("transition")
    }
    func tick() {
        let now = monotonicNow()
        defer { lastTick = now }
        guard var s = session, s.status == .running else { return }
        if now - lastTick > 2 { heartbeatGaps += 1; log("runtime_gap", "\(now - lastTick) seconds") }
        let changes = s.advance(to: now)
        session = s
        for change in changes {
            maxDelay = max(maxDelay, change.delay)
            log("transition_observed", "from=\(change.from); expectedUptime=\(change.expected)", delay: change.delay)
        }
        if !changes.isEmpty {
            persist(); publish()
            if s.stages.count - s.index > 55 { rescheduleCues() }
            if s.status == .completed { play("finish"); completeRuntime(afterSignal: true) }
            else if changes.last!.delay < 1 { markInitialCountdown(); play("transition") }
        } else if (1...3).contains(Int(ceil(s.remaining))) {
            let key = "\(s.id)-\(s.index)-\(Int(ceil(s.remaining)))"
            if sounded.insert(key).inserted { play("tick") }
        }
        if now - lastHeartbeat >= 5 {
            lastHeartbeat = now; persist()
            let app = UIApplication.shared
            log("heartbeat", app.applicationState == .active ? "" : "bgTimeRemaining=\(Self.format(app.backgroundTimeRemaining)); audioActive=\(audio.isActive)")
        }
    }
    func pause(reason: String = "app_pause") {
        tick()
        guard session?.status == .running else { return }
        session?.pause(at: monotonicNow()); audio.deactivate(); cues.cancel(); runtime.pause()
        persist(); publish(); log(reason)
    }
    func resume() async {
        guard !busy, session?.status == .paused else { return }
        busy = true; defer { busy = false }
        if recovered && useHealthKit {
            do { try await runtime.start() } catch { errorMessage = error.localizedDescription; return }
        } else { runtime.resume() }
        recovered = false; session?.resume(at: monotonicNow()); lastTick = monotonicNow()
        activateAudio("resume")
        persist(); publish(); rescheduleCues(); log("resumed")
    }
    func setPaused(_ value: Bool, sessionID: String, revision: Int) async {
        guard let s = session, s.id.uuidString == sessionID, s.revision == revision, s.active else {
            log("intent_rejected", "Stale session or revision"); return
        }
        if value { pause(reason: "live_activity_pause") } else { await resume() }
        await publication?.value
    }
    func skip() {
        tick(); guard session?.active == true else { return }
        let wasRunning = session?.status == .running
        session?.skip(at: monotonicNow()); persist(); publish(); rescheduleCues(); log("skip")
        if session?.status == .completed { if wasRunning { play("finish") }; completeRuntime(afterSignal: wasRunning) }
        else if wasRunning { markInitialCountdown(); play("transition") }
    }
    func stop() {
        tick(); guard session?.active == true else { return }
        session?.stop(at: monotonicNow()); completeRuntime(); persist(); publish(); log("stopped")
    }
    func changeSound(_ enabled: Bool) {
        sound = enabled; if !enabled { audio.stop() }
        persist(); rescheduleCues(); log("sound", "\(enabled)")
    }
    func testSound() {
        if session?.active != true { audio.deactivate(); audio.mode = duckMusic ? .duck : .mix }
        play("transition", force: true)
    }
    func sceneChanged(_ name: String) {
        log("scene", name); tick(); persist()
        if name == "active" {
            publish()
            if session?.status == .running { activateAudio("foreground") }
            Task { await cues.auditDelivered() }
        }
    }
    func dismissResult() {
        guard session?.active != true else { return }
        session = nil; sessionTitle = ""
        try? FileManager.default.removeItem(at: snapshotURL)
    }
    func marker() { log("manual_observation", "User marked visual/audio observation") }
    /// With `afterSignal`, keep runtime and audio alive for a second so the finish signal is not cut off.
    private func completeRuntime(afterSignal: Bool = false) {
        cues.cancel()
        guard afterSignal else { runtime.end(); audio.deactivate(); return }
        let id = session?.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, self.session?.active != true || self.session?.id == id else { return }
            self.runtime.end(); self.audio.deactivate()
        }
    }
    /// Activation only succeeds reliably in the foreground; a failure here is logged, never fatal.
    private func activateAudio(_ context: String) {
        // Duck mode activates per signal; pre-activating would keep the music ducked.
        guard !audio.isActive, audio.mode == .mix else { return }
        do { try audio.activate(); log("audio_session_activated", context) }
        catch { log("audio_activation_error", "\(context): \(AudioSignals.describe(error))") }
    }
    private func rescheduleCues() {
        guard sound, let s = session, s.status == .running else { cues.cancel(); return }
        let now = Date()
        let list = s.upcomingBoundaries.map { b -> NotificationSignals.Cue in
            let lead = b.endingDuration >= 3.5 && b.offset >= 3.3
            let finish = b.nextIndex == nil
            let body = b.nextIndex.map { s.stages[$0].phase.title + " · " + s.stages[$0].name.localized } ?? String(localized: "Finish")
            let sound = finish ? (lead ? "cue_finish" : "finish") : (lead ? "cue_transition" : "transition")
            return .init(fireIn: lead ? b.offset - 3 : b.offset, sound: sound, body: body, boundary: now.addingTimeInterval(b.offset))
        }
        cues.schedule(list, thread: s.id.uuidString)
    }
    private static func format(_ value: Double) -> String {
        value == .greatestFiniteMagnitude ? "unlimited" : String(format: "%.1f", value)
    }
    private func markInitialCountdown() {
        guard let s = session, s.remaining <= 3 else { return }
        sounded.insert("\(s.id)-\(s.index)-\(Int(ceil(s.remaining)))")
    }
    /// In-app playback only in the foreground; in the background the scheduled notifications sound instead.
    private func play(_ name: String, force: Bool = false) {
        guard force || (sound && UIApplication.shared.applicationState == .active) else { return }
        do { let path = try audio.play(name); log("audio_play_requested", "\(name); \(path)") }
        catch {
            errorMessage = error.localizedDescription
            log("audio_error", (error as? AudioSignals.AudioError)?.errorDescription ?? "\(name): \(AudioSignals.describe(error)); \(error.localizedDescription)")
        }
    }
    private func persist() {
        guard let session else { return }
        do {
            let data = try JSONEncoder().encode(Snapshot(session: session, healthKit: useHealthKit, sound: sound, title: sessionTitle))
            try data.write(to: snapshotURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { errorMessage = error.localizedDescription; log("persistence_error", error.localizedDescription) }
    }
    private func content(_ s: Session) -> ActivityContent<WorkoutActivity.ContentState> {
        let state = WorkoutActivity.ContentState(revision: s.revision, phase: s.active ? s.current.phase.title : s.status == .completed ? String(localized: "Completed") : String(localized: "Stopped"),
            exercise: s.current.name.localized, round: s.current.round, rounds: s.stages.last!.round,
            deadline: Date().addingTimeInterval(s.remaining), remaining: s.remaining, paused: s.status == .paused,
            ended: !s.active, next: s.stages.indices.contains(s.index + 1) ? s.stages[s.index + 1].phase.title + " · " + s.stages[s.index + 1].name.localized : String(localized: "Finish"))
        return ActivityContent(state: state, staleDate: s.status == .running ? state.deadline.addingTimeInterval(1) : nil)
    }
    private func publish() {
        guard let activity, let s = session else { return }
        let payload = content(s)
        let previous = publication
        publication = Task { [weak self] in
            await previous?.value
            if s.active { await activity.update(payload) }
            else { await activity.end(payload, dismissalPolicy: .after(Date().addingTimeInterval(60))) }
            self?.log("activity_api_returned", "revision=\(s.revision); NOT proof of screen render")
        }
    }
    private func log(_ name: String, _ detail: String = "", delay: Double? = nil) {
        diagnostics.record(name, detail, session: session, delay: delay)
        events = diagnostics.recent
        if let error = diagnostics.writeError { errorMessage = error }
    }
}

extension String {
    var localized: String { String(localized: String.LocalizationValue(self)) }
}
extension Stage.Phase {
    var title: String {
        switch self {
        case .preparation: String(localized: "Preparation")
        case .work: String(localized: "Work")
        case .rest: String(localized: "Rest")
        case .roundRest: String(localized: "Between rounds")
        }
    }
}
