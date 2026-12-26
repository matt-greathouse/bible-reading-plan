import Foundation
import CryptoKit

struct ReadingPlan: Codable, Equatable, Sendable {
    let id: Int
    let name: String
    let days: [Day]
    var category: String?
    var shortDescription: String?
    var fullDescription: String?
    var dailyCommitment: String?
}

extension ReadingPlan {
    static let previewPlans = [
        ReadingPlan(
            id: 1,
            name: "New Testament in a Year",
            days: [
                Day(book: "JHN", startChapter: 1, endChapter: 1),
                Day(book: "JHN", startChapter: 2, endChapter: 2),
                Day(book: "JHN", startChapter: 3, endChapter: 3)
            ]
        ),
        ReadingPlan(
            id: 2,
            name: "Psalms and Proverbs",
            days: [
                Day(book: "PSA", startChapter: 1, endChapter: 2),
                Day(book: "PRO", startChapter: 1, endChapter: 1),
                Day(book: "PSA", startChapter: 3, endChapter: 4)
            ]
        )
    ]
}

struct Day: Codable, Equatable, Sendable {
    let book: String
    let startChapter: Int
    let endChapter: Int
    func toString() -> String {
        let bookName = osisToUserFriendlyNames[book] ?? book
        return startChapter == endChapter ? "\(bookName) \(startChapter)" : "\(bookName) \(startChapter)–\(endChapter)"
    }
}

/// Import JSON retains integer IDs; runtime identity never depends on an imported ID.
struct CatalogPlan: Identifiable, Equatable, Sendable {
    let id: String
    let plan: ReadingPlan
    var isImported: Bool { id.hasPrefix("imported:") }
}

enum PlanError: LocalizedError {
    case invalidJSON, emptyImport, invalidPlan(String), storageUnavailable, invalidCloudRecord
    var errorDescription: String? {
        switch self {
        case .invalidJSON: return "Choose a JSON file containing a reading plan or an array of reading plans."
        case .emptyImport: return "The file contains no reading plans."
        case .invalidPlan(let reason): return reason
        case .storageUnavailable: return "Shared reading-plan storage is unavailable. Please reopen the app."
        case .invalidCloudRecord: return "An iCloud reading plan could not be verified. Your local copy was preserved."
        }
    }
}

