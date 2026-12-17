import CryptoKit
import Foundation
import Security

/// Cifra datos para que solo esta Mac los pueda abrir: la clave privada vive en el Secure Enclave y no
/// sale de ahí. Una copia del llavero en otra Mac (Time Machine, migración) no sirve de nada.
///
/// No se usa el llavero de «data protection», que haría algo parecido, porque pide un entitlement con
/// perfil de Apple: con una cuenta gratuita caduca a los 7 días y la app dejaría de abrir.
enum EnclaveSeal {
    /// Al principio de los datos cifrados, para distinguirlos de los de versiones anteriores.
    private static let magic = Data("notchly-enclave-1\n".utf8)

    private struct Sealed: Codable {
        /// La clave del Secure Enclave, envuelta por el propio chip: fuera de esta Mac no se puede usar.
        let key: Data
        let ephemeral: Data
        let box: Data
    }

    /// Las Mac Intel sin chip T2 no tienen Secure Enclave.
    static var isAvailable: Bool { SecureEnclave.isAvailable }

    static func isSealed(_ data: Data) -> Bool { data.starts(with: magic) }

    /// `context` queda atado al cifrado: lo que se cerró como una cosa no se abre como otra.
    static func seal(_ data: Data, context: String) -> Data? {
        // «After first unlock»: Face ID lee la contraseña con la pantalla bloqueada.
        guard isAvailable,
              let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                                           .privateKeyUsage, nil),
              let enclaveKey = try? SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
        else { return nil }
        let ephemeral = P256.KeyAgreement.PrivateKey()
        guard let secret = try? ephemeral.sharedSecretFromKeyAgreement(with: enclaveKey.publicKey),
              let box = try? AES.GCM.seal(data, using: symmetricKey(secret, context)).combined,
              let body = try? JSONEncoder().encode(Sealed(key: enclaveKey.dataRepresentation,
                                                          ephemeral: ephemeral.publicKey.rawRepresentation, box: box))
        else { return nil }
        let sealed = magic + body
        // Nunca devolver algo que después no se pueda abrir.
        return open(sealed, context: context) == data ? sealed : nil
    }

    static func open(_ data: Data, context: String) -> Data? {
        guard isSealed(data),
              let sealed = try? JSONDecoder().decode(Sealed.self, from: data.dropFirst(magic.count)),
              let enclaveKey = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: sealed.key),
              let ephemeral = try? P256.KeyAgreement.PublicKey(rawRepresentation: sealed.ephemeral),
              let secret = try? enclaveKey.sharedSecretFromKeyAgreement(with: ephemeral),
              let box = try? AES.GCM.SealedBox(combined: sealed.box)
        else { return nil }
        return try? AES.GCM.open(box, using: symmetricKey(secret, context))
    }

    private static func symmetricKey(_ secret: SharedSecret, _ context: String) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: Data(context.utf8),
                                       outputByteCount: 32)
    }
}
