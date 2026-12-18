import AppKit
import SwiftUI

/// Los repos con actividad más reciente, debajo del cuadro: el último commit, hace cuánto fue y, solo si hay
/// algo que contar, el CI, las estrellas, los issues, los PRs y la última versión.
struct RepositoryList: View {
    let repositories: [GitHubRepository]?
    /// Los tuyos van sin el dueño.
    let login: String?
    let failed: Bool

    static let rowHeight: CGFloat = 24
    /// Se ven cuatro y el comienzo del quinto, para que se note que hay más.
    static let height: CGFloat = rowHeight * 4 + 12

    var body: some View {
        Group {
            if let repositories, !repositories.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(repositories) { repository in
                            RepositoryRow(repository: repository, showsOwner: repository.owner != login)
                        }
                    }
                    // Para que el último pueda subir por encima del desvanecido.
                    .padding(.bottom, 12)
                }
                // Lo que no cabe se desvanece abajo.
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 16)
                    }
                }
            } else {
                Text(message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: Self.height)
    }

    private var message: LocalizedStringKey {
        if failed { return "Couldn't load your repositories" }
        return repositories == nil ? "Loading repositories…" : "No repositories yet"
    }
}

private struct RepositoryRow: View {
    let repository: GitHubRepository
    let showsOwner: Bool
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            checks
                .frame(width: 11)
            name
                .layoutPriority(1)
            Text(repository.lastCommit ?? "")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.42))
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            badges
                .layoutPriority(2)
            Text(RepositoryAge.short(since: repository.pushedAt))
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 26, alignment: .trailing)
                .layoutPriority(2)
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .frame(height: RepositoryList.rowHeight)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(isHovering ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { NSWorkspace.shared.open(repository.url) }
        .help(repository.lastCommit.map { "\(repository.id)\n\($0)" } ?? repository.id)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var name: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                if showsOwner {
                    Text(verbatim: repository.owner)
                        .foregroundStyle(.white.opacity(0.5))
                    Text(verbatim: "/")
                        .foregroundStyle(.white.opacity(0.5))
                        .layoutPriority(2)
                }
                // Si no caben los dos, se corta antes el dueño.
                Text(verbatim: repository.name)
                    .foregroundStyle(.white)
                    .layoutPriority(1)
            }
            .font(.system(size: 12, weight: .semibold))
            if repository.isPrivate {
                Image(systemName: "lock.fill")
                    .font(.system(size: 7.5))
                    .foregroundStyle(.white.opacity(0.4))
                    .accessibilityLabel("Private")
            }
        }
        // Un nombre muy largo no se come el commit.
        .frame(maxWidth: 230, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// El CI del último commit; sin CI, un punto apagado que mantiene la columna.
    @ViewBuilder
    private var checks: some View {
        switch repository.checks {
        case .passed: checkIcon("checkmark.circle.fill", Color(red: 57 / 255, green: 211 / 255, blue: 83 / 255), "Checks passed")
        case .failed: checkIcon("xmark.circle.fill", Color(red: 1, green: 0.33, blue: 0.31), "Checks failed")
        case .running: checkIcon("clock.fill", .yellow, "Checks running")
        case nil:
            Circle()
                .fill(.white.opacity(0.2))
                .frame(width: 4, height: 4)
                .accessibilityHidden(true)
        }
    }

    private func checkIcon(_ symbol: String, _ color: Color, _ label: LocalizedStringKey) -> some View {
        Button { open("actions") } label: {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var badges: some View {
        HStack(spacing: 7) {
            if repository.issues > 0 {
                badge("smallcircle.filled.circle", count(repository.issues), "Open issues") { open("issues") }
            }
            if repository.pullRequests > 0 {
                badge("arrow.triangle.pull", count(repository.pullRequests), "Open pull requests") { open("pulls") }
            }
            if repository.stars > 0 {
                badge("star.fill", count(repository.stars), "Stars") { open("stargazers") }
            }
            if let release = repository.release {
                badge("tag.fill", release.tag, "Latest release") { NSWorkspace.shared.open(release.url) }
                    .frame(maxWidth: 80)
            }
        }
        .fixedSize()
    }

    private func badge(_ symbol: String, _ text: String, _ label: LocalizedStringKey,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 2.5) {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .semibold))
                Text(verbatim: text)
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.65))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
    }

    private func count(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName))
    }

    private func open(_ page: String) {
        NSWorkspace.shared.open(repository.url.appending(path: page))
    }
}

/// «now», «5m», «2h», «3d», «6w», «1y».
private enum RepositoryAge {
    static func short(since date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return switch minutes {
        case ..<1: "now"
        case ..<60: "\(minutes)m"
        case ..<(24 * 60): "\(minutes / 60)h"
        case ..<(14 * 24 * 60): "\(minutes / (24 * 60))d"
        case ..<(365 * 24 * 60): "\(minutes / (7 * 24 * 60))w"
        default: "\(minutes / (365 * 24 * 60))y"
        }
    }
}
