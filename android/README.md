# Orvya para Android

App nativo em Kotlin e Jetpack Compose que usa o mesmo backend do Orvya (`/api/v1`), com os mesmos usuários, escritórios,
permissões, planos e dados do app web — porte do app iOS (`viniciusluconi/orvya_ios`), com o mesmo layout e o mesmo padrão
de navegação.

| Item | Valor |
| --- | --- |
| Application ID | `net.orvya.android` (`net.orvya.android.debug` no Debug) |
| Android mínimo | 8.0 (API 26); alvo API 36 |
| Linguagem | Kotlin 2.2, Jetpack Compose (BOM 2025.10), Material 3 com o design system do Orvya |
| Rede | OkHttp + kotlinx.serialization |
| Servidor | `https://app.orvya.net` (outro com `-Porvya.baseUrl=...`) |

## Estrutura

| Módulo | Conteúdo |
| --- | --- |
| `kit/` | Camada de dados (Kotlin/JVM): cliente HTTP, sessão por cookie, CSRF, `X-Orvya-Context`, erros, formatos BR, permissões |
| `core/` | Design system (cores, tipografia, componentes), navegação (abas, pilhas, folhas, pesquisa), carregadores, arquivos |
| `feature/<grupo>/` | Modelos, serviços e telas de cada grupo (Agenda e Notificações, Processos, Contatos/Documentos/Atendimentos, Publicações, Financeiro, Cálculos/IA/Relatórios, Conta/Configurações, Portal/Assinaturas) |
| `app/` | Activity, login (e-mail e senha, Google por Custom Tab + PKCE), barra de abas, Menu, rotas, push (FCM) |

Convenções e equivalências com o iOS: `docs/CONVENCOES.md`.

## Sessão e segurança

- O backend usa sessão por cookie. O app guarda `orvya_sid` e `orvya_csrf` num arquivo cifrado com AES-GCM pela chave do
  Android Keystore (fora do backup), envia-os no cabeçalho `Cookie`, repete o CSRF em `X-CSRF-Token` nas mutações e manda
  `X-Orvya-Context` com a identidade do `/auth/me`.
- Expiração, revogação e troca de escritório: o servidor responde 401/409 e o app volta ao login ou relê a sessão. Ao sair
  ou trocar de escritório, apaga a sessão e os arquivos baixados.
- Login com o Google: Custom Tab em `/auth/google/start?app=android` com PKCE do aparelho; retorno em
  `orvya://auth/google` e troca em `POST /auth/google/app/exchange`.
- Bloqueio do app pela biometria ou pelo bloqueio de tela (Conta › Segurança).

## Compilar e testar

```bash
./gradlew :kit:test testDebugUnitTest      # testes de unidade
./gradlew assembleDebug                    # APK de depuração
./gradlew lintRelease assembleRelease      # Release (R8)
./gradlew connectedDebugAndroidTest        # testes de interface (emulador)
```

O GitHub Actions (`.github/workflows/android.yml`) roda tudo isso a cada push, inclusive os testes de interface num
emulador, e publica os APKs e as capturas de tela como artefatos.
