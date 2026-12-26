import SwiftUI

struct PlanDetailSheet: View {
    private enum Confirmation: String {
        case remove = "Remove from My Plans?"
        case delete = "Delete Imported Plan?"
    }

    @ObservedObject var store: ReadingPlanStore
    let item: CatalogPlan
    let change: (PlanMembership) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var previewing: Bool
    @State private var editedDay: Int?
    @State private var reminder: PlanReminder
    @State private var working = false
    @State private var confirmation: Confirmation?

    init(store: ReadingPlanStore, item: CatalogPlan, previewing: Bool,
         change: @escaping (PlanMembership) async -> Void) {
        self.store = store
        self.item = item
        self.change = change
        _previewing = State(initialValue: previewing)
        _reminder = State(initialValue: store.reminders.configuration(for: item.id))
    }

    private var membership: PlanMembership { store.state.membership(of: item.id) }
    private var day: Binding<Int> {
        Binding(get: { editedDay ?? store.reading(for: item.id)?.dayIndex ?? 0 }, set: { editedDay = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(item.plan.name).font(.title2.bold())
                    Text(item.duration).font(.subheadline).foregroundStyle(.secondary)
                    if previewing { details }
                    else {
                        Text(item.summary)
                        DisclosureGroup("Plan details") { details }
                    }
                }
                .listRowBackground(ReadingPlanTheme.card)
                if previewing { previewActions } else { editor }
                if item.isImported {
                    Button("Delete Imported Plan", role: .destructive) { confirmation = .delete }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ReadingPlanTheme.background)
            .navigationTitle(previewing ? "Plan Preview" : "Plan Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(previewing ? "Done" : "Cancel") { dismiss() }
                }
                if !previewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { run(save) }
                            .disabled(!reminder.isValid)
                            .accessibilityIdentifier("save-plan")
                    }
                }
            }
        }
        .disabled(working)
        .overlay { if working { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .tint(ReadingPlanTheme.accent)
        .presentationDetents(previewing ? [.fraction(0.68), .large] : [.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(working)
        .onChange(of: store.plans) { _, plans in
            if !plans.contains(where: { $0.id == item.id }) { dismiss() }
        }
        .onChange(of: membership) { _, status in
            if status == .available { previewing = true }
        }
        .alert(confirmation?.rawValue ?? "", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { action in
            Button("Cancel", role: .cancel) {}
            Button(action == .delete ? "Delete" : "Remove", role: .destructive) {
                run {
                    if action == .delete { await store.delete(item.id) }
                    else { await change(.available) }
                }
            }
        } message: { action in
            if action == .delete {
                Text("This deletes “\(item.plan.name)” and its progress and reminders on all synced devices. Other imported plans will remain.")
            } else {
                Text("This clears your progress and reminders for “\(item.plan.name)” across synced devices. You can start again from Discover Plans.")
            }
        }
        .alert("Couldn’t Save Plan", isPresented: Binding(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } }
        )) { Button("OK") {} } message: { Text(store.errorMessage ?? "") }
    }

    @ViewBuilder private var details: some View {
        if previewing || item.plan.fullDescription != nil { Text(item.plan.fullDescription ?? item.summary) }
        Text(item.plan.days.count > 3 ? "First three readings" : "Readings").font(.headline)
        ForEach(item.plan.days.indices.prefix(3), id: \.self) { index in
            LabeledContent("Day \(index + 1)", value: item.plan.days[index].toString())
        }
    }

    @ViewBuilder private var previewActions: some View {
        let title = membership == .active ? "Manage Plan" : (membership == .paused ? "Resume Plan" : "Add to My Plans")
        Button {
            if membership == .active { previewing = false }
            else { run { await change(.active) } }
        } label: {
            Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .accessibilityIdentifier("primary-" + item.id)
        if membership == .paused { Button("Manage Plan") { previewing = false } }
    }

    @ViewBuilder private var editor: some View {
        Section("Reading") {
            Picker("Select Day", selection: day) {
                ForEach(item.plan.days.indices, id: \.self) { index in
                    Text("Day \(index + 1): \(item.plan.days[index].toString())").tag(index)
                }
            }
            .pickerStyle(.wheel)
            .accessibilityIdentifier("day-" + item.id)
        }
        .listRowBackground(ReadingPlanTheme.card)
        PlanReminderEditor(reminders: store.reminders, draft: $reminder)
        Section {
            let active = membership == .active
            Button(active ? "Pause Plan" : "Resume Plan") { run { await change(active ? .paused : .active) } }
                .accessibilityIdentifier(active ? "pause-plan" : "resume-plan")
        } footer: {
            Text("Pausing keeps your saved day and stops reminders until you resume. Save any edits first.")
        }
        Button("Remove from My Plans", role: .destructive) { confirmation = .remove }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do { try await action() }
            catch { store.errorMessage = error.localizedDescription }
        }
    }

    private func save() async throws {
        if let editedDay {
            await store.setDay(editedDay, for: item.id)
            guard store.reading(for: item.id)?.dayIndex == editedDay else {
                if store.errorMessage == nil { store.errorMessage = "The reading changed. Reopen the plan and try again." }
                return
            }
            self.editedDay = nil
        }
        guard membership != .available else { return }
        if reminder != store.reminders.configuration(for: item.id) {
            try await store.reminders.save(reminder, for: item.id)
        }
        await store.reconcileReminders()
        if let failure = store.reminders.errors[item.id] { store.errorMessage = failure }
        else { dismiss() }
    }
}
