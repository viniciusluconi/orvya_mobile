// swift-tools-version: 6.0
// OrvyaKit: camada de dados do app iOS (rede, sessão, modelos e serviços da API /api/v1).
// Sem dependência de UIKit/SwiftUI: compila e testa também no Linux (testes de integração no CI).
import PackageDescription

let package = Package(
    name: "OrvyaKit",
    defaultLocalization: "pt-BR",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "OrvyaKit", targets: ["OrvyaKit"]),
    ],
    targets: [
        .target(name: "OrvyaKit"),
        .testTarget(name: "OrvyaKitTests", dependencies: ["OrvyaKit"]),
        .testTarget(name: "OrvyaIntegrationTests", dependencies: ["OrvyaKit"]),
    ],
    swiftLanguageModes: [.v6]
)