enum PlanCodec {
    static func bundledPlans() throws -> [ReadingPlan] {
        guard let url = Bundle.main.url(forResource: "ReadingPlans", withExtension: "json") else {
            throw PlanError.storageUnavailable
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> [ReadingPlan] {
        let decoder = JSONDecoder()
        let plans: [ReadingPlan]
        if let array = try? decoder.decode([ReadingPlan].self, from: data) {
            plans = array
        } else if let single = try? decoder.decode(ReadingPlan.self, from: data) {
            plans = [single]
        } else { throw PlanError.invalidJSON }
        guard !plans.isEmpty else { throw PlanError.emptyImport }
        return try plans.map(normalize)
    }

    static func normalize(_ plan: ReadingPlan) throws -> ReadingPlan {
        let name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PlanError.invalidPlan("A reading plan needs a name.") }
        guard !plan.days.isEmpty else { throw PlanError.invalidPlan("“\(name)” contains no readings.") }
        let days = try plan.days.map { day in
            let rawBook = day.book.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            // Older bundled/imported files sometimes used the full name (for example “Jude”).
            let book = osisToUserFriendlyNames[rawBook] != nil ? rawBook :
                osisToUserFriendlyNames.first(where: { $0.value.uppercased() == rawBook })?.key ?? rawBook
            guard osisToUserFriendlyNames[book] != nil else {
                throw PlanError.invalidPlan("“\(name)” uses an unknown book code: \(day.book).")
            }
            guard day.startChapter >= 1, day.endChapter >= day.startChapter else {
                throw PlanError.invalidPlan("“\(name)” has an invalid chapter range.")
            }
            return Day(book: book, startChapter: day.startChapter, endChapter: day.endChapter)
        }
        func trimmed(_ value: String?) -> String? {
            guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        return ReadingPlan(id: plan.id, name: name, days: days, category: trimmed(plan.category),
                           shortDescription: trimmed(plan.shortDescription), fullDescription: trimmed(plan.fullDescription),
                           dailyCommitment: trimmed(plan.dailyCommitment))
    }

    static func importedID(for plan: ReadingPlan) throws -> String {
        struct Content: Encodable { let name: String; let days: [Day] }
        let normalized = try normalize(plan)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Content(name: normalized.name, days: normalized.days))
        return "imported:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum PlanMembership: Sendable {
    case available, active, paused
}

struct ReadingPlanState: Codable, Equatable, Sendable {
    var selectedPlanIDs: [String] = []
    var progressByPlan: [String: Int] = [:]
    var lastAdvancedReadingDay: String?
    // Unresolvable integer IDs are device-local: never guess which import they meant.
    var unresolvedSelectedIDs: [Int] = []
    var unresolvedProgress: [Int: Int] = [:]

    // Only active plans advance. Retaining a day (including day zero) records a pause
    // without changing the shared app/widget snapshot or the iCloud state format.
    func membership(of id: String) -> PlanMembership {
        if selectedPlanIDs.contains(id) { return .active }
        return progressByPlan[id] == nil ? .available : .paused
    }

    @discardableResult
    mutating func setMembership(_ next: PlanMembership, for id: String) -> Bool {
        let current = membership(of: id)
        guard current != next else { return false }
        switch next {
        case .active:
            selectedPlanIDs.append(id)
            if current == .available { progressByPlan[id] = 0 }
        case .paused:
            guard current == .active else { return false }
            selectedPlanIDs.removeAll { $0 == id }
            if progressByPlan[id] == nil { progressByPlan[id] = 0 }
        case .available:
            selectedPlanIDs.removeAll { $0 == id }
            progressByPlan[id] = nil
        }
        return true
    }
}

struct StateEnvelope: Codable, Equatable, Sendable {
    var state = ReadingPlanState()
    var modifiedAt = Date(timeIntervalSince1970: 0)
}

struct ImportedPlanRecord: Codable, Equatable, Sendable {
    var id: String
    var plan: ReadingPlan?
    var deleted: Bool
    var modifiedAt: Date
    var pending: Bool
}

struct ReadingPlanSnapshot: Codable, Equatable, Sendable {
    var version = 2
    var envelope = StateEnvelope()
    var statePending = false
    var imports: [String: ImportedPlanRecord] = [:]
    var loadErrors: [String] = []
    var migratedSources: [String] = []
    var legacyAliases: [Int: [String]] = [:]
    var lastSuccessfulSync: Date?

    var pendingCount: Int { imports.values.filter(\.pending).count + (statePending ? 1 : 0) }
    func catalog(bundled: [ReadingPlan]) -> [CatalogPlan] {
        var seen = Set<String>()
        let builtIn = bundled.compactMap { plan -> CatalogPlan? in
            let id = "bundled:\(plan.id)"
            return seen.insert(id).inserted ? CatalogPlan(id: id, plan: plan) : nil
        }
        let custom = imports.values.filter { !$0.deleted }.sorted { $0.id < $1.id }.compactMap { record in
            record.plan.map { CatalogPlan(id: record.id, plan: $0) }
        }
        return builtIn + custom
    }
}

enum DailyProgress {
    static func dayIdentifier(_ date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // The identifiers already represent local dates. Compare them in a fixed zone
    // so neither the time of day nor a daylight saving transition affects the count.
    private static func civilDate(_ identifier: String, calendar: Calendar) -> Date? {
        let parts = identifier.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), (1...9999).contains(year),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              dayIdentifier(date, calendar: calendar) == identifier else { return nil }
        return date
    }

    static func advance(_ state: inout ReadingPlanState, catalog: [CatalogPlan], now: Date, calendar: Calendar) {
        let today = dayIdentifier(now, calendar: calendar)
        guard state.lastAdvancedReadingDay != today else { return }
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let previous = state.lastAdvancedReadingDay,
              let start = civilDate(previous, calendar: civil),
              let end = civilDate(today, calendar: civil) else {
            // Seed new installs or repair an unreadable checkpoint without guessing a gap.
            state.lastAdvancedReadingDay = today
            return
        }
        // A delayed app or widget request must never move the checkpoint backward.
        guard let elapsed = civil.dateComponents([.day], from: start, to: end).day, elapsed > 0 else { return }

        func advanced(_ index: Int?, limit: Int = .max) -> Int {
            let current = min(max(0, index ?? 0), limit)
            return current + min(elapsed, limit - current)
        }
        for id in Set(state.selectedPlanIDs) {
            // Keep counting while an import downloads. The repository clamps it on arrival.
            let count = catalog.first { $0.id == id }?.plan.days.count
            state.progressByPlan[id] = advanced(state.progressByPlan[id], limit: count.map { max(0, $0 - 1) } ?? .max)
        }
        for id in Set(state.unresolvedSelectedIDs) {
            state.unresolvedProgress[id] = advanced(state.unresolvedProgress[id])
        }
        state.lastAdvancedReadingDay = today
    }
}

struct ReadingSnapshot: Equatable, Sendable {
    let plan: ReadingPlan
    let dayIndex: Int
    var day: Day { plan.days[dayIndex] }
    var progress: Double { Double(dayIndex + 1) / Double(plan.days.count) }

    static func resolve(id: String, state: ReadingPlanState, catalog: [CatalogPlan]) -> ReadingSnapshot? {
        guard let plan = catalog.first(where: { $0.id == id })?.plan, !plan.days.isEmpty else { return nil }
        let index = min(max(0, state.progressByPlan[id] ?? 0), plan.days.count - 1)
        return ReadingSnapshot(plan: plan, dayIndex: index)
    }

    /// Calculate upcoming readings without committing future progress to shared storage.
    static func schedule(id: String, state: ReadingPlanState, catalog: [CatalogPlan],
                         startingAt now: Date, calendar: Calendar, daysAhead: Int) -> [(date: Date, reading: ReadingSnapshot)] {
        var projected = state
        var date = now
        var readings: [(date: Date, reading: ReadingSnapshot)] = []
        for _ in 0...max(0, daysAhead) {
            DailyProgress.advance(&projected, catalog: catalog, now: date, calendar: calendar)
            guard let reading = resolve(id: id, state: projected, catalog: catalog) else { break }
            readings.append((date, reading))
            guard reading.dayIndex < reading.plan.days.count - 1,
                  let next = calendar.dateInterval(of: .day, for: date)?.end else { break }
            date = next
        }
        return readings
    }
}

/// Shared by app and widget; imported IDs must be encoded as query values, not URL paths.
enum ReadingRoute {
    static func url(planID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "biblereadingplan"
        components.host = "reading"
        components.queryItems = [URLQueryItem(name: "planID", value: planID)]
        return components.url
    }
    static func planID(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "biblereadingplan", components.host == "reading",
              let id = components.queryItems?.first(where: { $0.name == "planID" })?.value,
              !id.isEmpty else { return nil }
        return id
    }
}
