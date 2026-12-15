import Foundation

actor MLBAPIClient {
    static let shared = MLBAPIClient()

    private let baseURL = "https://statsapi.mlb.com"
    private let session: URLSession

    /// Every league the app covers, as the API's sportId list.
    static let sportIds = SportLevel.allCases.map { String($0.rawValue) }.joined(separator: ",")
    /// Regular season and every round of the postseason.
    static let gameTypes = ["R", "F", "D", "L", "W"]
    private static let gameTypesParam = gameTypes.joined(separator: ",")

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    // MARK: - Venues

    // Gregorian explicitly: Calendar.current follows the user's calendar
    // setting, and the Japanese or Buddhist calendar would give 8 or 2569.
    func fetchVenues(season: Int = Calendar(identifier: .gregorian).component(.year, from: Date())) async throws -> VenueListResponse {
        let url = "\(baseURL)/api/v1/venues?sportIds=\(Self.sportIds)&hydrate=location,timezone&season=\(season)"
        return try await fetch(VenueListResponse.self, from: url)
    }

    // MARK: - Schedule

    func fetchSchedule(date: String, venueId: Int? = nil) async throws -> ScheduleResponse {
        var url = "\(baseURL)/api/v1/schedule?sportId=\(Self.sportIds)&date=\(date)&hydrate=probablePitcher,team,linescore&gameTypes=\(Self.gameTypesParam)"
        if let id = venueId {
            url += "&venueIds=\(id)"
        }
        return try await fetch(ScheduleResponse.self, from: url, live: true)
    }

    /// One venue's games over a range of yyyy-MM-dd dates, inclusive.
    func fetchSchedule(venueId: Int, startDate: String, endDate: String) async throws -> ScheduleResponse {
        let url = "\(baseURL)/api/v1/schedule?sportId=\(Self.sportIds)&venueIds=\(venueId)&startDate=\(startDate)&endDate=\(endDate)&hydrate=team&gameTypes=\(Self.gameTypesParam)"
        return try await fetch(ScheduleResponse.self, from: url)
    }

    // MARK: - Live Feed (GUMBO)

    func fetchLiveFeed(gamePk: Int) async throws -> LiveFeedResponse {
        let url = "\(baseURL)/api/v1.1/game/\(gamePk)/feed/live"
        return try await fetch(LiveFeedResponse.self, from: url, live: true)
    }

    // MARK: - Push Feed (Gameday socket companion endpoints)

    /// A parsed response plus the number of bytes it actually cost.
    ///
    /// Re-encoding the tree to estimate its size gives a different number than
    /// the wire did — different whitespace, different key order. Since the whole
    /// point of the push path is to spend fewer bytes, that measurement has to
    /// be the real one.
    struct RawResponse: Sendable {
        let value: JSONValue
        let byteCount: Int
    }

    /// The push endpoints live on a different host than the rest of the Stats
    /// API, and only that host honours `pushUpdateId`.
    private static let pushBaseURL = "https://ws.statsapi.mlb.com"

    /// Fetches the change set for one push update.
    ///
    /// `startTimecode` is the `metaData.timeStamp` of the copy we already hold,
    /// not the timestamp of the incoming event — the server needs to know where
    /// we are, not where it is.
    ///
    /// The response is usually an array of patch envelopes, but Gameday will
    /// sometimes answer with a whole game object instead. Callers must handle
    /// both, which is why this returns the raw tree.
    func fetchDiffPatch(
        gamePk: Int,
        startTimecode: String,
        pushUpdateId: String
    ) async throws -> RawResponse {
        let url = "\(Self.pushBaseURL)/api/v1.1/game/\(gamePk)/feed/live/diffPatch"
            + "?language=en&startTimecode=\(startTimecode)&pushUpdateId=\(pushUpdateId)"
        return try await fetchRaw(from: url)
    }

    /// Fetches the full game object as of a specific push update.
    func fetchLiveFeedRaw(gamePk: Int, pushUpdateId: String? = nil) async throws -> RawResponse {
        let url: String
        if let pushUpdateId {
            url = "\(Self.pushBaseURL)/api/v1.1/game/\(gamePk)/feed/live"
                + "?language=en&pushUpdateId=\(pushUpdateId)"
        } else {
            url = "\(baseURL)/api/v1.1/game/\(gamePk)/feed/live"
        }
        return try await fetchRaw(from: url)
    }

    // MARK: - BvP Stats

    /// `sportId` must be the game's league. Without it the Stats API answers
    /// with MLB numbers only, so a minor-league matchup comes back empty.
    func fetchBvP(batterId: Int, pitcherId: Int, sportId: Int) async throws -> StatsResponse {
        let url = "\(baseURL)/api/v1/people/\(batterId)/stats?stats=vsPlayer&opposingPlayerId=\(pitcherId)&group=hitting&sportId=\(sportId)"
        return try await fetch(StatsResponse.self, from: url)
    }

    // MARK: - Season Line

    /// A player's season hitting line in the given league. A traded player gets
    /// one row per team plus a combined row.
    func fetchSeasonHitting(playerId: Int, season: Int, sportId: Int) async throws -> StatsResponse {
        let url = "\(baseURL)/api/v1/people/\(playerId)/stats?stats=season&season=\(season)&group=hitting&sportId=\(sportId)"
        return try await fetch(StatsResponse.self, from: url)
    }

    /// A player's career hitting line in the given league.
    func fetchCareerHitting(playerId: Int, sportId: Int) async throws -> StatsResponse {
        let url = "\(baseURL)/api/v1/people/\(playerId)/stats?stats=career&group=hitting&sportId=\(sportId)"
        return try await fetch(StatsResponse.self, from: url)
    }

    // MARK: - Situational Splits

    /// Career totals for the same sitCodes. `statSplits` without a season is
    /// only the current season; this is the endpoint that spans a career.
    func fetchCareerSplits(playerId: Int, sitCodes: [String], group: String, sportId: Int) async throws -> StatsResponse {
        let codes = sitCodes.joined(separator: ",")
        let url = "\(baseURL)/api/v1/people/\(playerId)/stats?stats=careerStatSplits&sitCodes=\(codes)&group=\(group)&sportId=\(sportId)"
        return try await fetch(StatsResponse.self, from: url)
    }

    /// `sportId` must be the game's league, for the same reason as `fetchBvP`.
    func fetchSplits(playerId: Int, sitCodes: [String], group: String = "hitting", season: Int? = nil, sportId: Int) async throws -> StatsResponse {
        let codes = sitCodes.joined(separator: ",")
        var url = "\(baseURL)/api/v1/people/\(playerId)/stats?stats=statSplits&sitCodes=\(codes)&group=\(group)&sportId=\(sportId)"
        if let s = season {
            url += "&season=\(s)"
        }
        return try await fetch(StatsResponse.self, from: url)
    }

    // MARK: - Player Metadata

    func fetchPlayer(id: Int) async throws -> PlayerResponse {
        let url = "\(baseURL)/api/v1/people/\(id)?hydrate=currentTeam"
        return try await fetch(PlayerResponse.self, from: url)
    }

    // MARK: - Private

    /// Like `fetch`, but stops at the JSON tree instead of a typed model.
    /// Patch operations address positions the typed models do not decode.
    private func fetchRaw(from urlString: String) async throws -> RawResponse {
        guard let url = URL(string: urlString) else {
            throw APIError.invalidURL(urlString)
        }
        do {
            let (data, response) = try await session.data(for: Self.request(url, live: true))
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw APIError.httpError(http.statusCode)
            }
            return RawResponse(value: try JSONValue.parse(data), byteCount: data.count)
        } catch let error as APIError {
            throw error
        } catch let error as DecodingError {
            throw APIError.decodingError(error)
        } catch {
            throw APIError.networkError(error)
        }
    }

    /// `live` skips the phone's own copy of an earlier answer.
    ///
    /// MLB marks the game feed reusable for 10 seconds and the schedule for 20.
    /// iOS honours that for any answer under about 500 KB, which the feed is
    /// until the middle innings, so every other 5-second poll came back with
    /// the feed the app already had, and a tap on Refresh could do nothing.
    ///
    /// Stats are left alone. They are marked reusable for five minutes, and
    /// every out and runner change asks for the same season splits again.
    private static func request(_ url: URL, live: Bool) -> URLRequest {
        URLRequest(url: url, cachePolicy: live ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy)
    }

    private func fetch<T: Decodable>(_ type: T.Type, from urlString: String, live: Bool = false) async throws -> T {
        guard let url = URL(string: urlString) else {
            throw APIError.invalidURL(urlString)
        }
        do {
            let (data, response) = try await session.data(for: Self.request(url, live: live))
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw APIError.httpError(http.statusCode)
            }
            let decoder = JSONDecoder()
            return try decoder.decode(type, from: data)
        } catch let error as APIError {
            throw error
        } catch let error as DecodingError {
            throw APIError.decodingError(error)
        } catch {
            throw APIError.networkError(error)
        }
    }
}

