import SwiftUI

struct PlanSettingsView: View {
    @ObservedObject var store: ReadingPlanStore
    @AppStorage private var preferredBibleApp: String

    init(store: ReadingPlanStore) {
        self.store = store
        _preferredBibleApp = AppStorage(wrappedValue: BibleApp.migrate(in: store.preferences).rawValue,
                                        BibleApp.preferenceKey, store: store.preferences)
    }

    var body: some View {
        List {
            Section("Bible App") {
                Picker("Preferred Bible App", selection: $preferredBibleApp) {
                    ForEach(BibleApp.allCases) { app in Text(app.title).tag(app.rawValue) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("preferred-bible-app")
            }
            Section("iCloud Sync") {
                LabeledContent("Status", value: store.syncStatus)
                LabeledContent("Changes Pending", value: String(store.pendingCount))
                LabeledContent("Last Update", value: store.lastSuccessfulSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Never")
                if let failure = store.syncFailure {
                    Text(failure).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !store.loadErrors.isEmpty {
                Section("Plan Loading Errors") {
                    ForEach(store.loadErrors, id: \.self) { Text($0).font(.footnote) }
                }
            }
            if !store.state.unresolvedSelectedIDs.isEmpty || !store.state.unresolvedProgress.isEmpty {
                Section("Preserved Progress") {
                    Text("Some older plan IDs could not be matched uniquely. Original files and progress are backed up; they have not been assigned to another plan.")
                        .font(.footnote)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ReadingPlanTheme.background)
        .navigationTitle("Settings")
        .onChange(of: preferredBibleApp) { _, _ in Task { await store.reconcileReminders() } }
    }
}
