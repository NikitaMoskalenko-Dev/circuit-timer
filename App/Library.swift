import Observation
import SwiftUI

/// Local JSON storage for workout templates. iCloud sync (MVP.md §2) comes with the real data layer.
@MainActor @Observable final class TemplateStore {
    static let shared = TemplateStore()
    private(set) var templates: [WorkoutTemplate] = []
    var errorMessage: String?
    private let url = URL.documentsDirectory.appendingPathComponent("templates.json")

    private init() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do { templates = sorted(try JSONDecoder().decode([WorkoutTemplate].self, from: Data(contentsOf: url))) }
        catch { errorMessage = error.localizedDescription }
    }

    @discardableResult func save(_ template: WorkoutTemplate) -> Bool {
        var t = template
        t.name = t.name.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in t.exercises.indices { t.exercises[i].name = t.exercises[i].name.trimmingCharacters(in: .whitespacesAndNewlines) }
        t.modified = Date()
        var list = templates
        if let i = list.firstIndex(where: { $0.id == t.id }) { list[i] = t } else { list.append(t) }
        return write(list)
    }

    func delete(_ template: WorkoutTemplate) { write(templates.filter { $0.id != template.id }) }

    func duplicate(_ template: WorkoutTemplate) {
        var copy = template
        copy.id = UUID(); copy.created = Date()
        for i in copy.exercises.indices { copy.exercises[i].id = UUID() }
        let suffix = String(localized: " — copy")
        copy.name = String(template.name.prefix(80 - suffix.count)) + suffix
        save(copy)
    }

    @discardableResult private func write(_ list: [WorkoutTemplate]) -> Bool {
        do {
            let data = try JSONEncoder().encode(list)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            templates = sorted(list); errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func sorted(_ list: [WorkoutTemplate]) -> [WorkoutTemplate] { list.sorted { $0.modified > $1.modified } }
}

func formatDuration(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

struct LibrarySection: View {
    var store: TemplateStore
    var controller: SessionController
    @Binding var editing: WorkoutTemplate?
    @State private var deleting: WorkoutTemplate?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("My workouts").font(.title2.bold())
                Spacer()
                Button { editing = WorkoutTemplate() } label: { Image(systemName: "plus.circle.fill").font(.title) }
                    .accessibilityLabel("Create workout")
            }
            if store.templates.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Create your first circuit workout").foregroundStyle(.secondary)
                    Button("Create workout") { editing = WorkoutTemplate() }.buttonStyle(.borderedProminent)
                    Button("Add example: kettlebell circuit") {
                        var example = WorkoutTemplate.example
                        example.name = example.name.localized
                        for i in example.exercises.indices { example.exercises[i].name = example.exercises[i].name.localized }
                        store.save(example)
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background, in: RoundedRectangle(cornerRadius: 18))
            }
            ForEach(store.templates) { row($0) }
            if let error = store.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
            }
        }
        .confirmationDialog(deleting.map { String(localized: "Delete “\($0.name)”?") } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = deleting { store.delete(d) }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    private func row(_ t: WorkoutTemplate) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.name).font(.headline).lineLimit(2)
                Text("Exercises: \(t.exercises.count) · Rounds: \(t.rounds) · \(formatDuration(t.totalSeconds))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Edit", systemImage: "pencil") { editing = t }
                Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(t) }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = t }
            } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel("Workout actions")
            Button { Task { await controller.start(stages: t.stages, title: t.name) } } label: {
                Image(systemName: "play.fill").font(.title3).frame(width: 30, height: 30)
            }.buttonStyle(.borderedProminent).disabled(controller.busy || !t.isValid)
                .accessibilityLabel("Start")
        }
        .padding(16).background(.background, in: RoundedRectangle(cornerRadius: 18))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture { editing = t }
    }
}

struct TemplateEditor: View {
    @State private var draft: WorkoutTemplate
    private let initial: WorkoutTemplate
    private let store: TemplateStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false

