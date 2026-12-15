import XCTest
@testable import PatchCore

final class SplitSelectionTests: XCTestCase {

    private func line(_ code: String) -> SplitLine {
        SplitLine(sitCode: code, label: code, scope: "career", isCareer: true, pa: 100,
                  avg: ".250", obp: ".320", slg: ".400", ops: 0.720)
    }

    private func tick() -> TickState {
        TickState(atBatIndex: 1, batterId: 1, pitcherId: 2, balls: 0, strikes: 0, outs: 0,
                  runners: .empty, inningState: "Top", halfInning: 2)
    }

    private func pitcherSplit(_ codes: [String], batter: Handedness?, pitcher: Handedness? = .right) -> String? {
        SplitPriorityEngine.selectPitcherSplit(
            tickState: tick(), splits: codes.map(line), currentPitchCount: 10, isReliever: false,
            isFirstBatter: false, batterHand: batter, pitcherHand: pitcher)?.sitCode
    }

    func testPitcherSplitMatchesTheSideTheBatterHitsFrom() {
        XCTAssertEqual(pitcherSplit(["vl", "vr"], batter: .left), "vl")
        XCTAssertEqual(pitcherSplit(["vl", "vr"], batter: .right), "vr")
        XCTAssertEqual(pitcherSplit(["vl", "vr"], batter: .switchHitter, pitcher: .right), "vl")
        XCTAssertEqual(pitcherSplit(["vl", "vr"], batter: .switchHitter, pitcher: .left), "vr")
    }

    /// "vs Right" under a left-handed batter reads as if it were about him.
    func testTheOtherSidesSplitIsNeverShownInstead() {
        XCTAssertNil(pitcherSplit(["vr"], batter: .left))
        XCTAssertNil(pitcherSplit(["vl"], batter: .right))
    }

    // MARK: Head to head

    private func bvp(_ json: String) throws -> BvPLine {
        try JSONDecoder().decode(StatsResponse.self, from: Data(json.utf8)).toBvPLine()
    }

    /// The shape MLB really answers with for two players who have never met.
    func testNoHistoryIsAZeroLineRatherThanNothing() throws {
        XCTAssertEqual(try bvp(#"{"stats":[{"type":{"displayName":"vsPlayer"},"totalSplits":0,"splits":[]}]}"#).pa, 0)
        XCTAssertEqual(try bvp(#"{"stats":[]}"#).pa, 0)
    }

    func testTheCareerTotalIsUsedWhicheverGroupComesFirst() throws {
        let season = #"{"type":{"displayName":"vsPlayer"},"splits":[{"stat":{"plateAppearances":3}}]}"#
        let total = #"{"type":{"displayName":"vsPlayerTotal"},"splits":[{"stat":{"plateAppearances":12}}]}"#
        XCTAssertEqual(try bvp("{\"stats\":[\(season),\(total)]}").pa, 12)
        XCTAssertEqual(try bvp("{\"stats\":[\(total),\(season)]}").pa, 12)
    }

    // MARK: Count

    /// A patch can leave a count with only some of its fields; that must not
    /// fail the feed it sits in.
    func testAPartlyBuiltCountStillDecodes() throws {
        let play = try JSONDecoder().decode(
            LiveFeedResponse.LiveData.Plays.CurrentPlay.self,
            from: Data(#"{"atBatIndex":4,"count":{"strikes":1}}"#.utf8))
        XCTAssertEqual(play.count?.strikes, 1)
        XCTAssertNil(play.count?.balls)
    }
}
