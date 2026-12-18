import Foundation

/// El cuadro de contribuciones del último año, como en tu perfil de GitHub.
struct GitHubContributions: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable {
        /// «2026-12-18», en la zona horaria de tu perfil.
        let date: String
        let count: Int
        /// De 0 (nada) a 4: qué tan verde va, según GitHub.
        let level: Int
    }

    let login: String
    let profile: URL
    let total: Int
    /// De la más vieja a la actual. Empiezan en domingo; la primera y la última pueden venir incompletas.
    let weeks: [[Day]]
    let fetchedAt: Date

    /// El último día del cuadro es hoy.
    var today: Day? { weeks.last?.last }

    /// El perfil con lo que hiciste ese día.
    func activity(on day: Day) -> URL {
        profile.appending(queryItems: [URLQueryItem(name: "tab", value: "overview"),
                                       URLQueryItem(name: "from", value: day.date),
                                       URLQueryItem(name: "to", value: day.date)])
    }

    // MARK: - Consulta

    static let query = """
    {viewer{login url contributionsCollection{contributionCalendar{totalContributions \
    weeks{contributionDays{date contributionCount contributionLevel}}}}}}
    """

    init(response: Data, fetchedAt: Date) throws {
        let viewer = try JSONDecoder().decode(Response.self, from: response).data.viewer
        let calendar = viewer.contributionsCollection.contributionCalendar
        login = viewer.login
        profile = viewer.url
        total = calendar.totalContributions
        weeks = calendar.weeks.map { week in
            week.contributionDays.map {
                Day(date: $0.date, count: $0.contributionCount, level: Self.levels[$0.contributionLevel] ?? 0)
            }
        }
        self.fetchedAt = fetchedAt
    }

    private static let levels = ["NONE": 0, "FIRST_QUARTILE": 1, "SECOND_QUARTILE": 2, "THIRD_QUARTILE": 3,
                                 "FOURTH_QUARTILE": 4]

    private struct Response: Decodable {
        struct Payload: Decodable { let viewer: Viewer }
        struct Viewer: Decodable {
            let login: String
            let url: URL
            let contributionsCollection: Collection
        }
        struct Collection: Decodable { let contributionCalendar: Year }
        struct Year: Decodable {
            let totalContributions: Int
            let weeks: [Week]
        }
        struct Week: Decodable { let contributionDays: [DayEntry] }
        struct DayEntry: Decodable {
            let date: String
            let contributionCount: Int
            let contributionLevel: String
        }
        let data: Payload
    }
}
