import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum PlanNotice: Equatable {
    case added(String), resumed(String), paused(String), removed

    var text: String {
        switch self {
        case .added: "Added to My Plans"
        case .resumed: "Plan resumed"
        case .paused: "Paused · Progress saved"
        case .removed: "Removed from My Plans"
        }
    }
}

struct ReadingPlanSelectionView: View {
    @ObservedObject var store: ReadingPlanStore
    @ObservedObject private var reminders: ReadingReminderManager
    @State private var discover: Bool
    @State private var filter = PlanFilter()
    @State private var showingImporter = false
    @State private var sheet: CatalogPlan?
    @State private var notice: PlanNotice?
    @State private var position = ScrollPosition(idType: String.self)
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(store: ReadingPlanStore, discover: Bool = false) {
        self.store = store
        reminders = store.reminders
        _discover = State(initialValue: discover)
    }

    private var needsAttention: Bool {
        !store.loadErrors.isEmpty || !store.state.unresolvedSelectedIDs.isEmpty ||
        !store.state.unresolvedProgress.isEmpty ||
        store.state.selectedPlanIDs.contains { store.reading(for: $0) == nil }
    }

    var body: some View {
        VStack(spacing: 6) {
            Picker("Plan library", selection: $discover) {
                Text("My Plans").tag(false)
                Text("Discover Plans").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 6)
            if needsAttention {
                NavigationLink {
                    PlanSettingsView(store: store)
                } label: {
                    Label("Some plans need attention. Check Settings.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).frame(minHeight: 44)
                }
            }
            // Keep both scroll views mounted so switching tabs preserves the reader's place.
            ZStack {
                myPlans
                    .opacity(discover ? 0 : 1)
                    .allowsHitTesting(!discover)
                    .accessibilityHidden(discover)
                PlanDiscoveryView(plans: store.plans, state: store.state, filter: $filter,
                                  visible: discover, preview: { sheet = $0 })
                    .opacity(discover ? 1 : 0)
                    .allowsHitTesting(discover)
                    .accessibilityHidden(!discover)
            }
        }
        .background(ReadingPlanTheme.background)
        .navigationTitle("Manage Plans")
        .tint(ReadingPlanTheme.accent)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showingImporter = true } label: {
                    Label("Import Reading Plan", systemImage: "square.and.arrow.down")
                }
                NavigationLink {
                    PlanSettingsView(store: store)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("plan-settings")
            }
        }
        .sheet(item: $sheet) { item in
            PlanDetailSheet(store: store, item: item, previewing: discover) { next in
                await change(next, for: item.id)
            }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                Task {
                    await store.importPlan(from: url)
                    if store.errorMessage == nil { showImports() }
                }
            case .failure(let error): store.errorMessage = error.localizedDescription
            }
        }
        .safeAreaInset(edge: .bottom) { feedback }
        .task(id: notice) {
            guard let notice else { return }
            UIAccessibility.post(notification: .announcement, argument: notice.text)
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self.notice = nil }
        }
    }

    private var myPlans: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                let active = store.state.selectedPlanIDs.compactMap { id in store.plans.first { $0.id == id } }
                let paused = store.plans.filter { store.state.membership(of: $0.id) == .paused }
                if active.isEmpty {
                    ContentUnavailableView {
                        Label("No active plans", systemImage: "book")
                    } description: {
                        Text("Choose a plan to see its readings on Today.")
                    } actions: {
                        Button("Discover Plans") { discover = true }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                } else {
                    section("Active", items: active, paused: false)
                }
                if !paused.isEmpty { section("Paused", items: paused, paused: true) }
                if !active.isEmpty {
                    Button { discover = true } label: {
                        Label("Find another plan", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                if store.uiTesting {
                    Button("Import Test Fixture") {
                        Task { await store.importTestFixture(); showImports() }
                    }
                    .accessibilityIdentifier("import-test-fixture")
                    Button("Open Test Reading Route") {
                        if let id = store.state.selectedPlanIDs.last, let url = ReadingRoute.url(planID: id) {
                            ReadingRouteHandler.shared.open(url: url)
                        }
                    }
                    .accessibilityIdentifier("open-test-reading-route")
                }
            }
            .scrollTargetLayout()
            .padding()
        }
        .scrollPosition($position)
    }

    @ViewBuilder private func section(_ title: String, items: [CatalogPlan], paused: Bool) -> some View {
        Text("\(title) (\(items.count))").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        ForEach(items) { item in
            if let reading = store.reading(for: item.id) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.plan.name).font(.headline)
                    Text("Day \(reading.dayIndex + 1) of \(item.plan.days.count) · \(reading.day.toString())")
                        .font(.subheadline).foregroundStyle(ReadingPlanTheme.secondaryText)
                    if !paused { ProgressView(value: reading.progress).accessibilityLabel("Reading position") }
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        if paused {
                            Button { Task { await change(.active, for: item.id) } } label: {
                                Text("Resume").frame(minHeight: 44)
                            }
                            .accessibilityLabel("Resume \(item.plan.name)")
                            .accessibilityIdentifier("resume-" + item.id)
                        } else {
                            let schedule = reminders.summary(for: item.id)
                            Label(schedule, systemImage: "bell")
                                .font(.footnote).foregroundStyle(ReadingPlanTheme.secondaryText)
                                .accessibilityLabel("Reminder: \(schedule)")
                        }
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button { sheet = item } label: {
                            Text("Manage \(Image(systemName: "chevron.right"))").frame(minHeight: 44)
                        }
                        .accessibilityLabel("Manage \(item.plan.name)")
                        .accessibilityIdentifier("manage-" + item.id)
                    }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 5)
                .background(ReadingPlanTheme.card, in: RoundedRectangle(cornerRadius: ReadingPlanTheme.cardCornerRadius))
                .id(item.id)
            }
        }
    }

    private func showImports() {
        filter = PlanFilter(destination: .topic(.imported))
        discover = true
    }

    private func change(_ next: PlanMembership, for id: String) async {
        let previous = store.state.membership(of: id)
        guard previous != next, store.plans.contains(where: { $0.id == id }) else { return }
        await store.changeMembership(next, for: id)
        guard store.state.membership(of: id) == next else { return }
        sheet = nil
        switch next {
        case .active: notice = previous == .paused ? .resumed(id) : .added(id)
        case .paused: notice = .paused(id)
        case .available: notice = .removed
        }
    }

    @ViewBuilder private var feedback: some View {
        if let notice {
            HStack {
                Text(notice.text)
                Spacer()
                switch notice {
                case .paused(let id):
                    Button("Undo") {
                        self.notice = nil
                        if store.state.membership(of: id) == .paused { Task { await change(.active, for: id) } }
                    }
                case .added(let id), .resumed(let id):
                    Button("View") {
                        self.notice = nil
                        discover = false
                        withAnimation(reduceMotion ? nil : .default) { position.scrollTo(id: id, anchor: .center) }
                    }
                case .removed: EmptyView()
                }
            }
            .padding(.horizontal)
            .frame(minHeight: 52)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
        }
    }
}

#Preview("Manage Plans") {
    NavigationStack { ReadingPlanSelectionView(store: .preview()) }
}
