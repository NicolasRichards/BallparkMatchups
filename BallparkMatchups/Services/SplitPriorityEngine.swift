import Foundation

// MARK: - Split Priority Engine (§10)

struct SplitPriorityEngine {

    // sitCodes to always request for batters, filtered/ranked client-side
    static let batterSitCodes: [String] = [
        "r123", "r3l2", "risp2", "risp", "ron2", "lc",
        "c30", "c02", "c32", "vl", "vr", "2s", "o2"
    ]

    // Career stats baseline sitCodes
    static let careerBaselineSitCodes: [String] = [
        "r123", "risp2", "risp", "ron2", "lc", "vl", "vr", "2s"
    ]

    // sitCodes to request for pitchers
    static let pitcherSitCodes: [String] = [
        "risp", "risp2", "lc", "vl", "vr", "fba",
        "pi076", "pi091", "pi106", "pi121"
    ]

    /// "Late & Close": 7th inning or later with the score within this many runs.
    /// With a tied or one-run game the tying run is always in play; at three
    /// runs it can still be on deck, which is how MLB's own split is defined.
    static let lateCloseMaxRunDiff = 3

    /// `scoreDiff` is the absolute run difference; nil (score unknown) keeps
    /// Late & Close eligible rather than hiding it.
    static func isLateAndClose(halfInning: Int, scoreDiff: Int?) -> Bool {
        halfInning >= 7 && (scoreDiff ?? 0) <= lateCloseMaxRunDiff
    }

    // MARK: - Batter Split Selection (§10.4)

    static func selectBatterSplits(
        tickState: TickState,
        splits: [SplitLine],
        pitcherHand: Handedness?,
        scoreDiff: Int? = nil,
        seasonBaselineOPS: Double?,
        careerBaselineOPS: Double?,
        batterHand: Handedness? = nil,
        maxCount: Int = 3
    ) -> [SplitLine] {
        let runners = tickState.runners
        let outs = tickState.outs
        let balls = tickState.balls
        let strikes = tickState.strikes
        let inning = tickState.halfInning
        let isLate = isLateAndClose(halfInning: inning, scoreDiff: scoreDiff)

        // Build ordered priority list of sitCodes to try
        var candidates: [String] = []

        if runners.isLoaded { candidates.append("r123") }
        if runners.hasThirdLessThanTwo && outs < 2 { candidates.append("r3l2") }
        if runners.hasScoringPosition && outs == 2 { candidates.append("risp2") }
        if runners.hasScoringPosition { candidates.append("risp") }
        if runners.hasRunners && outs == 2 { candidates.append("ron2") }
        if isLate { candidates.append("lc") }

        let leverageCount = "\(balls)\(strikes)"
        if ["30", "02", "32"].contains(leverageCount) {
            candidates.append("c\(leverageCount)")
        }

        // Only show the split matching the actual pitcher's hand. An
        // ambidextrous pitcher throws with the batter's own hand.
        switch pitcherHand {
        case .left:          candidates.append("vl")
        case .right, nil:    candidates.append("vr")
        case .switchHitter:  candidates.append(batterHand == .left ? "vl" : "vr")
        }

        if strikes == 2 { candidates.append("2s") }

        // Map candidates to actual split lines (prefer career, then season)
        var selected: [SplitLine] = []
        let splitMap = Dictionary(grouping: splits, by: \.sitCode)

        // §10.5 Information-gain filter: drop splits within 30 OPS points of
        // the batter's overall OPS, since they say nothing his line doesn't.
        // Each split is measured against the baseline of its own scope — a
        // career split against his career line, a season split against this
        // season's — and it runs inside the loop, so a dropped split is
        // replaced by the next candidate rather than leaving a gap.
        func isInformative(_ split: SplitLine) -> Bool {
            guard let baseline = split.isCareer ? careerBaselineOPS : seasonBaselineOPS else { return true }
            return abs(split.ops - baseline) >= 0.030
        }

        for code in candidates {
            guard selected.count < maxCount else { break }
            if let lines = splitMap[code],
               let best = lines.first(where: { $0.isCareer }) ?? lines.first,
               isInformative(best) {
                selected.append(best)
            }
        }

        return selected
    }

    // MARK: - Pitcher Split Selection (§10.4 pitcher-side)

