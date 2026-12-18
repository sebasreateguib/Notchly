import AppKit
import SwiftUI

/// El área de GitHub del notch abierto: el cuadro de contribuciones del último año, como en tu perfil, y
/// debajo tus repos (RepositoryList). Al pasar el cursor por un día dice cuántas hiciste; con un clic abre
/// ese día en GitHub.
struct GitHubView: View {
    let github: GitHubService
    /// Se está viendo (el notch abierto, en esta área): solo entonces se consulta.
    let isVisible: Bool

    static let size = CGSize(width: ContributionGrid.labelWidth + ContributionGrid.width,
                             height: yearHeight + listGap + RepositoryList.height)
    private static let yearHeight: CGFloat = 124
    /// Entre el cuadro y los repos, con una línea en el medio.
    private static let listGap: CGFloat = 15

    @State private var hovered: ContributionGrid.Cell?

    var body: some View {
        Group {
            if let contributions = github.contributions {
                content(contributions)
            } else if let problem = github.problem {
                GitHubPrompt(problem: problem, isLoading: github.isLoading) { github.refresh() }
            } else {
                content(nil)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onChange(of: isVisible, initial: true) { _, visible in
            if visible { github.refreshIfNeeded() } else { hovered = nil }
        }
    }

    private func content(_ contributions: GitHubContributions?) -> some View {
        VStack(spacing: 0) {
            year(contributions)
                .frame(height: Self.yearHeight)
            Rectangle()
                .fill(.white.opacity(0.1))
                .frame(height: 0.5)
                .frame(height: Self.listGap)
            RepositoryList(repositories: github.repositories, login: contributions?.login,
                           failed: github.repositoriesFailed)
                // El realce de las filas sobresale un poco, para que el texto quede alineado con el cuadro.
                .padding(.horizontal, -6)
        }
    }

    /// Sin datos todavía, el cuadro vacío: así nada salta de lugar cuando llegan.
    private func year(_ contributions: GitHubContributions?) -> some View {
        VStack(spacing: 0) {
            header(contributions)
                .frame(height: 16)
            Spacer(minLength: 0)
            ContributionGrid(weeks: contributions?.weeks ?? ContributionGrid.emptyWeeks, hovered: $hovered) { day in
                if let contributions { NSWorkspace.shared.open(contributions.activity(on: day)) }
            }
            .allowsHitTesting(contributions != nil)
            .accessibilityElement()
            .accessibilityLabel(contributions.map { "\($0.total) contributions in the last year" } ?? "Loading")
            Spacer(minLength: 0)
            footer(contributions)
                .frame(height: 14)
        }
    }

    private func header(_ contributions: GitHubContributions?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if let contributions {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(contributions.total.formatted())
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("contributions in the last year")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Text(caption(contributions))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(hovered == nil ? ContributionGrid.levels[4] : .white)
            } else {
                Text("Loading contributions…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
            }
        }
        .lineLimit(1)
    }

    /// El día bajo el cursor o, si no hay, lo de hoy.
    private func caption(_ contributions: GitHubContributions) -> String {
        guard let day = hovered?.day else { return "\((contributions.today?.count ?? 0).formatted()) today" }
        let count = switch day.count {
        case 0: "No contributions"
        case 1: "1 contribution"
        default: "\(day.count.formatted()) contributions"
        }
        return "\(count) · \(ContributionDate.long(day.date))"
    }

    private func footer(_ contributions: GitHubContributions?) -> some View {
        HStack(spacing: 5) {
            if let contributions {
                Button { NSWorkspace.shared.open(contributions.profile) } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: "@\(contributions.login)")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 7.5, weight: .bold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open your GitHub profile")
                if github.problem != nil {
                    Text("· Couldn't update")
                }
            }
            Spacer()
            Text("Less")
            HStack(spacing: ContributionGrid.gap) {
                ForEach(ContributionGrid.levels.indices, id: \.self) { level in
                    RoundedRectangle(cornerRadius: ContributionGrid.corner, style: .continuous)
                        .fill(ContributionGrid.levels[level])
                        .frame(width: ContributionGrid.cell, height: ContributionGrid.cell)
                }
            }
            Text("More")
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.white.opacity(0.45))
    }
}

// MARK: - El cuadro

/// Una columna por semana y una fila por día, de domingo a sábado. Se dibuja una vez y no se anima: quieto
/// no gasta nada.
private struct ContributionGrid: View {
    struct Cell: Equatable {
        let column: Int
        let row: Int
        let day: GitHubContributions.Day
    }

