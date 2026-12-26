import Foundation
import XCTest
@testable import Bible_Reading_Plan

final class PlanLibraryTests: XCTestCase {
    private func library() throws -> [CatalogPlan] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "ReadingPlans", withExtension: "json"))
        let plans = try PlanCodec.decode(Data(contentsOf: url))
        return ReadingPlanSnapshot().catalog(bundled: plans)
    }

    func testCatalogMetadataAndReadings() throws {
        let all = try library()
        XCTAssertEqual(all.map(\.plan.id), Array(1...24))
        XCTAssertEqual(all.map(\.plan.days.count),
                       [364,365,7,3,4,16,7,7,7,14,10,14,31,28,150,21,5,10,14,14,30,8,25,7])
        XCTAssertEqual(PlanTopic.allCases.map { topic in all.filter { $0.topic == topic }.count }, [4,6,5,3,3,3,0])
        let chapterCounts = [
            "GEN":50, "EXO":40, "LEV":27, "NUM":36, "DEU":34, "JOS":24, "JDG":21, "RUT":4,
            "1SA":31, "2SA":24, "1KI":22, "2KI":25, "1CH":29, "2CH":36, "EZR":10, "NEH":13,
            "EST":10, "JOB":42, "PSA":150, "PRO":31, "ECC":12, "SNG":8, "ISA":66, "JER":52,
            "LAM":5, "EZK":48, "DAN":12, "HOS":14, "JOL":3, "AMO":9, "OBA":1, "JON":4,
            "MIC":7, "NAM":3, "HAB":3, "ZEP":3, "HAG":2, "ZEC":14, "MAL":4, "MAT":28,
            "MRK":16, "LUK":24, "JHN":21, "ACT":28, "ROM":16, "1CO":16, "2CO":13, "GAL":6,
            "EPH":6, "PHP":4, "COL":4, "1TH":5, "2TH":3, "1TI":6, "2TI":4, "TIT":3, "PHM":1,
            "HEB":13, "JAS":5, "1PE":5, "2PE":3, "1JN":5, "2JN":1, "3JN":1, "JUD":1, "REV":22
        ]
        for item in all {
            XCTAssertEqual(item.plan.category, item.topic.rawValue)
            XCTAssertNotNil(item.plan.dailyCommitment)
            XCTAssertNotNil(item.plan.shortDescription)
            XCTAssertNotNil(item.plan.fullDescription)
            for day in item.plan.days {
                XCTAssertLessThanOrEqual(day.endChapter, try XCTUnwrap(chapterCounts[day.book]), day.toString())
            }
        }
    }

    func testSearchAndLengthFilters() throws {
        let all = try library()
        var filter = PlanFilter(length: .week, topic: .life)
        XCTAssertEqual(filter.results(in: all).map(\.plan.id), [7,8,9])
        filter.search = "  FORGOTTEN "
        XCTAssertEqual(filter.results(in: all).map(\.plan.id), [7])
        filter.search = "Philippians"
        XCTAssertEqual(filter.results(in: all).map(\.plan.id), [8])
        filter.search = "no match for this"
        XCTAssertTrue(filter.results(in: all).isEmpty)
        XCTAssertEqual(PlanLength.allCases.map { PlanFilter(length: $0).results(in: all).count }, [24,8,12,4])
    }

    func testImportedPresentationAndIdentity() throws {
        let original = ReadingPlan.previewPlans[0]
        let id = try PlanCodec.importedID(for: original)
        let item = CatalogPlan(id: id, plan: original)
        XCTAssertEqual(item.topic, .imported)
        XCTAssertEqual(item.duration, "3 days · 1 chapter a day")
        XCTAssertTrue(item.summary.contains("John 1"))
        var described = original
        described.category = "Custom"
        described.shortDescription = "  A short introduction  "
        described.fullDescription = "A longer introduction."
        described.dailyCommitment = "One reading"
        let decoded = try XCTUnwrap(PlanCodec.decode(JSONEncoder().encode(described)).first)
        XCTAssertEqual(decoded.shortDescription, "A short introduction")
        XCTAssertEqual(try PlanCodec.importedID(for: decoded), id)
        XCTAssertEqual(CatalogPlan(id: id, plan: decoded).topic, .imported)
    }

    func testPausedStatePersistsSyncsAndSkipsAdvancement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let plans = ReadingPlan.previewPlans
        let repo = ReadingPlanRepository(directory: directory, bundled: plans)
        let id = "bundled:1"
        let other = "bundled:2"
        let now = Date()
        _ = try repo.advance(now: now)
        _ = try repo.updateState {
            $0.setMembership(.active, for: id)
            $0.setMembership(.active, for: other)
            $0.progressByPlan[id] = 1
            $0.setMembership(.paused, for: id)
        }
        let reopened = ReadingPlanRepository(directory: directory, bundled: plans)
        let snapshot = try reopened.advance(now: now.addingTimeInterval(90000))
        XCTAssertEqual(snapshot.envelope.state.selectedPlanIDs, [other])
        XCTAssertEqual(snapshot.envelope.state.progressByPlan, [id: 1, other: 1])
        let remote = ReadingPlanRepository(directory: directory.appendingPathComponent("remote"), bundled: plans)
        let synced = try remote.merge(state: snapshot.envelope)
        XCTAssertEqual(synced.envelope.state.membership(of: id), .paused)
        let resumed = try remote.updateState { $0.setMembership(.active, for: id) }
        XCTAssertEqual(resumed.envelope.state.selectedPlanIDs, [other, id])
        XCTAssertEqual(resumed.envelope.state.progressByPlan[id], 1)
        let reset = try remote.updateState {
            $0.setMembership(.available, for: id)
            $0.setMembership(.active, for: id)
            $0.setMembership(.paused, for: id)
        }
        XCTAssertEqual(reset.envelope.state.membership(of: id), .paused)
        XCTAssertEqual(reset.envelope.state.progressByPlan[id], 0)
    }

    func testNewBundledIDsNeverClaimLegacyProgress() throws {
        let suite = "Migration." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: dir)
        }
        prefs.set("[3]", forKey: "selectedPlans")
        prefs.set("{\"3\":4}", forKey: "progressByPlan")
        let repo = ReadingPlanRepository(directory: dir, bundled: try library().map(\.plan), legacyDefaults: prefs)
        let state = try repo.load().envelope.state
        XCTAssertEqual(state.unresolvedSelectedIDs, [3])
        XCTAssertEqual(state.unresolvedProgress, [3:4])
        XCTAssertEqual(state.membership(of: "bundled:3"), .available)
    }
}
