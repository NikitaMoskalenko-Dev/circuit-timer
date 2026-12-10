import SwiftUI

@main struct CircuitTimerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller = SessionController.shared
    var body: some Scene {
        WindowGroup {
            PrototypeView(controller: controller)
                .tint(Color(red: 0.39, green: 0.53, blue: 0.10))
                .onChange(of: scenePhase) { _, value in controller.sceneChanged(String(describing: value)) }
                .task {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("--quick-demo"), controller.session?.active != true {
                        controller.selectedPreset = .quick
                        controller.useHealthKit = args.contains("--healthkit")
                        controller.sound = !args.contains("--muted")
                        await controller.start()
                    }
                }
        }
    }
}

struct PrototypeView: View {
    @Bindable var controller: SessionController
    @State private var confirmStop = false
    @State private var showLog = false
    @State private var editing: WorkoutTemplate?
    @State private var showLab = false
    private let store = TemplateStore.shared
    private let accent = Color(red: 0.84, green: 0.95, blue: 0.42)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let s = controller.session, s.active {
                        activeSession(s)
                        if let error = controller.errorMessage {
                            Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                        }
                    } else {
                        if let s = controller.session { result(s) }
                        LibrarySection(store: store, controller: controller, editing: $editing)
                        if let error = controller.errorMessage {
                            Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                        }
                        settings
                        DisclosureGroup("Lab", isExpanded: $showLab) {
                            VStack(alignment: .leading, spacing: 16) { configuration; diagnostics }.padding(.top, 12)
                        }.font(.headline)
                    }
                }.padding(24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Circuit Timer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if controller.session?.active == true {
                        Button("Stop", role: .destructive) {
                            controller.pause(reason: "stop_dialog"); confirmStop = true
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "list.bullet.rectangle") }.accessibilityLabel("Event log")
            } }
            .sheet(item: $editing) { TemplateEditor(template: $0, store: store) }
            .sheet(isPresented: $showLog) {
                NavigationStack {
                    List(controller.events.reversed(), id: \.self) { Text($0).font(.caption.monospaced()).textSelection(.enabled) }
                        .navigationTitle("Event log")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showLog = false } } }
                }
            }
            .confirmationDialog("Stop this workout?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop workout", role: .destructive) { controller.stop() }
                Button("Stay paused", role: .cancel) {}
            }
        }
    }
    private var configuration: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Background timer\nexperiment").font(.title2.bold())
            Text("Lock your iPhone after starting. Compare the current stage, sounds and Live Activity with the event log.")
                .font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 16) {
                Picker("Test sequence", selection: $controller.selectedPreset) {
                    Text("Quick · 2:03").tag(Preset.quick)
                    Text("Reference · 19:40").tag(Preset.standard)
                    Text("Short intervals · 0:28").tag(Preset.short)
                    Text("Long rest · 10:33").tag(Preset.longRest)
                }.pickerStyle(.menu)
                Toggle("Duck music during signals", isOn: $controller.duckMusic)
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 22))
            Button { Task { await controller.start() } } label: {
                Label(controller.busy ? String(localized: "Starting…") : String(localized: "Start experiment"), systemImage: "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(10)
            }.buttonStyle(.borderedProminent).disabled(controller.busy)
        }
    }
    @ViewBuilder private func activeSession(_ s: Session) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if !controller.sessionTitle.isEmpty {
                Text(controller.sessionTitle).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack {
                Text(s.status == .paused ? String(localized: "Paused") : s.current.phase.title)
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(accent, in: Capsule()).foregroundStyle(.black)
                Spacer()
                Text("Round \(s.current.round) / \(s.stages.last!.round)").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(s.current.name.localized).font(.title.bold()).frame(maxWidth: .infinity)
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.14), lineWidth: 10)
                Circle().trim(from: 0, to: max(0, min(1, s.remaining / s.current.duration)))
                    .stroke(accent, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 8) {
                    Text(time(s.remaining)).font(.system(size: 66, weight: .medium, design: .rounded)).monospacedDigit().minimumScaleFactor(0.5)
                    Text("Remaining \(time(s.totalRemaining))").font(.caption).foregroundStyle(.secondary)
                }.padding(18)
            }.frame(maxWidth: 230).aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
            if controller.recovered {
                Text("Interrupted. Restored checkpoint is approximate; unknown time was not counted.")
                    .font(.footnote).foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("NEXT").font(.caption).foregroundStyle(.secondary)
                if s.index + 1 < s.stages.count {
                    let next = s.stages[s.index + 1]
                    Text(next.phase.title + " · " + next.name.localized).font(.headline)
                    Text(time(next.duration)).font(.subheadline.monospacedDigit())
                } else { Text("Finish").font(.headline) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(.background, in: RoundedRectangle(cornerRadius: 20))
            Button {
                if s.status == .running { controller.pause() } else { Task { await controller.resume() } }
            } label: {
                Label(s.status == .running ? String(localized: "Pause") : String(localized: "Resume"), systemImage: s.status == .running ? "pause.fill" : "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(10)
            }.buttonStyle(.borderedProminent).disabled(controller.busy)
            HStack {
                Button("Skip stage") { controller.skip() }
                Spacer()
                Button("Stop", role: .destructive) { controller.pause(reason: "stop_dialog"); confirmStop = true }
            }
            Toggle("Sound signals", isOn: Binding(get: { controller.sound }, set: controller.changeSound))
        }
    }
    private func result(_ s: Session) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(s.status == .completed ? String(localized: "Workout completed") : String(localized: "Workout stopped"),
                  systemImage: s.status == .completed ? "checkmark.circle.fill" : "stop.circle").font(.headline)
            if !controller.sessionTitle.isEmpty { Text(controller.sessionTitle).font(.subheadline) }
            Text("Time: \(formatDuration(Int(s.elapsed.rounded()))) · Full rounds: \(s.fullRounds) of \(s.stages.last?.round ?? 0)")
                .font(.caption)
            if s.skippedWork > 0 { Text("Skipped work stages: \(s.skippedWork)").font(.caption) }
            HStack {
                Button("Repeat") { Task { await controller.repeatLast() } }.buttonStyle(.borderedProminent).disabled(controller.busy)
                Spacer()
                Button("Done") { controller.dismissResult() }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(accent.opacity(0.35), in: RoundedRectangle(cornerRadius: 18))
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings").font(.headline)
            Toggle("Sound signals", isOn: Binding(get: { controller.sound }, set: controller.changeSound))
            Button("Test sound") { controller.testSound() }
            Toggle("Keep running when locked (HealthKit, iOS 26+)", isOn: $controller.useHealthKit)
                .disabled(!supportsWorkouts)
            Text(controller.useHealthKit ? String(localized: "The timer runs as a workout session while the phone is locked. No health data is read and no workout is saved.") : String(localized: "Without it iOS suspends the app about 15 seconds after locking: keep the app open."))
                .font(.caption).foregroundStyle(.secondary)
            Text("On the Lock Screen signals arrive as notifications: allow them, and keep the ring/silent switch on ring. Music keeps playing.")
                .font(.caption).foregroundStyle(.secondary)
        }.font(.subheadline).padding(18).background(.background, in: RoundedRectangle(cornerRadius: 20))
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Measurements").font(.headline)
            if !controller.activityMessage.isEmpty { Text(controller.activityMessage).font(.caption) }
            LabeledContent("Largest transition delay", value: String(format: "%.2f s", controller.maxDelay))
            LabeledContent("Runtime gaps > 2 seconds", value: "\(controller.heartbeatGaps)")
            Text("API success does not confirm what appeared on the Lock Screen. Observe the card on the device.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Mark observation") { controller.marker() }
                Spacer()
                ShareLink(item: controller.diagnostics.url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Export event log")
            }
        }.font(.footnote).padding(18).background(.background, in: RoundedRectangle(cornerRadius: 20))
    }
    private var supportsWorkouts: Bool { if #available(iOS 26.0, *) { true } else { false } }
    private func time(_ seconds: Double) -> String {
        let n = max(0, Int(ceil(seconds))); return String(format: "%d:%02d", n / 60, n % 60)
    }
}