    static func selectPitcherSplit(
        tickState: TickState,
        splits: [SplitLine],
        currentPitchCount: Int?,
        isReliever: Bool,
        isFirstBatter: Bool,
        batterHand: Handedness?,
        pitcherHand: Handedness? = nil,
        scoreDiff: Int? = nil,
        excludedCodes: Set<String> = []
    ) -> SplitLine? {
        let runners = tickState.runners
        let inning = tickState.halfInning
        let isLate = isLateAndClose(halfInning: inning, scoreDiff: scoreDiff)
        let splitMap = Dictionary(grouping: splits, by: \.sitCode)

        // Codes already on the batter's side are skipped, so the next eligible
        // split is shown instead of none.
        func best(_ code: String) -> SplitLine? {
            guard !excludedCodes.contains(code), let lines = splitMap[code] else { return nil }
            return lines.first(where: { $0.isCareer }) ?? lines.first
        }

        if isReliever && isFirstBatter, let s = best("fba") { return s }

        if let count = currentPitchCount, count > 75 {
            let bucket: String
            switch count {
            case 76...90: bucket = "pi076"
            case 91...105: bucket = "pi091"
            case 106...120: bucket = "pi106"
            default: bucket = "pi121"
            }
            if let s = best(bucket) { return s }
        }

        if runners.hasScoringPosition, let s = best("risp") { return s }
        if isLate, let s = best("lc") { return s }

        // Handedness fallback — match the side the batter is hitting from. A
        // switch hitter bats left against a right-hander and right against a
        // lefty; an unknown pitcher is assumed right-handed, as above. When
        // the matching split is missing, show none: how he fares against the
        // other side says nothing about this batter.
        let battingSide: Handedness? = batterHand == .switchHitter
            ? (pitcherHand == .left ? .right : .left)
            : batterHand
        return best(battingSide == .left ? "vl" : "vr")
    }

    // MARK: - sitCode Labels

    static func label(for code: String) -> String {
        let labels: [String: String] = [
            "r0": "Bases Empty",
            "r1": "Runner on 1st",
            "r2": "Runner on 2nd",
            "r3": "Runner on 3rd",
            "r12": "1st & 2nd",
            "r13": "1st & 3rd",
            "r23": "2nd & 3rd",
            "r123": "Bases Loaded",
            "risp": "RISP",
            "risp2": "RISP, 2 Out",
            "ron2": "Runners On, 2 Out",
            "r3l2": "Runner on 3rd, < 2 Out",
            "lc": "Late & Close",
            "c00": "Count 0-0",
            "c30": "Count 3-0",
            "c02": "Count 0-2",
            "c32": "Full Count",
            "2s": "Two Strikes",
            "vl": "vs Left",
            "vr": "vs Right",
            "fba": "First Batter (RP)",
            "pi076": "Pitch 76–90",
            "pi091": "Pitch 91–105",
            "pi106": "Pitch 106–120",
            "pi121": "Pitch 121+",
            "h": "Home",
            "a": "Away",
            "d": "Day Game",
            "n": "Night Game",
        ]
        return labels[code] ?? code.uppercased()
    }
}

// MARK: - Stats Parsing Helpers

extension StatsResponse {
    /// The batter's line against this pitcher. Two players who have never met
    /// get a 0 PA line, which the card shows as a first meeting; a request
    /// that fails never reaches here.
    func toBvPLine() -> BvPLine {
        // vsPlayer answers with two groups: one row per season ("vsPlayer") and
        // the career total ("vsPlayerTotal"). Their order varies between
        // requests, so taking the first group sometimes showed a single
        // season as the career line.
        let total = stats.first { $0.type?.displayName == "vsPlayerTotal" } ?? stats.first
        guard let stat = total?.splits.first?.stat,
              let pa = stat.plateAppearances, pa > 0
        else { return .noHistory }
        let opsDouble = stat.ops.flatMap { Double($0) }
        return BvPLine(
            pa: pa,
            atBats: stat.atBats ?? 0,
            hits: stat.hits ?? 0,
            avg: stat.avg ?? ".---",
            obp: stat.obp ?? ".---",
            slg: stat.slg ?? ".---",
            ops: opsDouble,
            hr: stat.homeRuns ?? 0,
            so: stat.strikeOuts ?? 0,
            bb: stat.baseOnBalls ?? 0
        )
    }

    /// OPS from a season or career line, using a traded player's combined row
    /// when there is one rather than whichever team happens to be listed first.
    func lineOPS() -> Double? {
        guard let splits = stats.first?.splits else { return nil }
        let row = splits.first { $0.numTeams != nil } ?? splits.first
        return row?.stat.ops.flatMap { Double($0) }
    }

    func toSplitLines(scope: String, isCareer: Bool, minPA: Int) -> [SplitLine] {
        // A traded player gets one row per team plus a combined row, in no
        // fixed order. Where a combined row exists, it is the season line.
        let combinedCodes = Set(stats.flatMap(\.splits)
            .filter { $0.numTeams != nil }
            .compactMap { $0.split?.code })
        var result: [SplitLine] = []
        for group in stats {
            for entry in group.splits {
                guard
                    let code = entry.split?.code,
                    entry.numTeams != nil || !combinedCodes.contains(code),
                    // Pitching splits report battersFaced instead of plateAppearances
                    let pa = entry.stat.plateAppearances ?? entry.stat.battersFaced,
                    pa >= minPA,
                    let avg = entry.stat.avg,
                    let obp = entry.stat.obp,
                    let slg = entry.stat.slg
                else { continue }
                let opsVal = entry.stat.ops.flatMap { Double($0) } ?? {
                    let o = (Double(obp) ?? 0) + (Double(slg) ?? 0)
                    return o > 0 ? o : 0
                }()
                let line = SplitLine(
                    sitCode: code,
                    label: SplitPriorityEngine.label(for: code),
                    scope: scope,
                    isCareer: isCareer,
                    pa: pa,
                    avg: avg,
                    obp: obp,
                    slg: slg,
                    ops: opsVal
                )
                result.append(line)
            }
        }
        return result
    }
}
