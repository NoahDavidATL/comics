import XCTest

final class SharedIssueRowsTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Comics").appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func section(_ text: String, from start: String, to end: String) throws -> String {
        let a = try XCTUnwrap(text.range(of: start))
        let b = try XCTUnwrap(text.range(of: end, range: a.upperBound..<text.endIndex))
        return String(text[a.lowerBound..<b.lowerBound])
    }

    func testCuratedAndEventRowsUseSharedIssueRow() throws {
        let curated = try source("NativeCuratedOrderView.swift")
        let explore = try source("NativeExploreView.swift")
        let rows = [
            try section(curated, from: "private func rowView(_ row: KHCoRow)", to: "\n    }\n\n}"),
            try section(explore, from: "private func coRowView(_ row: KHCoRow)", to: "private var eventsBody"),
            try section(explore, from: "private var partsList", to: "// MARK: - Characters / topics shelves")
        ]
        for row in rows {
            XCTAssertTrue(row.contains("KHIssueListRow("))
            XCTAssertFalse(row.contains("KHFA.check"))
            XCTAssertFalse(row.contains("chevron.right"))
        }
    }

    func testSharedRowHasCoverBarsAndOrderedActions() throws {
        let shared = try source("KHIssueRowActions.swift")
        let row = try section(shared, from: "struct KHIssueRowBlock: View", to: "/// Shared expansion state")
        XCTAssertTrue(row.contains("KHReadBar(path: book.path, height: 4)"))
        XCTAssertTrue(row.contains("Button { toggleInfo() } label: { rowBody }"))
        let add = try XCTUnwrap(row.range(of: "KHActionIcon.add.glyph"))
        let download = try XCTUnwrap(row.range(of: "KHActionIcon.download.glyph"))
        let info = try XCTUnwrap(row.range(of: "KHActionIcon.details.glyph"))
        let icons = try source("KHActionIcons.swift")
        XCTAssertTrue(icons.contains("case .add: return KHFA.plus"))
        XCTAssertTrue(icons.contains("case .download: return KHFA.arrowDown"))
        XCTAssertTrue(icons.contains("case .details: return KHFA.info"))
        XCTAssertLessThan(add.lowerBound, download.lowerBound)
        XCTAssertLessThan(download.lowerBound, info.lowerBound)

        let bar = try section(shared, from: "struct KHReadBar: View", to: "/// NEW: released within the past 30 days")
        XCTAssertTrue(bar.contains("0x34"))
        XCTAssertTrue(bar.contains("0xC9"))
    }
}