    let weeks: [[GitHubContributions.Day]]
    @Binding var hovered: Cell?
    let onOpen: (GitHubContributions.Day) -> Void

    static let cell: CGFloat = 7.5
    static let gap: CGFloat = 2
    static let corner: CGFloat = 1.75
    static let pitch = cell + gap
    static let columns = 53
    static let width = CGFloat(columns) * pitch - gap
    static let height = 7 * pitch - gap
    /// Los días de la semana, a la izquierda.
    static let labelWidth: CGFloat = 25
    private static let monthHeight: CGFloat = 13

    /// Los verdes de GitHub en modo oscuro. El vacío es más claro que el suyo: aquí el fondo es negro.
    static let levels = [Color.white.opacity(0.09),
                         Color(red: 14 / 255, green: 68 / 255, blue: 41 / 255),
                         Color(red: 0, green: 109 / 255, blue: 50 / 255),
                         Color(red: 38 / 255, green: 166 / 255, blue: 65 / 255),
                         Color(red: 57 / 255, green: 211 / 255, blue: 83 / 255)]

    /// Un año sin datos.
    static let emptyWeeks = Array(repeating: Array(repeating: GitHubContributions.Day(date: "", count: 0, level: 0),
                                                   count: 7), count: columns)

    /// GitHub a veces manda 54 semanas: se ven las últimas 53.
    private var shown: [[GitHubContributions.Day]] { Array(weeks.suffix(Self.columns)) }

    var body: some View {
        let weeks = shown
        VStack(alignment: .leading, spacing: 0) {
            months(weeks)
                .frame(width: Self.width, height: Self.monthHeight, alignment: .topLeading)
                .padding(.leading, Self.labelWidth)
            HStack(spacing: 0) {
                weekdays
                    .frame(width: Self.labelWidth, height: Self.height, alignment: .topLeading)
                squares(weeks)
            }
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(.white.opacity(0.45))
    }

    private func squares(_ weeks: [[GitHubContributions.Day]]) -> some View {
        Canvas { graphics, _ in
            for (column, week) in weeks.enumerated() {
                for (index, day) in week.enumerated() {
                    let row = Self.row(of: index, in: week, column: column)
                    graphics.fill(Path(roundedRect: Self.rect(column, row), cornerRadius: Self.corner, style: .continuous),
                                  with: .color(Self.levels[min(max(day.level, 0), 4)]))
                }
            }
        }
        .frame(width: Self.width, height: Self.height)
        .overlay(alignment: .topLeading) {
            if let hovered {
                RoundedRectangle(cornerRadius: Self.corner + 1, style: .continuous)
                    .strokeBorder(.white, lineWidth: 1)
                    .frame(width: Self.cell + 2, height: Self.cell + 2)
                    .offset(x: CGFloat(hovered.column) * Self.pitch - 1, y: CGFloat(hovered.row) * Self.pitch - 1)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            let cell: Cell? = if case .active(let point) = phase { Self.cell(at: point, in: weeks) } else { nil }
            if cell != hovered { hovered = cell }
        }
        .onTapGesture { point in
            if let cell = Self.cell(at: point, in: weeks) { onOpen(cell.day) }
        }
    }

    /// Lunes, miércoles y viernes, como en GitHub.
    private var weekdays: some View {
        let names = Calendar.current.shortWeekdaySymbols
        return ZStack(alignment: .topLeading) {
            ForEach([1, 3, 5], id: \.self) { row in
                Text(names[row])
                    .fixedSize()
                    .frame(height: Self.cell)
                    .offset(y: CGFloat(row) * Self.pitch)
            }
        }
    }

    /// El nombre del mes sobre la primera semana que empieza en él.
    private func months(_ weeks: [[GitHubContributions.Day]]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.monthStarts(weeks), id: \.column) { start in
                Text(start.name)
                    .fixedSize()
                    .offset(x: CGFloat(start.column) * Self.pitch)
            }
        }
    }

