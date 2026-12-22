// swift-tools-version: 6.2
import PackageDescription

// El modelo de voz del dictado (Parakeet Ultra), detrás de una API chica. Es un paquete aparte por los
// `traits`: así FluidAudio entra solo con el reconocimiento de voz, sin sus voces ni sus diccionarios.
let package = Package(
    name: "SpeechModel",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SpeechModel", targets: ["SpeechModel"])],
    dependencies: [
        // Submódulo y no una URL: con la URL, Xcode baja todo su historial (más de 300 MB).
        .package(path: "../../Vendor/FluidAudio", traits: [])
    ],
    targets: [
        .target(name: "SpeechModel", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])
    ]
)
