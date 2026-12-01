import AppKit
import QuickLookThumbnailing

/// Una descarga en curso (o recién terminada, mientras se prepara su tarjeta).
struct DownloadActivity: Equatable {
    let id: UUID
    /// 0 a 1; `nil` si el navegador no sabe cuánto pesa.
    var fraction: Double?
    var isComplete = false
}

/// Un archivo que terminó de bajar.
struct FinishedDownload: Equatable {
    let id: UUID
    let name: String
    /// Bytes; 0 si no se sabe.
    let size: Int64
    let folder: String
    let thumbnail: NSImage?
}

/// Las descargas de la carpeta Descargas, con su avance.
///
/// Safari, Chrome (y los que usan su motor) y Firefox publican un `Progress` de macOS por cada
/// descarga, el mismo que pinta la barra sobre el icono del archivo en el Finder. Aquí nos
/// suscribimos a los de esa carpeta. El avance no necesita permisos; para reconocer el archivo
/// terminado (y su miniatura) sí hace falta el de la carpeta Descargas.
@MainActor
final class DownloadService {
    /// La descarga que se muestra (la más nueva); `nil` si no queda ninguna.
    var onChange: ((DownloadActivity?) -> Void)?
    /// Terminó una. Llega antes que el `onChange` que la quita.
    var onFinished: ((FinishedDownload) -> Void)?

    /// Cuánto se ve la descarga al 100 % antes de pasar a la tarjeta del archivo.
    private static let completeHold: TimeInterval = 0.9
    /// Extensiones de un archivo a medio bajar (Chrome, Safari, Firefox).
    private static let partialExtensions: Set<String> = ["crdownload", "download", "part"]

    private struct Tracked {
        let id: UUID
        let progress: Progress
        let url: URL?
        /// Números de archivo (inodo) vistos mientras bajaba: al terminar, el navegador lo renombra
        /// y así se encuentra con su nombre final.
        var fileNumbers: Set<UInt64> = []
        var isComplete = false
    }

    private let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private var subscriber: Any?
    private var tracked: [Tracked] = []
    private var timer: Timer?
    private var current: DownloadActivity?
    /// Ya se pudo leer la carpeta. Antes de eso no se toca ningún archivo: la pregunta de permiso de
    /// macOS detendría la app hasta que respondas.
    private var canReadFolder = false

    func start() {
        guard subscriber == nil else { return }
        requestFolderAccess()
        subscriber = Progress.addSubscriber(forFileURL: directory) { [weak self] progress in
            let id = UUID()
            // macOS llama a los dos bloques en el hilo principal.
            MainActor.assumeIsolated { self?.published(progress, id: id) }
            return { [weak self] in MainActor.assumeIsolated { self?.unpublished(id) } }
        }
    }

    func stop() {
        guard let subscriber else { return }
        Progress.removeSubscriber(subscriber)
        self.subscriber = nil
        tracked.removeAll()
        timer?.invalidate()
        timer = nil
        update()
    }

