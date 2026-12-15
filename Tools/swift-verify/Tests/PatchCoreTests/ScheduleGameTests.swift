import XCTest
@testable import PatchCore

/// Which section of the game list a game belongs in, and whether it still
/// counts as one to open.
final class ScheduleGameTests: XCTestCase {

    private func game(_ status: String, abstract: String, resumedFrom: String? = nil) throws -> ScheduleResponse.ScheduleGame {
        let resumed = resumedFrom.map { #","resumedFrom":"\#($0)""# } ?? ""
        return try JSONDecoder().decode(ScheduleResponse.ScheduleGame.self, from: Data("""
        {"gamePk":816146,"gameType":"R","gameDate":"2026-04-17T23:05:00Z",
         "status":{"detailedState":"\(status)","abstractGameState":"\(abstract)"},
         "teams":{"home":{"team":{"id":1,"name":"Home"}},"away":{"team":{"id":2,"name":"Away"}}},
         "venue":{"id":3}\(resumed)}
        """.utf8))
    }

    /// MLB's abstract state for a suspended game is "Live", so trusting that
    /// would list a game that is done for the night under LIVE NOW.
    func testAGameSuspendedTonightIsOver() throws {
        let g = try game("Suspended: Rain", abstract: "Live")
        XCTAssertTrue(g.isOver)
        XCTAssertFalse(g.isUnderway)
    }

    /// The same status on the day it resumes: still to come, not over.
    func testASuspendedGameIsStillToComeOnTheDayItResumes() throws {
        let g = try game("Suspended: Rain", abstract: "Live", resumedFrom: "2026-04-16T23:35:00Z")
        XCTAssertFalse(g.isOver)
        XCTAssertFalse(g.isUnderway)
    }

    func testAResumedGameIsUnderwayThenOver() throws {
        let from = "2026-04-16T23:35:00Z"
        XCTAssertTrue(try game("In Progress", abstract: "Live", resumedFrom: from).isUnderway)
        XCTAssertTrue(try game("Final", abstract: "Final", resumedFrom: from).isOver)
    }

    func testOrdinaryStatuses() throws {
        XCTAssertTrue(try game("Postponed: Rain", abstract: "Final").isOver)
        XCTAssertTrue(try game("Delayed: Rain", abstract: "Live").isUnderway)
        XCTAssertFalse(try game("Warmup", abstract: "Live").isUnderway)
        XCTAssertFalse(try game("Scheduled", abstract: "Preview").isOver)
    }

    // MARK: Sections

    private func summary(_ status: String, startsIn: TimeInterval, tbd: Bool, underway: Bool = false) -> GameSummary {
        GameSummary(id: 1, gamePk: 1, homeTeam: "H", awayTeam: "A", homeAbbr: "H", awayAbbr: "A",
                    homeScore: nil, awayScore: nil, detailedState: status,
                    gameDate: Date().addingTimeInterval(startsIn), venueId: 1, venueName: "V", sportId: 1,
                    currentInning: nil, inningState: nil, isUnderway: underway, isOver: false, startTimeTBD: tbd)
    }

    /// Game 2's placeholder is game 1's start plus five minutes, so it is past
    /// for the whole of game 1.
    func testGameTwoWithNoStartTimeIsNotStartingSoon() {
        XCTAssertEqual(summary("Scheduled", startsIn: -3600, tbd: true).bucketLabel, "LATER TODAY")
    }

    func testGameTwoIsStartingSoonOnceTheTeamsAreGettingReady() {
        XCTAssertEqual(summary("Pre-Game", startsIn: -10_800, tbd: true).bucketLabel, "STARTING SOON")
        XCTAssertEqual(summary("Warmup", startsIn: -10_800, tbd: true).bucketLabel, "STARTING SOON")
    }

    func testAGameWithARealStartTimeIsUnchanged() {
        XCTAssertEqual(summary("Scheduled", startsIn: 3600, tbd: false).bucketLabel, "STARTING SOON")
        XCTAssertEqual(summary("Scheduled", startsIn: 10_800, tbd: false).bucketLabel, "LATER TODAY")
    }
}