    init(template: WorkoutTemplate, store: TemplateStore) {
        _draft = State(initialValue: template); initial = template; self.store = store
    }

    private var isNew: Bool { !store.templates.contains { $0.id == initial.id } }
    private var changed: Bool { draft != initial }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Workout name", text: $draft.name)
                    Stepper("Rounds: \(draft.rounds)", value: $draft.rounds, in: WorkoutTemplate.limits.rounds)
                    SecondsStepper(title: "Preparation", value: $draft.preparation, range: WorkoutTemplate.limits.preparation)
                    SecondsStepper(title: "Rest between rounds", value: $draft.roundRest, range: WorkoutTemplate.limits.roundRest)
                }
                Section {
                    SecondsStepper(title: "Work", value: $draft.defaultWork, range: WorkoutTemplate.limits.work)
                    SecondsStepper(title: "Rest", value: $draft.defaultRest, range: WorkoutTemplate.limits.rest)
                } header: { Text("For new exercises") } footer: { Text("Applies only to exercises added later.") }
                Section {
                    ForEach($draft.exercises) { $exercise in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Exercise name", text: $exercise.name).font(.headline)
                            SecondsStepper(title: "Work", value: $exercise.work, range: WorkoutTemplate.limits.work)
                            if exercise.id == draft.exercises.last?.id {
                                Text("Next: rest between rounds / finish").font(.caption).foregroundStyle(.secondary)
                            } else {
                                SecondsStepper(title: "Rest", value: $exercise.rest, range: WorkoutTemplate.limits.rest)
                            }
                        }.padding(.vertical, 4)
                    }
                    .onDelete { draft.exercises.remove(atOffsets: $0) }
                    .onMove { draft.exercises.move(fromOffsets: $0, toOffset: $1) }
                    Button { draft.addExercise() } label: { Label("Add exercise", systemImage: "plus") }
                        .disabled(draft.exercises.count >= WorkoutTemplate.limits.exercises.upperBound)
                } header: {
                    HStack { Text("Exercises"); Spacer(); if !draft.exercises.isEmpty { EditButton().font(.caption) } }
                }
                Section {
                    if draft.isValid {
                        LabeledContent("Total", value: formatDuration(draft.totalSeconds))
                    } else {
                        Text("Fill in the parameters").foregroundStyle(.secondary)
                        ForEach(draft.issues, id: \.self) { Text(message($0)).font(.footnote).foregroundStyle(.red) }
                    }
                }
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            .navigationTitle(isNew ? String(localized: "New workout") : String(localized: "Edit workout"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { confirmDiscard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if store.save(draft) { dismiss() } }.disabled(!draft.isValid)
                }
            }
            .interactiveDismissDisabled(changed)
            .confirmationDialog("Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
    }

    private func message(_ issue: WorkoutTemplate.Issue) -> String {
        switch issue {
        case .emptyName: String(localized: "Enter a workout name.")
        case .noExercises: String(localized: "Add at least one exercise.")
        case .tooManyExercises: String(localized: "No more than 30 exercises.")
        case .rounds: String(localized: "Rounds: 1–30.")
        case .preparation: String(localized: "Preparation: 0–60 seconds.")
        case .roundRest: String(localized: "Rest between rounds: up to 10 minutes.")
        case .exerciseName: String(localized: "Every exercise needs a name.")
        case .work: String(localized: "Work: 1 second to 10 minutes.")
        case .rest: String(localized: "Rest: up to 10 minutes.")
        }
    }
}

struct SecondsStepper: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        Stepper {
            HStack { Text(title); Spacer(); Text(formatDuration(value)).monospacedDigit().foregroundStyle(.secondary) }
        } onIncrement: {
            value = min(range.upperBound, value + step(from: value))
        } onDecrement: {
            value = max(range.lowerBound, value - step(from: value - 1))
        }
    }

    /// 1 s below 10 s, 5 s below a minute, 15 s above.
    private func step(from v: Int) -> Int { v < 10 ? 1 : v < 60 ? 5 : 15 }
}
