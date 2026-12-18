import Foundation

/// Un repositorio de la lista: los últimos en los que se subió algo, tuyos, de tus organizaciones o donde
/// colaboras.
struct GitHubRepository: Codable, Equatable, Identifiable, Sendable {
    /// Cómo salieron las revisiones (CI) del último commit.
    enum Checks: String, Codable, Sendable { case passed, failed, running }

    struct Release: Codable, Equatable, Sendable {
        let tag: String
        let url: URL
    }

    let owner: String
    let name: String
    let url: URL
    let isPrivate: Bool
    let pushedAt: Date
    let stars: Int
    let issues: Int
    let pullRequests: Int
    let release: Release?
    /// La primera línea del último commit de la rama principal.
    let lastCommit: String?
    /// `nil`: no tiene CI.
    let checks: Checks?

    var id: String { "\(owner)/\(name)" }

    // MARK: - Consulta

    static let query = """
    {viewer{repositories(first:20,ownerAffiliations:[OWNER,COLLABORATOR,ORGANIZATION_MEMBER],\
    orderBy:{field:PUSHED_AT,direction:DESC}){nodes{name owner{login} url isPrivate isArchived pushedAt \
    stargazerCount issues(states:OPEN){totalCount} pullRequests(states:OPEN){totalCount} \
    latestRelease{tagName url} defaultBranchRef{target{... on Commit{messageHeadline statusCheckRollup{state}}}}}}}}
    """

    /// Cuántos se muestran (los archivados no).
    private static let limit = 12

    static func list(from response: Data) throws -> [GitHubRepository] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Response.self, from: response).data.viewer.repositories.nodes
            // Uno que no puedas leer (una organización que pide otra autorización, por ejemplo) viene vacío.
            .compactMap { $0 }
            .filter { !$0.isArchived }
            .prefix(limit)
            .map(GitHubRepository.init)
    }

    private init(_ node: Response.Node) {
        owner = node.owner.login
        name = node.name
        url = node.url
        isPrivate = node.isPrivate
        pushedAt = node.pushedAt ?? .distantPast
        stars = node.stargazerCount
        issues = node.issues.totalCount
        pullRequests = node.pullRequests.totalCount
        release = node.latestRelease.map { Release(tag: $0.tagName, url: $0.url) }
        let commit = node.defaultBranchRef?.target
        lastCommit = commit?.messageHeadline
        checks = switch commit?.statusCheckRollup?.state {
        case "SUCCESS": .passed
        case "FAILURE", "ERROR": .failed
        case "PENDING", "EXPECTED": .running
        default: nil
        }
    }

    private struct Response: Decodable {
        struct Payload: Decodable { let viewer: Viewer }
        struct Viewer: Decodable { let repositories: List }
        struct List: Decodable { let nodes: [Node?] }
        struct Node: Decodable {
            let name: String
            let owner: Owner
            let url: URL
            let isPrivate: Bool
            let isArchived: Bool
            let pushedAt: Date?
            let stargazerCount: Int
            let issues: Count
            let pullRequests: Count
            let latestRelease: LatestRelease?
            let defaultBranchRef: Branch?
        }
        struct Owner: Decodable { let login: String }
        struct Count: Decodable { let totalCount: Int }
        struct LatestRelease: Decodable {
            let tagName: String
            let url: URL
        }
        struct Branch: Decodable { let target: Commit? }
        struct Commit: Decodable {
            let messageHeadline: String?
            let statusCheckRollup: Rollup?
        }
        struct Rollup: Decodable { let state: String }
        let data: Payload
    }
}
