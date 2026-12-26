import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct PlanNotice: Identifiable {
    let id = UUID()
    let text: String
    let action: String?
    let perform: () -> Void
}

struct ReadingPlanSelectionView: View {
    @ObservedObject var store: ReadingPlanStore
    @ObservedObject private var reminders: ReadingReminderManager
    @State private var discover: Bool
    @State private var filter = PlanFilter()
    @State private var showingImporter = false
    @State private var sheet: CatalogPlan?
    @State private var notice: PlanNotice?
    @State private var focusPlan: String?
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
            PlanDetailSheet(store: store, item: item, previewing: discover) { membership in
                sheet = nil
                changed(item, to: membership)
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
        .task(id: notice?.id) {
            guard let notice else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, self.notice?.id == notice.id { self.notice = nil }
        }
    }

    private var myPlans: some View {
        ScrollViewReader { proxy in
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
                        heading("Active", count: active.count)
                        ForEach(active) { item in
                            planCard(item, paused: false).id(item.id)
                        }
                    }
                    if !paused.isEmpty {
                        heading("Paused", count: paused.count)
                        ForEach(paused) { item in planCard(item, paused: true).id(item.id) }
                    }
                    if !active.isEmpty {
                        Button { discover = true } label: {
                            Label("Find another plan", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    if store.uiTesting {
                        Button("Import Test Fixture") {
                            Task {
                                await store.importTestFixture()
                                showImports()
                            }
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
                .padding()
            }
            .onChange(of: focusPlan) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) }
                focusPlan = nil
            }
        }
    }

    private func heading(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Text("(\(count))").foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func planCard(_ item: CatalogPlan, paused: Bool) -> some View {
        if let reading = store.reading(for: item.id) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.plan.name).font(.headline)
                Text("Day \(reading.dayIndex + 1) of \(item.plan.days.count) · \(reading.day.toString())")
                    .font(.subheadline).foregroundStyle(ReadingPlanTheme.secondaryText)
                if !paused {
                    ProgressView(value: reading.progress)
                        .accessibilityLabel("Reading position")
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    if paused {
                        Button { resume(item) } label: {
                            Text("Resume").frame(minHeight: 44)
                        }
                            .accessibilityLabel("Resume \(item.plan.name)")
                            .accessibilityIdentifier("resume-" + item.id)
                    } else {
                        Label(reminders.summary(for: item.id), systemImage: "bell")
                            .font(.footnote).foregroundStyle(ReadingPlanTheme.secondaryText)
                            .accessibilityLabel("Reminder: \(reminders.summary(for: item.id))")
                    }
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Button { sheet = item } label: {
                        HStack {
                            Text("Manage")
                            Image(systemName: "chevron.right").font(.caption)
                        }.frame(minHeight: 44)
                    }
                    .accessibilityLabel("Manage \(item.plan.name)")
                    .accessibilityIdentifier("manage-" + item.id)
                }
                .font(.subheadline.weight(.semibold))
            }
            .planCardStyle()
        }
    }

    private func showImports() {
        filter = PlanFilter(topic: .imported)
        discover = true
    }

    private func resume(_ item: CatalogPlan) {
        Task {
            await store.changeMembership(.active, for: item.id)
            if store.state.membership(of: item.id) == .active { changed(item, to: .active) }
        }
    }

    private func changed(_ item: CatalogPlan, to membership: PlanMembership) {
        switch membership {
        case .active:
            notice = PlanNotice(text: discover ? "Added to My Plans" : "Plan resumed", action: "View") {
                discover = false
                focusPlan = item.id
            }
        case .paused:
            notice = PlanNotice(text: "Paused · Progress saved", action: "Undo") {
                if store.state.membership(of: item.id) == .paused { resume(item) }
            }
        case .available:
            notice = PlanNotice(text: "Removed from My Plans", action: nil, perform: {})
        }
        if let notice { UIAccessibility.post(notification: .announcement, argument: notice.text) }
    }

    @ViewBuilder private var feedback: some View {
        if let notice {
            HStack {
                Text(notice.text)
                Spacer()
                if let action = notice.action {
                    Button {
                        self.notice = nil
                        notice.perform()
                    } label: {
                        Text(action).fontWeight(.semibold).frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            .padding(.horizontal)
            .frame(minHeight: 52)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
        }
    }
}

extension View {
    func planCardStyle() -> some View {
        self.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ReadingPlanTheme.card, in: RoundedRectangle(cornerRadius: ReadingPlanTheme.cardCornerRadius))
            .overlay(RoundedRectangle(cornerRadius: ReadingPlanTheme.cardCornerRadius).stroke(ReadingPlanTheme.cardBorder))
    }
}

#Preview("Manage Plans") {
    NavigationStack { ReadingPlanSelectionView(store: .preview()) }
}
