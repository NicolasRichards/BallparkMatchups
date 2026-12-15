import SwiftUI

struct BrowseGamesView: View {
    @EnvironmentObject private var app: AppViewModel
    /// The filter the user picked; nil until they pick one.
    @State private var chosenFilter: GameFilter?

    /// MLB until the user says otherwise, unless the day has games and none of
    /// them are MLB's, as in the Fall League season. Starting there would open
    /// on "NO MLB GAMES TODAY" with the day's games hidden behind another tab.
    private var filter: GameFilter {
        if let chosenFilter { return chosenFilter }
        let onlyOtherLeagues = !app.browseGames.isEmpty && app.browseGames.allSatisfy(\.isMiLB)
        return onlyOtherLeagues ? .all : .mlb
    }

    enum GameFilter: String, CaseIterable {
        case mlb = "MLB"
        case milb = "MiLB"
        case live = "Live"
        case all = "All"
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            filterBar
            gameList
        }
        .background(Theme.background)
        .task { await app.loadBrowseGames() }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            Button {
                app.state = .entry
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.primaryText)
                    .iconTapTarget(.leading)
            }
            .accessibilityLabel("Back")

            Spacer()

            Text("TODAY'S GAMES")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.secondaryText)
                .kerning(1.5)

            Spacer()

            Button {
                Task { await app.loadBrowseGames() }
            } label: {
                // The list stays up while it reloads, so this is what shows
                // that a tap did something.
                Group {
                    if app.browseLoading {
                        ProgressView()
                            .tint(Theme.secondaryText)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15))
                            .foregroundColor(Theme.primaryText)
                    }
                }
                .iconTapTarget(.trailing)
            }
            .disabled(app.browseLoading)
            .accessibilityLabel("Refresh")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
    }

    // MARK: - Filter

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GameFilter.allCases, id: \.self) { f in
                    filterChip(f)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private func filterChip(_ f: GameFilter) -> some View {
        Button {
            chosenFilter = f
        } label: {
            Text(f.rawValue)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(filter == f ? Theme.primaryText : Theme.situationBackground)
                .foregroundColor(filter == f ? .black : Theme.secondaryText)
        }
    }

    // MARK: - Game List

    private var gameList: some View {
        Group {
            if app.browseLoading && app.browseGames.isEmpty {
                ProgressView()
                    .tint(Theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if app.browseLoadFailed && app.browseGames.isEmpty {
                messageView(
                    title: "COULDN'T LOAD GAMES",
                    detail: "Check your connection and try again.",
                    showRetry: true
                )
            } else {
                let grouped = groupedGames()
                VStack(spacing: 0) {
                    if app.browseLoadFailed {
                        ConnectionBanner(
                            text: "Couldn't refresh. This list may be out of date.",
                            showRetry: true
                        ) {
                            Task { await app.loadBrowseGames() }
                        }
                    }
                    if grouped.isEmpty {
                        messageView(title: emptyTitle, detail: nil, showRetry: false)
                    } else {
                        sectionList(grouped)
                    }
                }
            }
        }
    }

    /// Why the list is empty. "No games today" would be wrong when the day has
    /// games and only the filter is hiding them.
    private var emptyTitle: String {
        if app.browseGames.isEmpty { return "NO GAMES TODAY" }
        switch filter {
        case .live: return "NO GAMES LIVE RIGHT NOW"
        case .mlb: return "NO MLB GAMES TODAY"
        case .milb: return "NO MiLB GAMES TODAY"
        case .all: return "NO GAMES TODAY"
        }
    }

    private func messageView(title: String, detail: String?, showRetry: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .primaryFont(size: 16, weight: .bold)
            if let detail {
                Text(detail)
                    .labelFont(size: 14)
            }
            if showRetry {
                Button {
                    Task { await app.loadBrowseGames() }
                } label: {
                    Text("Try Again")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.primaryText)
                        .foregroundColor(.black)
                        .font(.system(size: 16, weight: .semibold))
                }
                .padding(.top, 8)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    private func sectionList(_ grouped: [BucketSection]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(grouped, id: \.bucket) { section in
                    Section {
                        ForEach(section.games) { game in
                            GameRow(game: game) {
                                Task { await app.selectGame(game) }
                            }
                            Divider()
                                .background(Color(hex: "#222222"))
                                .padding(.leading, 20)
                        }
                    } header: {
                        bucketHeader(section.bucket)
                    }
                }
            }
        }
    }

    private func bucketHeader(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(Theme.secondaryText)
            .kerning(1.5)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background)
    }

    private struct BucketSection {
        let bucket: String
        let games: [GameSummary]
    }

    private func groupedGames() -> [BucketSection] {
        let filtered = app.browseGames.filter { game in
            switch filter {
            case .all: return true
            case .live: return game.isUnderway
            case .mlb: return !game.isMiLB
            case .milb: return game.isMiLB
            }
        }

        let bucketOrder = ["LIVE NOW", "STARTING SOON", "LATER TODAY", "FINAL"]
        var dict: [String: [GameSummary]] = [:]
        for game in filtered {
            let bucket = game.bucketLabel
            dict[bucket, default: []].append(game)
        }
        return bucketOrder.compactMap { bucket in
            guard let games = dict[bucket], !games.isEmpty else { return nil }
            // Many games share a start time; the second key keeps their order
            // from depending on how MLB happened to list them.
            let sorted = games.sorted { ($0.gameDate, $0.gamePk) < ($1.gameDate, $1.gamePk) }
            return BucketSection(bucket: bucket, games: sorted)
        }
    }
}

// MARK: - Game Row

struct GameRow: View {
    let game: GameSummary
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(game.awayAbbr)
                            .primaryFont(size: 16)
                        Text("at")
                            .labelFont(size: 14)
                        Text(game.homeAbbr)
                            .primaryFont(size: 16)

                        if game.sportId != 1, let level = game.sportLevel {
                            Text(level.displayName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(Theme.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.situationBackground)
                        }
                    }

                    if let score = game.scoreDisplay {
                        Text(score)
                            .statFont(size: 14)
                            .foregroundColor(Theme.secondaryText)
                    } else {
                        Text(game.venueName)
                            .labelFont(size: 13)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    // Emphasis and the start time follow the same flags the
                    // section headers do. Matching the status text exactly
                    // left a delayed or under-review game dimmed under LIVE
                    // NOW, and a "Game Over" or postponed one showing a start
                    // time under FINAL.
                    Text(game.statusDisplay)
                        .statFont(size: 14, bold: game.isUnderway)
                        .foregroundColor(game.isUnderway ? Theme.primaryText : Theme.secondaryText)

                    if !game.isUnderway && !game.isOver {
                        // A TBD game's listed time is a placeholder, not a start
                        Text(game.startTimeTBD ? "TBD" : formatTime(game.gameDate))
                            .labelFont(size: 12)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private func formatTime(_ date: Date) -> String {
        // Locale-aware: a fixed "h:mm a" pattern shows 12-hour times to users
        // whose region uses a 24-hour clock.
        date.formatted(date: .omitted, time: .shortened)
    }
}
