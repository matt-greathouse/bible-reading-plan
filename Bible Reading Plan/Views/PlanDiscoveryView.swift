import SwiftUI

private extension PlanTopic {
    var icon: (symbol: String, color: Color) {
        switch self {
        case .starting: ("sunrise", .orange)
        case .life: ("heart", .pink)
        case .books: ("book", ReadingPlanTheme.accent)
        case .people: ("person.2", .green)
        case .overview: ("book.closed", .purple)
        case .seasonal: ("sparkles", .orange)
        case .imported: ("square.and.arrow.down", ReadingPlanTheme.accent)
        }
    }
}

struct PlanDiscoveryView: View {
    let plans: [CatalogPlan]
    let state: ReadingPlanState
    @Binding var filter: PlanFilter
    let visible: Bool
    let preview: (CatalogPlan) -> Void
    @FocusState private var searching: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let matches = filter.results(in: plans)
        List {
            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search plans", text: $filter.search)
                        .accessibilityIdentifier("plan-search")
                        .focused($searching).submitLabel(.search).autocorrectionDisabled()
                    if !filter.search.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { filter.search = "" }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).frame(width: 44, height: 44)
                    }
                }
                .listRowBackground(ReadingPlanTheme.progressTrack.opacity(0.7))
            }
            Section {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { lengthButtons }.fixedSize(horizontal: true, vertical: false)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 180 : 120))]) {
                        lengthButtons
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if filter.browsingTopics && !matches.isEmpty { topics(matches) }
            else { results(matches) }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: visible) { _, showing in if !showing { searching = false } }
    }

    private var lengthButtons: some View {
        ForEach(PlanLength.allCases, id: \.self) { length in
            let selected = filter.length == length
            Button {
                searching = false
                filter.length = length
            } label: {
                Text(length.rawValue).font(.footnote.weight(.medium))
                    .padding(.horizontal, 10).frame(minHeight: 44)
                    .foregroundStyle(selected ? ReadingPlanTheme.background : ReadingPlanTheme.primaryText)
                    .background(selected ? ReadingPlanTheme.accent : ReadingPlanTheme.card, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func topics(_ items: [CatalogPlan]) -> some View {
        let groups = Dictionary(grouping: items, by: \.topic)
        return Section {
            ForEach(PlanTopic.allCases.filter { groups[$0] != nil }, id: \.self) { topic in
                Button {
                    searching = false
                    filter.destination = .topic(topic)
                } label: {
                    HStack {
                        Image(systemName: topic.icon.symbol).foregroundStyle(topic.icon.color)
                            .frame(width: 40, height: 40)
                            .background(topic.icon.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        Text(topic.rawValue).font(.body.weight(.semibold))
                        Spacer()
                        Text("\(groups[topic]?.count ?? 0)").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("topic-" + topic.rawValue)
            }
            .listRowBackground(ReadingPlanTheme.card)
        } header: {
            HStack {
                Text("Browse by topic").font(.title3.bold()).foregroundStyle(.primary)
                Spacer()
                Button("View all \(items.count)") {
                    searching = false
                    filter.destination = .all
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("all-plans")
            }
            .textCase(nil)
        }
    }

    @ViewBuilder private func results(_ items: [CatalogPlan]) -> some View {
        Section {
            Button("All topics", systemImage: "chevron.left") {
                searching = false
                filter = PlanFilter(length: filter.length)
            }
            Text("\(filter.title) (\(items.count))").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets())
        if items.isEmpty {
            ContentUnavailableView {
                Label("No matching plans", systemImage: "magnifyingglass")
            } description: {
                Text("Try another topic, search term, or plan length.")
            } actions: {
                Button("Clear search and filters") { filter = PlanFilter() }
            }
            .listRowBackground(Color.clear)
        }
        ForEach(items) { item in
            Section {
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.plan.name).font(.headline)
                    Text(item.duration).font(.subheadline).foregroundStyle(ReadingPlanTheme.secondaryText)
                    Text(item.summary).font(.callout).foregroundStyle(ReadingPlanTheme.secondaryText)
                    HStack {
                        Button("Preview plan \(Image(systemName: "chevron.right"))") {
                            searching = false
                            preview(item)
                        }
                        .accessibilityLabel("Preview \(item.plan.name)")
                        .accessibilityIdentifier("preview-" + item.id)
                        Spacer()
                        switch state.membership(of: item.id) {
                        case .active: Label("Active", systemImage: "checkmark")
                        case .paused: Label("Paused", systemImage: "pause")
                        case .available: EmptyView()
                        }
                    }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .listRowBackground(ReadingPlanTheme.card)
            }
        }
    }
}
