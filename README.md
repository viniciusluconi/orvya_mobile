# Orvya mobile

Apps nativos do Orvya num só repositório, com o mesmo backend (`/api/v1`) e o mesmo layout nas duas plataformas.

| Pasta | Conteúdo |
| --- | --- |
| `ios/` | App iOS (Swift 6 + SwiftUI, projeto `ios/Orvya.xcodeproj`, pacote `ios/OrvyaKit`) |
| `docs/ios/` | Convenções, contratos, inventário, paridade e distribuição do iOS (TestFlight, Xcode Cloud, Codemagic) |
| `android/` | App Android (Kotlin + Jetpack Compose, Gradle); veja `android/README.md` |
| `android/docs/` | Convenções e paridade do Android com o iOS |
| `.github/workflows/` | `ios.yml` e `ios-release.yml` (macOS) e `android.yml` (só roda quando muda `android/`) |
| `codemagic.yaml` | Builds do iOS no Codemagic (tags `ios-v*` e `ios-store-v*`) |

O histórico dos dois repositórios anteriores (`orvya_ios` e `orvya_android`) foi preservado: o do iOS na raiz e o do
Android reescrito para dentro de `android/`. As tags de TestFlight e App Store vieram junto.
