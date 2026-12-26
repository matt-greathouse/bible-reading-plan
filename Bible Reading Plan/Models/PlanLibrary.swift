import Foundation

enum PlanTopic: String, CaseIterable {
    case starting = "Getting Started"
    case life = "Life & Faith"
    case books = "Books of the Bible"
    case people = "People & Stories"
    case overview = "The Big Picture"
    case seasonal = "Seasonal"
    case imported = "Imported Plans"
}

enum PlanLength: String, CaseIterable {
    case any = "Any length"
    case week = "1–7 days"
    case month = "8–30 days"
    case longer = "31+ days"

    func includes(_ days: Int) -> Bool {
        switch self {
        case .any: true
        case .week: days <= 7
        case .month: (8...30).contains(days)
        case .longer: days > 30
        }
    }
}

extension CatalogPlan {
    var topic: PlanTopic {
        isImported ? .imported : (plan.category.flatMap(PlanTopic.init(rawValue:)) ?? .starting)
    }

    var summary: String {
        if let text = plan.shortDescription ?? plan.fullDescription { return text }
        guard let first = plan.days.first, let last = plan.days.last else { return "" }
        if plan.days.count == 1 { return "Read \(first.toString())." }
        return "Begin with \(first.toString()) and finish with \(last.toString())."
    }

    var duration: String {
        let count = plan.days.count
        return "\(count) \(count == 1 ? "day" : "days") · \(commitment)"
    }

    private var commitment: String {
        if let text = plan.dailyCommitment { return text }
        let counts = plan.days.map { $0.endChapter - $0.startChapter + 1 }
        guard let low = counts.min(), let high = counts.max() else { return "" }
        if low == high { return low == 1 ? "1 chapter a day" : "\(low) chapters a day" }
        return "\(low)–\(high) chapters a day"
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let fields = [plan.name, summary, plan.fullDescription ?? "", topic.rawValue, plan.category ?? ""]
        if fields.contains(where: { $0.localizedStandardContains(query) }) { return true }
        return Set(plan.days.map(\.book)).contains {
            (osisToUserFriendlyNames[$0] ?? $0).localizedStandardContains(query)
        }
    }
}

enum BrowseDestination: Equatable {
    case topics, all, topic(PlanTopic)
}

struct PlanFilter {
    var search = ""
    var length = PlanLength.any
    var destination = BrowseDestination.topics

    var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    var browsingTopics: Bool { destination == .topics && query.isEmpty }

    var title: String {
        if case .topic(let topic) = destination { return topic.rawValue }
        return query.isEmpty ? "All plans" : "Search results"
    }

    func results(in plans: [CatalogPlan]) -> [CatalogPlan] {
        let text = query
        return plans.filter { item in
            if case .topic(let topic) = destination, item.topic != topic { return false }
            return length.includes(item.plan.days.count) && item.matches(text)
        }
    }
}
