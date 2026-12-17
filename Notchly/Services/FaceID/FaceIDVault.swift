import AppKit
import OpenDirectory
import Security
import os

/// Lo que Face ID guarda, en tu llavero de inicio de sesión (solo Notchly lo puede leer sin preguntarte):
/// - tu contraseña de macOS, para escribirla en la pantalla bloqueada cuando te reconoce;
/// - las huellas de tu cara (FaceTemplate).
///
/// Las dos van cifradas con una clave del Secure Enclave de esta Mac (EnclaveSeal), así que una copia del
/// llavero no sirve en otra. Nada sale de la Mac.
enum FaceIDVault {
    private static let service = "com.notchly.faceid"
    private static let passwordAccount = "password"
    private static let templateAccount = "face"
    private static let log = Logger(subsystem: "com.notchly.Notchly", category: "FaceID")

    /// Ya registraste tu cara y tu contraseña.
    static var isSetUp: Bool { hasItem(passwordAccount) && hasItem(templateAccount) }

    /// Comprueba la contraseña de tu usuario de macOS, como la pantalla bloqueada.
    static func verify(password: String) -> Bool {
        guard !password.isEmpty,
              let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication)),
              let record = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
        else { return false }
        return (try? record.verifyPassword(password)) != nil
    }

    static func save(password: String, template: FaceTemplate) -> Bool {
        guard let passwordData = password.data(using: .utf8), let templateData = template.archived() else { return false }
        return store(passwordData, account: passwordAccount) && store(templateData, account: templateAccount)
    }

    static func template() -> FaceTemplate? {
        read(templateAccount).flatMap(FaceTemplate.unarchived)
    }

    static func password() -> String? {
        read(passwordAccount).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Borra la contraseña y tu cara.
    static func erase() {
        for account in [passwordAccount, templateAccount] {
            SecItemDelete(query(account) as CFDictionary)
        }
    }

    /// Cifra con el Secure Enclave lo que guardó una versión anterior, sin tener que registrarse otra vez.
    /// Si algo falla, lo guardado queda como estaba.
    static func sealIfNeeded() {
        guard EnclaveSeal.isAvailable else { return }
        for account in [passwordAccount, templateAccount] {
            guard let data = readRaw(account), !EnclaveSeal.isSealed(data) else { continue }
            let sealed = EnclaveSeal.seal(data, context: account).map { write($0, account: account) } ?? false
            if sealed {
                log.notice("\(account, privacy: .public): cifrado con el Secure Enclave")
            } else {
                log.error("\(account, privacy: .public): no se pudo cifrar con el Secure Enclave")
            }
        }
    }

    // MARK: - Llavero

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func store(_ data: Data, account: String) -> Bool {
        guard EnclaveSeal.isAvailable else { return write(data, account: account) }
        guard let sealed = EnclaveSeal.seal(data, context: account) else { return false }
        return write(sealed, account: account)
    }

    /// Cambia el dato en su lugar si ya existe: nunca se queda a medias, sin el viejo ni el nuevo.
    private static func write(_ data: Data, account: String) -> Bool {
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "Notchly Face ID"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func read(_ account: String) -> Data? {
        guard let data = readRaw(account) else { return nil }
        return EnclaveSeal.isSealed(data) ? EnclaveSeal.open(data, context: account) : data
    }

    private static func readRaw(_ account: String) -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func hasItem(_ account: String) -> Bool {
        var request = query(account)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(request as CFDictionary, nil) == errSecSuccess
    }
}

/// Escribe tu contraseña en el campo de la pantalla bloqueada y aprieta Return, como si la tecleara.
/// Necesita el permiso de Accesibilidad (el mismo de las teclas de volumen).
enum LoginTyper {
    static func type(_ password: String) {
        // Fuera del hilo principal: son unos milisegundos por letra.
        DispatchQueue.global(qos: .userInteractive).async {
            let source = CGEventSource(stateID: .hidSystemState)
            // Un respiro para que el campo de contraseña tenga el foco.
            usleep(150_000)
            for character in password {
                let utf16 = Array(String(character).utf16)
                for isDown in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                    event.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                    event.post(tap: .cghidEventTap)
                    usleep(12_000)
                }
            }
            usleep(50_000)
            for isDown in [true, false] {
                CGEvent(keyboardEventSource: source, virtualKey: 0x24, keyDown: isDown)?.post(tap: .cghidEventTap)  // Return
                usleep(15_000)
            }
        }
    }
}
