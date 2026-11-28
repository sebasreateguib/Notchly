import Foundation
import os

/// Servidor de Unix domain socket donde los hooks de los agentes mandan sus eventos.
///
/// Protocolo: el helper se conecta, manda un JSON (el que Claude Code le pasa al hook por stdin)
/// y cierra. Un socket local y no un puerto TCP: solo procesos de tu usuario pueden escribir
/// (permisos 600) y no se expone nada a la red.
///
/// Todo lo de red corre en una cola propia; cada mensaje completo se entrega con `onMessage`.
final class AgentSocketServer: @unchecked Sendable {
    /// `~/Library/Application Support/com.notchly.Notchly/agents.sock`.
    static let defaultPath: String = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = support.appendingPathComponent("com.notchly.Notchly", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("agents.sock").path
    }()

    /// Un mensaje no puede pasar de esto (un `tool_input` con un archivo entero cabe de sobra).
    private static let maxMessageSize = 4 * 1024 * 1024

    private let path: String
    private let onMessage: @Sendable (Data) -> Void
    private let queue = DispatchQueue(label: "com.notchly.agents.socket")
    private var listener: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private let log = Logger(subsystem: "com.notchly.Notchly", category: "AgentSocket")

    init(path: String = AgentSocketServer.defaultPath, onMessage: @escaping @Sendable (Data) -> Void) {
        self.path = path
        self.onMessage = onMessage
    }

    func start() {
        queue.async { self.open() }
    }

    func stop() {
        queue.sync {
            acceptSource?.cancel()
            acceptSource = nil
            if listener >= 0 { close(listener) }
            listener = -1
            unlink(path)
        }
    }

    private func open() {
        unlink(path)  // un socket viejo de una ejecución anterior
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return log.error("socket() failed: \(errno)") }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            close(fd)
            return log.error("Socket path is too long: \(self.path, privacy: .public)")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            return log.error("bind/listen failed: \(errno)")
        }
        chmod(path, 0o600)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listener = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClients() }
        source.resume()
        acceptSource = source
        log.debug("Listening on \(self.path, privacy: .public)")
    }

    private func acceptClients() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }  // EAGAIN: no hay más por ahora
            // El socket aceptado hereda O_NONBLOCK: se pasa a bloqueante con un tiempo máximo,
            // así un helper colgado no traba nada.
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.read(client) }
        }
    }

    private func read(_ client: Int32) {
        defer { close(client) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count < Self.maxMessageSize {
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { break }  // 0: el helper cerró; < 0: error o tiempo agotado
            data.append(contentsOf: buffer[0..<count])
        }
        guard !data.isEmpty else { return }
        onMessage(data)
    }
}
