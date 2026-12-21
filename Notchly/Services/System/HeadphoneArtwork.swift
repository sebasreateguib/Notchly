import AppKit

/// La foto de unos audífonos de Apple o Beats, sacada del propio macOS: Notchly no trae ninguna (son de
/// Apple), las lee del sistema de quien la usa al momento de mostrarlas.
///
/// - `CoreBluetoothUI.framework` tiene `AssetPaths*.plist`: el Product ID de Bluetooth (0x2014, 0x2017…)
///   con su nombre y una imagen por color (`B698.icns`, `B453-1-Black.icns`…). Cubre todos los modelos,
///   pero a 64 px.
/// - `HeadphoneAssets.framework` trae fotos de ~1000 px de algunos (AirPods 4, AirPods Pro y AirPods Max
///   por color), en las animaciones de Traducir. Se usan cuando existen.
///
/// Son carpetas privadas: si un macOS las mueve, no hay foto y la vista usa el SF Symbol.
enum HeadphoneArtwork {
    private static let bluetoothUI = "/System/Library/PrivateFrameworks/CoreBluetoothUI.framework/Resources"
    private static let headphoneAssets = "/System/Library/PrivateFrameworks/HeadphoneAssets.framework/Resources"

    /// Lo que macOS sabe de un modelo: su nombre y el archivo de su imagen (con el color, si lo hay).
    struct Entry: Equatable {
        let name: String
        let imageName: String
        let bundle: String?
    }

    /// La foto, sin margen, y si es oscura (unos Beats negros se pierden sobre el notch negro).
    struct Artwork {
        let image: NSImage
        let isDark: Bool
    }

    @MainActor private static var cache: [String: Artwork] = [:]
    @MainActor private static var missing: Set<String> = []

    /// La foto de este modelo y color, recortada a lo que se ve. `nil` si macOS no la tiene.
    @MainActor
    static func image(productID: UInt16, colorID: UInt8?) -> Artwork? {
        let key = String(format: "%04X-%02X", productID, colorID ?? 0xFF)
        if let hit = cache[key] { return hit }
        if missing.contains(key) { return nil }
        guard let entry = entry(productID: productID, colorID: colorID),
              let image = largeImage(for: entry) ?? smallImage(for: entry) else {
            missing.insert(key)
            return nil
        }
        cache[key] = image
        return image
    }

    /// El nombre del modelo según macOS («AirPods Pro», «Beats Studio Pro»…).
    static func modelName(productID: UInt16) -> String? {
        entry(productID: productID, colorID: nil)?.name
    }

    // MARK: - El mapa de macOS

    /// Todos los `AssetPaths*.plist` juntos (el principal y los de modelos nuevos, como `-B788`).
    /// Se lee una vez y no cambia más.
    nonisolated(unsafe) private static let assetPaths: [String: [String: Any]] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: bluetoothUI)) ?? []
        var merged: [String: [String: Any]] = [:]
        // El principal primero: los de cada modelo pisan lo que repitan.
        for file in files.filter({ $0.hasPrefix("AssetPaths") && $0.hasSuffix(".plist") })
            .sorted(by: { $0 == "AssetPaths.plist" ? true : $1 == "AssetPaths.plist" ? false : $0 < $1 }) {
            let url = URL(fileURLWithPath: bluetoothUI).appendingPathComponent(file)
            guard let data = try? Data(contentsOf: url),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { continue }
            for (key, value) in plist {
                if let entry = value as? [String: Any] { merged[key.uppercased()] = entry }
            }
        }
        return merged
    }()

    static func entry(productID: UInt16, colorID: UInt8?) -> Entry? {
        var key = String(format: "0X%04X", productID)
        // Algunos modelos dicen que son iguales a otro («Clone»).
        for _ in 0..<4 {
            guard let raw = assetPaths[key] else { return nil }
            if let clone = raw["Clone"] as? String {
                key = clone.uppercased()
                continue
            }
            let name = raw["DisplayName"] as? String ?? raw["Name"] as? String ?? "Headphones"
            let colors = (raw["Color"] ?? raw["Colors"]) as? [String: String]
            let colored = colorID.flatMap { id in
                colors?.first(where: { UInt8($0.key.dropFirst(2), radix: 16) == id })?.value
            }
            guard let imageName = colored ?? raw["ImageName"] as? String else { return nil }
            return Entry(name: name, imageName: imageName, bundle: raw["Bundle"] as? String)
        }
        return nil
    }

    // MARK: - Las imágenes

    /// La de 64 px de CoreBluetoothUI (siempre está).
    private static func smallImage(for entry: Entry) -> Artwork? {
        let folder = entry.bundle.map { "\($0)/Contents/Resources" } ?? bluetoothUI
        return NSImage(contentsOfFile: "\(folder)/\(entry.imageName)").flatMap(trimmed)
    }

    /// La grande de HeadphoneAssets, si este modelo la tiene: `B788.icns` → `B788_Translate.ca`;
    /// los AirPods Max van por color (`B515c-20-Blue.icns` → `B515d-Translate-CL20.ca`).
    private static func largeImage(for entry: Entry) -> Artwork? {
        let base = (entry.imageName as NSString).deletingPathExtension
        let parts = base.split(separator: "-")
        guard let code = parts.first.map(String.init) else { return nil }
        var folders = ["\(code)_Translate.ca"]
        if code.hasPrefix("B515"), parts.count > 1, let color = Int(parts[1]) {
            folders = ["B515d-Translate-CL\(color).ca"]
        }
        for folder in folders {
            let assets = "\(headphoneAssets)/\(folder)/assets"
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: assets) else { continue }
            // La foto del producto; lo demás es el degradado y la máscara de la animación.
            if let photo = files.first(where: { $0.hasSuffix(".png") && !$0.hasPrefix("Gradient") }),
               let image = NSImage(contentsOfFile: "\(assets)/\(photo)") {
                return trimmed(image)
            }
        }
        return nil
    }

    /// Sin el margen transparente: así todas las fotos se pueden poner del mismo tamaño.
    private static func trimmed(_ image: NSImage) -> Artwork? {
        // El tamaño más grande que trae (un .icns tiene varios).
        let best = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide })
        var rect = CGRect(x: 0, y: 0, width: best?.pixelsWide ?? 0, height: best?.pixelsHigh ?? 0)
        let cgImage = rect.width > 0 ? image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            : image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard let cg = cgImage else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        var light = 0.0, opaque = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                guard pixels[i + 3] > 10 else { continue }
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                // Premultiplicado: se divide por el alfa para tener el color de verdad.
                let alpha = Double(pixels[i + 3])
                light += (0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])) / alpha
                opaque += 1
            }
        }
        guard maxX >= minX, maxY >= minY,
              let cropped = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        let isDark = opaque > 0 && light / opaque < 0.35
        return Artwork(image: NSImage(cgImage: cropped, size: CGSize(width: cropped.width, height: cropped.height)),
                       isDark: isDark)
    }
}
