import XCTest
@testable import ClaudeBar

final class ParserTests: XCTestCase {
    func fixture() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "usage_response", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testParsesRealFixture() throws {
        let snap = try UsageClient.parse(try fixture())
        XCTAssertEqual(snap.limits.count, 3)

        let session = try XCTUnwrap(snap.session)
        XCTAssertEqual(session.kind, "session")
        XCTAssertEqual(session.percent, 0)

        let weekly = try XCTUnwrap(snap.limits.first { $0.kind == "weekly_all" })
        XCTAssertEqual(weekly.percent, 10)
        XCTAssertNotNil(weekly.resetsAt)

        let scoped = try XCTUnwrap(snap.limits.first { $0.kind == "weekly_scoped" })
        XCTAssertEqual(scoped.scopeName, "Fable")
        XCTAssertEqual(scoped.title, "Week (Fable)")
    }

    func testTolerantToMissingLimits() throws {
        let snap = try UsageClient.parse(Data("{}".utf8))
        XCTAssertTrue(snap.limits.isEmpty)
        XCTAssertNil(snap.session)
    }

    func testTolerantToExtraFields() throws {
        let json = #"{"limits":[{"kind":"session","percent":42,"totally_new_field":true}],"future":123}"#
        let snap = try UsageClient.parse(Data(json.utf8))
        XCTAssertEqual(snap.session?.percent, 42)
    }

    func testAgoFormatting() {
        let now = Date(timeIntervalSinceReferenceDate: 100_000)
        XCTAssertEqual(ClaudeDate.ago(from: now, now: now), "just now")
        XCTAssertEqual(ClaudeDate.ago(from: now.addingTimeInterval(-30), now: now), "30s ago")
        XCTAssertEqual(ClaudeDate.ago(from: now.addingTimeInterval(-4 * 60), now: now), "4m ago")
        XCTAssertEqual(ClaudeDate.ago(from: now.addingTimeInterval(-2 * 3600), now: now), "2h ago")
        XCTAssertEqual(ClaudeDate.ago(from: now.addingTimeInterval(-3 * 86400), now: now), "3d ago")
    }

    func testRelativeFormatting() {
        let now = Date(timeIntervalSinceReferenceDate: 100_000)
        XCTAssertEqual(ClaudeDate.relative(to: now, now: now), "now")
        XCTAssertEqual(ClaudeDate.relative(to: now.addingTimeInterval(12 * 60), now: now), "12m")
        XCTAssertEqual(ClaudeDate.relative(to: now.addingTimeInterval(2 * 3600 + 13 * 60), now: now), "2h 13m")
        // Ровно сутки и больше — дни и часы, минуты не показываем.
        XCTAssertEqual(ClaudeDate.relative(to: now.addingTimeInterval(24 * 3600), now: now), "1d 0h")
        XCTAssertEqual(ClaudeDate.relative(to: now.addingTimeInterval(104 * 3600 + 44 * 60), now: now), "4d 8h")
        XCTAssertNil(ClaudeDate.relative(to: nil, now: now))
    }

    func testParsesFractionalDate() {
        let d = ClaudeDate.parse("2026-07-19T23:00:00.043354+00:00")
        XCTAssertNotNil(d)
        XCTAssertNil(ClaudeDate.parse(nil))
    }
}

final class EtimeTests: XCTestCase {
    func run(_ etime: String) -> String {
        ActiveSession(pid: 1, project: "x", runtimeSeconds: SessionScanner.parseEtime(etime)).runtime
    }
    func testFormats() {
        XCTAssertEqual(run("45"), "0m")            // 45 сек
        XCTAssertEqual(run("05:30"), "5m")         // 5 мин 30
        XCTAssertEqual(run("16:45:25"), "16h 45m") // 16 ч 45 мин
        XCTAssertEqual(run("02:58:23"), "2h 58m")
        XCTAssertEqual(run("04-00:50:39"), "4d")   // 4 дня → просто дни
        XCTAssertEqual(run("1-06:40:20"), "1d")
    }
}

final class ThresholdTests: XCTestCase {
    func session(_ p: Double, window: String?) -> UsageSnapshot {
        UsageSnapshot(limits: [UsageLimit(
            kind: "session", group: "session", percent: p, severity: "normal",
            resetsAtRaw: window, scopeName: nil, isActive: true)], fetchedAt: Date())
    }

    func testFiresEachThresholdOnce() {
        var state = ThresholdState()
        var alerts: [UsageAlert]

        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(0, window: "w1"))
        XCTAssertEqual(alerts, [])

        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(85, window: "w1"))
        XCTAssertEqual(alerts, [.threshold(80)])

        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(90, window: "w1"))
        XCTAssertEqual(alerts, [], "80 не должен срабатывать повторно")

        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(96, window: "w1"))
        XCTAssertEqual(alerts, [.threshold(95)])

        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(99, window: "w1"))
        XCTAssertEqual(alerts, [])
    }

    func testBothThresholdsAtOnce() {
        let (_, alerts) = ThresholdEngine.evaluate(
            state: ThresholdState(), snapshot: session(96, window: "w1"))
        XCTAssertEqual(alerts, [.threshold(80), .threshold(95)])
    }

    func testWindowResetEmitsResetAndClears() {
        var state = ThresholdState()
        (state, _) = ThresholdEngine.evaluate(state: state, snapshot: session(97, window: "w1"))

        var alerts: [UsageAlert]
        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(3, window: "w2"))
        XCTAssertEqual(alerts, [.sessionReset], "смена окна при прошлом percent>0 → сброс")
        XCTAssertEqual(state.fired, [], "пороги очищены для нового окна")

        // В новом окне снова можно словить порог
        (state, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(81, window: "w2"))
        XCTAssertEqual(alerts, [.threshold(80)])
    }

    func testJitteringResetsAtIsSameWindow() {
        // Сервер отдаёт resets_at с дрейфом в доли секунды — это одно окно, не сброс.
        var state = ThresholdState()
        (state, _) = ThresholdEngine.evaluate(
            state: state, snapshot: session(50, window: "2026-07-14T19:30:00.124896+00:00"))
        let (_, alerts) = ThresholdEngine.evaluate(
            state: state, snapshot: session(52, window: "2026-07-14T19:29:59.538597+00:00"))
        XCTAssertEqual(alerts, [], "джиттер долей секунды не должен считаться новым окном")
    }

    func testNoResetIfPreviousWindowUnused() {
        var state = ThresholdState()
        (state, _) = ThresholdEngine.evaluate(state: state, snapshot: session(0, window: "w1"))
        let (_, alerts) = ThresholdEngine.evaluate(state: state, snapshot: session(0, window: "w2"))
        XCTAssertEqual(alerts, [], "если прошлое окно не использовали — не шумим о сбросе")
    }
}
