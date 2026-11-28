import AppKit
import SwiftUI

/// Iconos de los agentes, desde archivos que pone el usuario. Se busca en este orden:
/// 1. El elegido en Ajustes → Agentes (`~/Library/Application Support/com.notchly.Notchly/AgentIcons/`).
/// 2. La carpeta `assets/` del proyecto, que se copia dentro de la app al compilar
///    (`assets/claude.svg`, `assets/codex.svg`… con el nombre de `AgentKind`).
/// 3. Si no hay ninguno, la mascota pixel-art de Notchly.
/// Formatos: SVG, PDF o PNG (macOS abre los tres con `NSImage`). Un SVG que macOS no sabe dibujar
/// (máscaras o filtros) sale vacío: se detecta y se ignora.
@MainActor
@Observable
final class AgentIconLibrary {
    static let shared = AgentIconLibrary()

    private(set) var icons: [AgentKind: NSImage] = [:]

    static let allowedExtensions = ["svg", "pdf", "png"]

    static let directory: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = support.appendingPathComponent("com.notchly.Notchly/AgentIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private init() {
        reload()
    }

    func icon(for agent: AgentKind) -> NSImage? {
        icons[agent]
    }

    /// Si elegiste un icono propio para este agente en Ajustes → Agentes.
    private(set) var userIcons: Set<AgentKind> = []

    func hasUserIcon(for agent: AgentKind) -> Bool {
        userIcons.contains(agent)
    }

    func reload() {
        var loaded: [AgentKind: NSImage] = [:]
        userIcons = Set(AgentKind.allCases.filter { agent in
            Self.allowedExtensions.contains {
                FileManager.default.fileExists(atPath: Self.directory.appendingPathComponent("\(agent.rawValue).\($0)").path)
            }
        })
        for agent in AgentKind.allCases {
            for url in candidates(for: agent) {
                guard let image = NSImage(contentsOf: url), Self.drawsSomething(image) else { continue }
                // Logos negros: se usan como plantilla y se pintan de blanco (ver AnimatedAgentIcon).
                image.isTemplate = agent.hasMonochromeIcon
                loaded[agent] = image
                break
            }
        }
        icons = loaded
    }

    /// Copia el archivo elegido como el icono del agente (reemplaza al anterior).
    func setIcon(from source: URL, for agent: AgentKind) throws {
        removeIcon(for: agent)
        let target = Self.directory.appendingPathComponent("\(agent.rawValue).\(source.pathExtension.lowercased())")
        try FileManager.default.copyItem(at: source, to: target)
        reload()
    }

    func removeIcon(for agent: AgentKind) {
        for ext in Self.allowedExtensions {
            try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent("\(agent.rawValue).\(ext)"))
        }
        reload()
    }

    /// Primero el de Ajustes, después el de `assets/` dentro de la app.
    private func candidates(for agent: AgentKind) -> [URL] {
        let user = Self.allowedExtensions
            .map { Self.directory.appendingPathComponent("\(agent.rawValue).\($0)") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let bundled = Self.allowedExtensions.compactMap {
            Bundle.main.url(forResource: agent.rawValue, withExtension: $0, subdirectory: "assets")
        }
        return user + bundled
    }

    /// `false` si al dibujarla no queda ni un pixel (un SVG con efectos que macOS no soporta).
    private static func drawsSomething(_ image: NSImage) -> Bool {
        let side = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return true }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        for y in 0..<side {
            for x in 0..<side where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                return true
            }
        }
        return false
    }
}

