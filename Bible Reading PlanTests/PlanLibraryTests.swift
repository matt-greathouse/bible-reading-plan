import Foundation
import XCTest
@testable import Bible_Reading_Plan

final class PlanLibraryTests: XCTestCase {
    private func library() throws -> [CatalogPlan] {
        let plans = try PlanCodec.bundledPlans()
        XCTAssertEqual(plans.count, Set(plans.map(\.id)).count)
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
        let queries = [("", [7, 8, 9]), ("  FORGOTTEN ", [7]), ("Philippians", [8]), ("no match", [])]
        for (query, ids) in queries {
            let filter = PlanFilter(search: query, length: .week, destination: .topic(.life))
            XCTAssertEqual(filter.results(in: all).map(\.plan.id), ids, query)
        }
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
}