// MARK: - Error

enum APIError: LocalizedError {
    case invalidURL(String)
    case networkError(Error)
    case decodingError(DecodingError)
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL"
        case .networkError(let e): return e.localizedDescription
        case .decodingError: return "Data parse error"
        case .httpError(let code): return "Server error \(code)"
        }
    }
}

// MARK: - Helpers

extension ScheduleResponse {
    var allGames: [ScheduleGame] {
        dates.flatMap(\.games)
    }

    /// sportId 17 is every winter league — Mexican, Dominican, Venezuelan,
    /// Australian — not just the Arizona Fall League (league 119), which is the
    /// only one the app supports. Asking for sportId 17 returns them all.
    static let fallLeagueId = 119

    var validGames: [ScheduleGame] {
        let validTypes = Set(MLBAPIClient.gameTypes)
        return allGames.filter { validTypes.contains($0.gameType) && $0.isSupportedLeague }
    }
}

extension ScheduleResponse.ScheduleGame {
    /// False for winter-league games outside the Fall League. Requires
    /// `hydrate=team`; a winter-league game whose league is missing is left
    /// out rather than mislabeled.
    var isSupportedLeague: Bool {
        guard teams.home.team.sport?.id == SportLevel.fallLeague.rawValue else { return true }
        return teams.home.team.league?.id == ScheduleResponse.fallLeagueId
    }
}