    private static func monthStarts(_ weeks: [[GitHubContributions.Day]]) -> [(column: Int, name: String)] {
        let names = Calendar.current.shortMonthSymbols
        var starts: [(column: Int, name: String)] = []
        var last = 0
        for (column, week) in weeks.enumerated() {
            guard let date = week.first?.date, let month = ContributionDate.month(date), month != last else { continue }
            last = month
            starts.append((column, names[month - 1]))
        }
        // Un mes con muy pocas semanas a la vista (el primero o el último) chocaría con el de al lado o con el borde.
        return starts.enumerated().filter { index, start in
            let next = index + 1 < starts.count ? starts[index + 1].column : weeks.count
            return next - start.column >= (index + 1 < starts.count ? 3 : 2)
        }.map(\.element)
    }

    // MARK: - Medidas

    /// La primera semana viene incompleta por el principio; la última, por el final.
    private static func row(of index: Int, in week: [GitHubContributions.Day], column: Int) -> Int {
        column == 0 ? 7 - week.count + index : index
    }

    private static func rect(_ column: Int, _ row: Int) -> CGRect {
        CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch, width: cell, height: cell)
    }

    /// El día bajo el cursor. El espacio entre cuadritos cuenta como el de al lado, para que no parpadee.
    private static func cell(at point: CGPoint, in weeks: [[GitHubContributions.Day]]) -> Cell? {
        let column = Int((point.x / pitch).rounded(.down)), row = Int((point.y / pitch).rounded(.down))
        guard weeks.indices.contains(column), (0..<7).contains(row) else { return nil }
        let week = weeks[column]
        let index = column == 0 ? row - (7 - week.count) : row
        guard week.indices.contains(index), !week[index].date.isEmpty else { return nil }
        return Cell(column: column, row: row, day: week[index])
    }
}

/// Las fechas de GitHub («2026-12-18») son días, no instantes: se leen y se escriben en la misma zona.
private enum ContributionDate {
    static func month(_ text: String) -> Int? {
        let parts = text.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), (1...12).contains(month) else { return nil }
        return month
    }

    static func long(_ text: String) -> String {
        guard let date = try? Date(text, strategy: .iso8601.year().month().day()) else { return text }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = .gmt
        return date.formatted(style)
    }
}

// MARK: - Sin datos

/// Qué falta para ver el cuadro.
private struct GitHubPrompt: View {
    let problem: GitHubCLI.Failure
    let isLoading: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.white.opacity(0.55))
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                if problem == .notInstalled {
                    button("Get GitHub CLI") { NSWorkspace.shared.open(URL(string: "https://cli.github.com")!) }
                }
                button(isLoading ? "Checking…" : "Try Again", action: onRetry)
                    .disabled(isLoading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var symbol: String {
        switch problem {
        case .notInstalled: "terminal"
        case .notSignedIn: "person.crop.circle.badge.questionmark"
        case .failed: "wifi.exclamationmark"
        }
    }

    private var message: LocalizedStringKey {
        switch problem {
        case .notInstalled: "Install the GitHub CLI and sign in to see your contributions."
        case .notSignedIn: "Run `gh auth login` in Terminal to see your contributions."
        case .failed: "Couldn't reach GitHub."
        }
    }

    private func button(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