/// Anima el icono del agente moviendo la imagen entera, sin tocar su dibujo. Nunca sube ni baja:
/// | Estado | Movimiento |
/// |---|---|
/// | Pensando | quieto, y una franja de luz lo recorre de lado a lado (brillo) |
/// | Leyendo | se inclina de un lado a otro, como leyendo una línea |
/// | Editando | camina de un lado al otro del ala, dando pasitos (paseo) |
/// | Ejecutando | da pasitos de lado a lado |
/// | Te necesita | late: dos pulsos rápidos y un descanso, con un "!" amarillo |
/// | Esperando | quieto |
/// | Terminado | quieto, con un ✓ verde |
/// | Error | tiembla de lado y una ✕ roja |
struct AnimatedAgentIcon: View {
    let image: NSImage
    let state: AgentState
    let size: CGFloat
    /// `false`: el logo queda quieto (solo el de Claude se mueve). El "!", el ✓ y la ✕ se ven igual.
    var animated = true

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                icon(Self.motion(for: state, at: context.date.timeIntervalSinceReferenceDate, size: size))
            }
        } else {
            icon(Motion())
        }
    }

    private func icon(_ motion: Motion) -> some View {
        Image(nsImage: image)
            .renderingMode(image.isTemplate ? .template : .original)
            .resizable()
            .interpolation(.high)
            .foregroundStyle(.white)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .overlay { if let shine = motion.shine { sheen(at: shine) } }
            .scaleEffect(motion.scale)
            .scaleEffect(x: motion.scaleX, y: motion.scaleY, anchor: .bottom)
            .rotationEffect(.degrees(motion.rotation), anchor: .bottom)
            .offset(x: motion.x, y: motion.y)
            .overlay(alignment: .topTrailing) { AgentStateBadge(state: state, size: size) }
    }

    /// Una franja de luz inclinada, recortada con la forma del logo. `phase`: 0 a la izquierda,
    /// 1 a la derecha.
    private func sheen(at phase: CGFloat) -> some View {
        LinearGradient(stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: .white.opacity(0.75), location: 0.5),
            .init(color: .white.opacity(0), location: 1),
        ], startPoint: .leading, endPoint: .trailing)
        .frame(width: size * 0.45, height: size * 1.6)
        .rotationEffect(.degrees(18))
        .offset(x: (phase - 0.5) * size * 1.7)
        .frame(width: size, height: size)
        .mask {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        }
        .allowsHitTesting(false)
    }

    private struct Motion {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rotation: Double = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        /// Tamaño entero, desde el centro (el latido).
        var scale: CGFloat = 1
        /// Dónde va la franja de luz (0 a 1); `nil` sin brillo.
        var shine: CGFloat?
    }

    /// Solo movimientos de costado, giros y cambios de tamaño entero; nada de subir y bajar.
    private static func motion(for state: AgentState, at time: TimeInterval, size: CGFloat) -> Motion {
        let unit = size / 12
        var motion = Motion()
        switch state {
        case .thinking:
            // Brillo: cruza en 1,4 s y descansa 0,8 s.
            let phase = time.truncatingRemainder(dividingBy: 2.2) / 1.4
            if phase <= 1 { motion.shine = CGFloat(easeInOut(phase)) * 1.2 - 0.1 }
        case .reading:
            motion.rotation = sin(time * 2) * 7
        case .editing:
            // Paseo: va y vuelve por el ala en 2,4 s, con cuatro pasitos por vuelta.
            let cycle = time.truncatingRemainder(dividingBy: 2.4) / 2.4
            motion.x = -cos(cycle * 2 * .pi) * size * 0.22
            motion.rotation = sin(cycle * 8 * .pi) * 6
        case .running:
            motion.x = sin(time * 12) * unit
            motion.rotation = sin(time * 12) * 6
        case .waiting:
            motion.scale = heartbeat(time.truncatingRemainder(dividingBy: 1.4) / 1.4)
        case .error:
            motion.x = sin(time * 40) * unit * 0.8
        case .idle, .done:
            break
        }
        return motion
    }

    /// Latido: 1 → 1,14 → 0,96 → 1,10 → 1 en el primer 40 % del ciclo, y quieto el resto.
    private static func heartbeat(_ phase: Double) -> CGFloat {
        let keys: [(Double, Double)] = [(0, 1), (0.1, 1.14), (0.2, 0.96), (0.3, 1.1), (0.4, 1)]
        guard phase < 0.4 else { return 1 }
        for index in 1..<keys.count where phase <= keys[index].0 {
            let (t0, v0) = keys[index - 1]
            let (t1, v1) = keys[index]
            return CGFloat(v0 + (v1 - v0) * easeInOut((phase - t0) / (t1 - t0)))
        }
        return 1
    }

    private static func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
    }
}
