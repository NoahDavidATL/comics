import XCTest

final class ParityStep2Tests: XCTestCase {
    // MARK: Long-press menus

    func testSeriesCardMenuLabels() {
        XCTAssertEqual(khSeriesCardMenuLabels(bookCount: 12),
                       ["Open", "Mark All as Read", "Mark All as Unread", "Rate"])
        XCTAssertEqual(khSeriesCardMenuLabels(bookCount: 1),
                       ["Open", "Mark as Read", "Mark as Unread", "Rate"])
    }

    func testBookCardMenuLabels() {
        XCTAssertEqual(khBookCardMenuLabels(inContinue: false),
                       ["Open", "Mark as Read", "Mark as Unread", "Rate"])
        XCTAssertEqual(khBookCardMenuLabels(inContinue: true),
                       ["Open", "Mark as Read", "Mark as Unread", "Remove", "Rate"])
    }

    func testMarkAllUnreadNeedsConfirmOnlyForMultiBook() {
        XCTAssertTrue(khSeriesMenuConfirmsUnread(bookCount: 2))
        XCTAssertFalse(khSeriesMenuConfirmsUnread(bookCount: 1))
    }

    // MARK: Follow → push

    func testPushSubBodyMatchesWeb() {
        let body = khPushSubBody(token: "abc", follows: [["id": "7"]],
                                 creators: ["Todd Nauck"], chars: [], locs: [], series: ["Marvel/X"])
        XCTAssertEqual(body["apns"] as? String, "abc")
        XCTAssertEqual((body["follows"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual(body["creators"] as? [String], ["Todd Nauck"])
        XCTAssertEqual(body["series"] as? [String], ["Marvel/X"])
        XCTAssertNotNil(body["chars"])
        XCTAssertNotNil(body["locs"])
    }

    func testFollowAsksPushOnlyWhenTurningOn() {
        XCTAssertTrue(khFollowShouldAskPush(wasOn: false, isOn: true))
        XCTAssertFalse(khFollowShouldAskPush(wasOn: true, isOn: false))
        XCTAssertFalse(khFollowShouldAskPush(wasOn: true, isOn: true))
    }

    // MARK: Progress queue

    private func body(_ path: String, page: Int, seq: Int) -> [String: Any] {
        ["id": "id:1", "path": path, "title": "T", "page": page, "panel": 0,
         "rect": NSNull(), "finished": false, "pages": 20, "mode": "page",
         "sid": "s1", "seq": seq]
    }

    func testQueueKeepsNewestSavePerPath() {
        var q: [String: KHPendingProgress] = [:]
        q = khProgressQueuePut(q, body: body("a", page: 3, seq: 1), at: 1000)
        q = khProgressQueuePut(q, body: body("a", page: 5, seq: 2), at: 2000)
        q = khProgressQueuePut(q, body: body("b", page: 1, seq: 3), at: 1500)
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q["a"]?.page, 5)
        XCTAssertEqual(khProgressQueueOrdered(q).map { $0.path }, ["b", "a"])
    }

    func testQueueClearOnlyRemovesSentSave() {
        var q: [String: KHPendingProgress] = [:]
        q = khProgressQueuePut(q, body: body("a", page: 5, seq: 4), at: 1000)
        XCTAssertEqual(khProgressQueueClear(q, path: "a", seq: 3).count, 1)
        XCTAssertEqual(khProgressQueueClear(q, path: "a", seq: 4).count, 0)
    }

    func testQueueSurvivesCodableRoundTrip() throws {
        var q: [String: KHPendingProgress] = [:]
        q = khProgressQueuePut(q, body: body("a", page: 5, seq: 4), at: 1000)
        let data = try JSONEncoder().encode(q)
        let back = try JSONDecoder().decode([String: KHPendingProgress].self, from: data)
        XCTAssertEqual(back, q)
        let any = back["a"]!.body.mapValues { $0.any }
        XCTAssertEqual(any["page"] as? Int, 5)
        XCTAssertTrue(any["rect"] is NSNull)
        XCTAssertEqual(any["finished"] as? Bool, false)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(any))
    }

    func testQueueDropsEntriesOlderThanAWeek() {
        var q: [String: KHPendingProgress] = [:]
        q = khProgressQueuePut(q, body: body("old", page: 1, seq: 1), at: 0)
        let week = 7.0 * 86_400_000
        q = khProgressQueuePut(q, body: body("new", page: 1, seq: 2), at: week + 10)
        XCTAssertNil(q["old"])
        XCTAssertNotNil(q["new"])
    }

    func testPostSettledRule() {
        XCTAssertTrue(khProgressPostSettled(status: 200))
        XCTAssertTrue(khProgressPostSettled(status: 400))
        XCTAssertFalse(khProgressPostSettled(status: 403))
        XCTAssertFalse(khProgressPostSettled(status: 429))
        XCTAssertFalse(khProgressPostSettled(status: 503))
        XCTAssertFalse(khProgressPostSettled(status: nil))
    }

    func testReplayConflictRule() {
        // No server copy: send.
        XCTAssertTrue(khQueuedProgressShouldSend(queuedPage: 3, queuedAt: 100, serverPage: nil,
                                                 serverFinished: false, serverUpdatedAt: nil))
        // Server copy is newer: the server wins, whether further or earlier.
        XCTAssertFalse(khQueuedProgressShouldSend(queuedPage: 3, queuedAt: 100, serverPage: 9,
                                                  serverFinished: false, serverUpdatedAt: 200))
        XCTAssertFalse(khQueuedProgressShouldSend(queuedPage: 9, queuedAt: 100, serverPage: 3,
                                                  serverFinished: false, serverUpdatedAt: 200))
        // Queued save is newer than the server copy: latest wins, even if earlier page.
        XCTAssertTrue(khQueuedProgressShouldSend(queuedPage: 2, queuedAt: 300, serverPage: 9,
                                                 serverFinished: false, serverUpdatedAt: 200))
        // A tie keeps the server copy, as on the web.
        XCTAssertFalse(khQueuedProgressShouldSend(queuedPage: 20, queuedAt: 200, serverPage: 20,
                                                  serverFinished: true, serverUpdatedAt: 200))
    }

    func testQueueDoesNotClearNewSessionSaveWithLowerSequence() throws {
        var q = khProgressQueuePut([:], body: body("a", page: 5, seq: 20), at: 1000)
        let old = try XCTUnwrap(q["a"])
        q = khProgressQueuePut(q, body: body("a", page: 6, seq: 1), at: 2000)
        let kept = khProgressQueueRemoveExact(q, entry: old)
        XCTAssertEqual(kept["a"]?.page, 6)
        let current = try XCTUnwrap(q["a"])
        XCTAssertTrue(khProgressQueueRemoveExact(q, entry: current).isEmpty)
    }
}
