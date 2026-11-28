import AppKit

/// Un "Space" privado de nivel máximo para el panel del notch.
///
/// Problema: con `.canJoinAllSpaces`, al cambiar de escritorio la ventana se desliza junto con
/// el escritorio, así que se ve un segundo notch moviéndose al lado del físico.
/// Solución: meter la ventana en un Space propio que está por encima de todos y no participa en la
/// transición. Así queda fija sobre el notch físico.
///
/// Usa API privada de CoreGraphics (CGS/SkyLight): una actualización de macOS podría romperla.
/// Misma técnica que boring.notch (`NotchSpaceManager`), que a su vez viene de
/// avaidyam/Parrot (MPL-2.0).
@MainActor
final class NotchSpace {
    /// Nivel reservado por macOS para notificaciones sobre la pantalla bloqueada
    /// (`kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock`).
    static let lockScreenLevel: Int32 = 400

    private let connection: CGSConnectionID
    private let identifier: CGSSpaceID
    private var windowNumbers: Set<Int> = []

    init(level: Int32 = Int32.max) {
        connection = _CGSDefaultConnection()
        // El flag tiene que ser 1: con otro valor, Finder dibuja los iconos del escritorio en este Space.
        identifier = CGSSpaceCreate(connection, 1, nil)
        CGSSpaceSetAbsoluteLevel(connection, identifier, level)
        CGSShowSpaces(connection, [NSNumber(value: identifier)] as CFArray)
    }

    func add(_ window: NSWindow) {
        guard windowNumbers.insert(window.windowNumber).inserted else { return }
        CGSAddWindowsToSpaces(connection, [window.windowNumber] as CFArray, [NSNumber(value: identifier)] as CFArray)
    }

    func remove(_ window: NSWindow) {
        guard windowNumbers.remove(window.windowNumber) != nil else { return }
        CGSRemoveWindowsFromSpaces(connection, [window.windowNumber] as CFArray, [NSNumber(value: identifier)] as CFArray)
    }

    /// Hay que llamarlo al salir de la app: el Space no se destruye solo.
    func destroy() {
        CGSHideSpaces(connection, [NSNumber(value: identifier)] as CFArray)
        CGSSpaceDestroy(connection, identifier)
    }
}

// MARK: - API privada de CGS

private typealias CGSConnectionID = Int32
private typealias CGSSpaceID = UInt64

@_silgen_name("_CGSDefaultConnection")
private func _CGSDefaultConnection() -> CGSConnectionID

@_silgen_name("CGSSpaceCreate")
private func CGSSpaceCreate(_ cid: CGSConnectionID, _ flag: Int32, _ options: CFDictionary?) -> CGSSpaceID

@_silgen_name("CGSSpaceDestroy")
private func CGSSpaceDestroy(_ cid: CGSConnectionID, _ space: CGSSpaceID)

@_silgen_name("CGSSpaceSetAbsoluteLevel")
private func CGSSpaceSetAbsoluteLevel(_ cid: CGSConnectionID, _ space: CGSSpaceID, _ level: Int32)

@_silgen_name("CGSAddWindowsToSpaces")
private func CGSAddWindowsToSpaces(_ cid: CGSConnectionID, _ windows: CFArray, _ spaces: CFArray)

@_silgen_name("CGSRemoveWindowsFromSpaces")
private func CGSRemoveWindowsFromSpaces(_ cid: CGSConnectionID, _ windows: CFArray, _ spaces: CFArray)

@_silgen_name("CGSShowSpaces")
private func CGSShowSpaces(_ cid: CGSConnectionID, _ spaces: CFArray)

@_silgen_name("CGSHideSpaces")
private func CGSHideSpaces(_ cid: CGSConnectionID, _ spaces: CFArray)