    /// La primera lectura va fuera del hilo principal: ahí macOS pregunta si se puede.
    private func requestFolderAccess() {
        let directory = directory
        Task.detached { [weak self] in
            let allowed = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) != nil
            await self?.folderAccessAnswered(allowed)
        }
    }

    private func folderAccessAnswered(_ allowed: Bool) {
        canReadFolder = allowed
    }

    private func published(_ progress: Progress, id: UUID) {
        let operation = progress.userInfo[.fileOperationKindKey] as? String
        let downloads: [String] = [Progress.FileOperationKind.downloading.rawValue,
                                   Progress.FileOperationKind.receiving.rawValue]
        // Copiar o descomprimir también publican avance: no son descargas.
        if let operation, !downloads.contains(operation) { return }
        // Uno que ya llegó terminado es de antes.
        guard !progress.isFinished else { return }
        tracked.append(Tracked(id: id, progress: progress,
                               url: progress.userInfo[.fileURLKey] as? URL))
        startPolling()
        poll()
    }

    private func unpublished(_ id: UUID) {
        guard let index = tracked.firstIndex(where: { $0.id == id }), !tracked[index].isComplete else { return }
        let item = tracked[index]
        if item.progress.isCancelled {
            remove(id)
        } else {
            complete(id)
        }
    }

    private func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func poll() {
        var finished: [UUID] = []
        for index in tracked.indices where !tracked[index].isComplete {
            if canReadFolder, let url = tracked[index].url {
                tracked[index].fileNumbers.formUnion(Self.fileNumbers(at: url))
            }
            let progress = tracked[index].progress
            if !progress.isIndeterminate, progress.isFinished { finished.append(tracked[index].id) }
        }
        finished.forEach(complete)
        update()
    }

    /// Dejó de publicarse o llegó al 100 %: si el archivo quedó entero, sale su tarjeta.
    private func complete(_ id: UUID) {
        guard let index = tracked.firstIndex(where: { $0.id == id }) else { return }
        tracked[index].isComplete = true
        let item = tracked[index]
        let reachedEnd = !item.progress.isIndeterminate && item.progress.fractionCompleted > 0.999
        update()
        Task { [weak self] in
            // El navegador todavía puede estar renombrando el archivo.
            try? await Task.sleep(for: .seconds(Self.completeHold))
            guard let self, self.tracked.contains(where: { $0.id == id }) else { return }
            guard let file = self.finalFile(of: item, reachedEnd: reachedEnd) else {
                self.remove(id)  // se canceló o falló
                return
            }
            let thumbnail = self.canReadFolder ? await Self.thumbnail(of: file) : nil
            guard self.tracked.contains(where: { $0.id == id }) else { return }
            let attributes = self.canReadFolder
                ? try? FileManager.default.attributesOfItem(atPath: file.path) : nil
            let size = (attributes?[.size] as? NSNumber)?.int64Value ?? max(0, item.progress.totalUnitCount)
            self.onFinished?(FinishedDownload(
                id: id, name: file.lastPathComponent, size: size,
                folder: file.deletingLastPathComponent().lastPathComponent, thumbnail: thumbnail))
            self.remove(id)
        }
    }

    private func finalFile(of item: Tracked, reachedEnd: Bool) -> URL? {
        // «archivo.zip.download» y «archivo.zip.part» → «archivo.zip».
        let named = item.url.map {
            Self.partialExtensions.contains($0.pathExtension.lowercased()) ? $0.deletingPathExtension() : $0
        }
        // Sin permiso para mirar la carpeta, solo queda creerle al avance.
        guard canReadFolder else { return reachedEnd ? named : nil }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let renamed = files.first { file in
            !Self.partialExtensions.contains(file.pathExtension.lowercased())
                && Self.fileNumber(at: file).map(item.fileNumbers.contains) == true
        }
        if let renamed { return renamed }
        guard reachedEnd, let named, FileManager.default.fileExists(atPath: named.path) else { return nil }
        return named
    }

    private func remove(_ id: UUID) {
        tracked.removeAll { $0.id == id }
        if tracked.isEmpty {
            timer?.invalidate()
            timer = nil
        }
        update()
    }

    private func update() {
        let activity = tracked.last.map(Self.activity)
        guard activity != current else { return }
        current = activity
        onChange?(activity)
    }

    private static func activity(_ item: Tracked) -> DownloadActivity {
        if item.isComplete { return DownloadActivity(id: item.id, fraction: 1, isComplete: true) }
        guard !item.progress.isIndeterminate else { return DownloadActivity(id: item.id) }
        let fraction = min(1, max(0, item.progress.fractionCompleted))
        // Redondeado: así la vista solo cambia cuando se nota.
        return DownloadActivity(id: item.id, fraction: (fraction * 200).rounded() / 200)
    }

    /// El archivo y, si es una carpeta (el «.download» de Safari), lo que lleva dentro.
    private static func fileNumbers(at url: URL) -> Set<UInt64> {
        var numbers: Set<UInt64> = []
        if let number = fileNumber(at: url) { numbers.insert(number) }
        if url.pathExtension.lowercased() == "download",
           let inside = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            for file in inside where file.lastPathComponent != "Info.plist" {
                if let number = fileNumber(at: file) { numbers.insert(number) }
            }
        }
        return numbers
    }

    private static func fileNumber(at url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    /// La vista previa del archivo, o su icono.
    private static func thumbnail(of url: URL) async -> NSImage {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 40, height: 40), scale: 2, representationTypes: .thumbnail)
        let image: CGImage? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.cgImage)
            }
        }
        guard let image else { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSImage(cgImage: image, size: .zero)
    }
}
