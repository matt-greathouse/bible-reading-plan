import SwiftUI

struct PlanDetailSheet: View {
    @ObservedObject var store: ReadingPlanStore
    @ObservedObject private var reminders: ReadingReminderManager
    let item: CatalogPlan
    let changed: (PlanMembership) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var previewing: Bool
    @State private var day: Int
    @State private var draft: PlanReminder
    @State private var working = false
    @State private var confirmRemoval = false
    @State private var confirmDeletion = false
    @State private var error: String?
    @State private var initialDay: Int

    init(store: ReadingPlanStore, item: CatalogPlan, previewing: Bool,
         changed: @escaping (PlanMembership) -> Void) {
        self.store = store
        self.item = item
        self.changed = changed
        reminders = store.reminders
        let currentDay = store.reading(for: item.id)?.dayIndex ?? 0
        _initialDay = State(initialValue: currentDay)
        _day = State(initialValue: currentDay)
        _draft = State(initialValue: store.reminders.configuration(for: item.id))
        _previewing = State(initialValue: previewing)
    }

    private var membership: PlanMembership { store.state.membership(of: item.id) }

    var body: some View {
        NavigationStack {
            Group {
                if previewing { preview } else { editor }
            }
            .disabled(working)
            .background(ReadingPlanTheme.background)
            .navigationTitle(previewing ? "Plan Preview" : "Plan Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(previewing ? "Done" : "Cancel") { dismiss() }.disabled(working)
                }
                if !previewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save)
                            .disabled(working || !draft.isValid)
                            .accessibilityIdentifier("save-plan")
                    }
                }
            }
            .overlay { if working { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        }
        .tint(ReadingPlanTheme.accent)
        .presentationDetents(previewing ? [.fraction(0.68), .large] : [.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(working)
        .onChange(of: store.plans) { _, plans in
            if !plans.contains(where: { $0.id == item.id }) { dismiss() }
        }
        .onChange(of: membership) { _, newValue in
            if !working && newValue == .available { previewing = true }
        }
        .alert("Remove from My Plans?", isPresented: $confirmRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { change(to: .available) }
        } message: {
            Text("This clears your progress and reminders for “\(item.plan.name)” across synced devices. You can start again from Discover Plans.")
        }
        .alert("Delete Imported Plan?", isPresented: $confirmDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                working = true
                Task {
                    await store.delete(item.id)
                    working = false
                    if !store.plans.contains(where: { $0.id == item.id }) { dismiss() }
                }
            }
        } message: {
            Text("This deletes “\(item.plan.name)” from your library, including its progress and reminders, on all synced devices. Other imported plans will remain.")
        }
        .alert("Couldn’t Save Plan", isPresented: Binding(
            get: { error != nil || store.errorMessage != nil },
            set: { if !$0 { error = nil; store.errorMessage = nil } }
        )) {
            Button("OK") { error = nil; store.errorMessage = nil }
        } message: {
            Text(error ?? store.errorMessage ?? "")
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.plan.name).font(.title2.bold())
            Text(item.duration).font(.subheadline).foregroundStyle(ReadingPlanTheme.secondaryText)
        }
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                title
                Text(item.plan.fullDescription ?? item.summary)
                Text(item.plan.days.count > 3 ? "First three readings" : "Readings").font(.headline)
                VStack(spacing: 0) {
                    ForEach(item.plan.days.indices.prefix(3), id: \.self) { index in
                        if index > 0 { Divider() }
                        HStack {
                            Text("Day \(index + 1)").foregroundStyle(.secondary)
                            Text(item.plan.days[index].toString()).fontWeight(.medium)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal)
                .background(ReadingPlanTheme.card, in: RoundedRectangle(cornerRadius: 16))
                Button {
                    if membership == .active { previewing = false }
                    else { change(to: .active) }
                } label: {
                    Text(previewAction).fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("primary-" + item.id)
                if membership == .paused {
                    Button("Manage Plan") { previewing = false }.frame(minHeight: 44)
                }
                if item.isImported { deleteButton }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }

    private var previewAction: String {
        switch membership {
        case .available: "Add to My Plans"
        case .active: "Manage Plan"
        case .paused: "Resume Plan"
        }
    }

    private var editor: some View {
        Form {
            Section {
                title
                Text(item.summary)
                DisclosureGroup("Plan details") {
                    if let details = item.plan.fullDescription, details != item.summary { Text(details) }
                    ForEach(item.plan.days.indices.prefix(3), id: \.self) { i in
                        Text("Day \(i + 1): \(item.plan.days[i].toString())")
                    }
                }
            }
            .listRowBackground(ReadingPlanTheme.card)
            Section("Reading") {
                Picker("Select Day", selection: $day) {
                    ForEach(item.plan.days.indices, id: \.self) { index in
                        Text("Day \(index + 1): \(item.plan.days[index].toString())").tag(index)
                    }
                }
                .pickerStyle(.wheel)
                .accessibilityIdentifier("day-" + item.id)
            }
            .listRowBackground(ReadingPlanTheme.card)
            PlanReminderEditor(reminders: reminders, draft: $draft)
            if let message = reminders.errors[item.id] {
                Section { Text(message).foregroundStyle(.red) }
            }
            Section {
                if membership == .active {
                    Button("Pause Plan") { change(to: .paused) }
                        .accessibilityIdentifier("pause-plan")
                } else {
                    Button("Resume Plan") { change(to: .active) }
                }
            } footer: {
                if membership == .paused {
                    Text("Reminders are paused. Save any edits before resuming.")
                } else {
                    Text("Pausing keeps your saved day and stops reminders until you resume. Save any edits first.")
                }
            }
            Section {
                Button("Remove from My Plans", role: .destructive) { confirmRemoval = true }
                if item.isImported { deleteButton }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var deleteButton: some View {
        Button("Delete Imported Plan", role: .destructive) { confirmDeletion = true }
            .frame(minHeight: 44)
    }

    private func change(to next: PlanMembership) {
        working = true
        Task {
            await store.changeMembership(next, for: item.id)
            working = false
            if membership == next { changed(next) }
        }
    }

    private func save() {
        working = true
        Task {
            defer { working = false }
            if day != initialDay {
                await store.setDay(day, for: item.id)
                guard store.reading(for: item.id)?.dayIndex == day else {
                    if store.errorMessage == nil { error = "The reading changed. Reopen the plan and try again." }
                    return
                }
                initialDay = day
            }
            guard membership != .available else { return }
            do {
                if draft != reminders.configuration(for: item.id) {
                    try await reminders.save(draft, for: item.id)
                }
                await store.reconcileReminders()
                if let failure = reminders.errors[item.id] { error = failure }
                else { dismiss() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
