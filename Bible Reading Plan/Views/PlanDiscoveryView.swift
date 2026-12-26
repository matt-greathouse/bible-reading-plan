import SwiftUI

private extension PlanTopic {
    var symbol: String {
        switch self {
        case .starting: "sunrise"
        case .life: "heart"
        case .books: "book"
        case .people: "person.2"
        case .overview: "book.closed"
        case .seasonal: "sparkles"
        case .imported: "square.and.arrow.down"
        }
    }

    var color: Color {
        switch self {
        case .starting, .seasonal: .orange
        case .life: .pink
        case .books, .imported: ReadingPlanTheme.accent
        case .people: .green
        case .overview: .purple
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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                searchField
                lengths
                let matches = filter.results(in: plans)
                if filter.browsingTopics && !matches.isEmpty {
                    topics(matches)
                } else {
                    results(matches)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: visible) { _, showing in
            if !showing { searching = false }
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search plans", text: $filter.search)
                .accessibilityIdentifier("plan-search")
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { searching = false }
            if !filter.search.isEmpty {
                Button { filter.search = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(ReadingPlanTheme.progressTrack.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    }

    private var lengths: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { lengthButtons }
                .fixedSize(horizontal: true, vertical: false)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 180 : 120))]) {
                lengthButtons
            }
        }
    }

    private var lengthButtons: some View {
        ForEach(PlanLength.allCases, id: \.self) { length in
            let selected = filter.length == length
            Button {
                searching = false
                filter.length = length
            } label: {
                Text(length.rawValue)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .foregroundStyle(selected ? ReadingPlanTheme.background : ReadingPlanTheme.primaryText)
                    .background(selected ? ReadingPlanTheme.accent : ReadingPlanTheme.card, in: Capsule())
                    .overlay(Capsule().stroke(selected ? Color.clear : ReadingPlanTheme.cardBorder))
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    @ViewBuilder private func topics(_ items: [CatalogPlan]) -> some View {
        let groups = Dictionary(grouping: items, by: \.topic)
        let available = PlanTopic.allCases.filter { groups[$0] != nil }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text("Browse by topic").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if !typeSize.isAccessibilitySize { Spacer() }
            Button("View all \(items.count)") {
                searching = false
                filter.showAll = true
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
            .accessibilityIdentifier("all-plans")
        }
        VStack(spacing: 0) {
            ForEach(available, id: \.self) { topic in
                if topic != available.first { Divider() }
                Button {
                    searching = false
                    filter.topic = topic
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: topic.symbol)
                            .foregroundStyle(topic.color)
                            .frame(width: 40, height: 40)
                            .background(topic.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        Text(topic.rawValue).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text("\(groups[topic]?.count ?? 0)").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("topic-" + topic.rawValue)
            }
        }
        .background(ReadingPlanTheme.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(ReadingPlanTheme.cardBorder))
    }

    @ViewBuilder private func results(_ items: [CatalogPlan]) -> some View {
        Button {
            searching = false
            filter = PlanFilter(length: filter.length)
        } label: {
            Label("All topics", systemImage: "chevron.left").frame(minHeight: 44)
        }
        let title = filter.topic?.rawValue ?? (filter.query.isEmpty ? "All plans" : "Search results")
        Text("\(title) (\(items.count))").font(.title3.bold()).accessibilityAddTraits(.isHeader)
        if items.isEmpty {
            ContentUnavailableView {
                Label("No matching plans", systemImage: "magnifyingglass")
            } description: {
                Text("Try another topic, search term, or plan length.")
            } actions: {
                Button("Clear search and filters") {
                    searching = false
                    filter = PlanFilter()
                }.frame(minHeight: 44)
            }
        }
        ForEach(items) { item in
            VStack(alignment: .leading, spacing: 7) {
                Text(item.plan.name).font(.headline)
                Text(item.duration).font(.subheadline).foregroundStyle(ReadingPlanTheme.secondaryText)
                Text(item.summary).font(.callout).foregroundStyle(ReadingPlanTheme.secondaryText)
                HStack {
                    Button {
                        searching = false
                        preview(item)
                    } label: {
                        HStack {
                            Text("Preview plan")
                            Image(systemName: "chevron.right").font(.caption)
                        }.frame(minHeight: 44)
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
                .font(.subheadline.weight(.semibold))
            }
            .planCardStyle()
        }
    }
}
