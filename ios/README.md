# Orvya para iPhone

App nativo em Swift 6 e SwiftUI que usa o mesmo backend do Orvya (`/api/v1`), com os mesmos usuários, escritórios, permissões, planos e dados do app web.

| Item | Valor |
| --- | --- |
| Bundle ID | `net.orvya.ios` (o `net.orvya.app` ficou com um registro removido do App Store Connect) |
| iOS mínimo | 17.0 (iPhone XS/XR em diante; no iPad, inclui os que pararam no iPadOS 17: iPad 6ª geração, iPad Pro 10,5" e 12,9" 2ª geração). APIs do iOS 18 só com `if #available` |
| Dispositivos | iPhone e iPad (`TARGETED_DEVICE_FAMILY = 1,2`). No iPad, as quatro orientações e o menu lateral fixo; em tela larga, formulários e detalhes numa coluna central (`oReadableWidth`). Publicado com iPad, a App Store não aceita tirar o iPad depois |
| Xcode / SDK | Xcode 26.6, SDK iOS 26.5 (exigência da App Store desde 28/04/2026: Xcode 26 e SDK 26) |
| Projeto | gerado pelo XcodeGen 2.49.0 a partir de `project.yml` |
| Dependências externas | nenhuma (só frameworks da Apple) |

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `OrvyaKit/` | Pacote Swift com a camada de dados: cliente HTTP (`APIClient`), sessão no Keychain, modelos e um serviço por módulo. Sem UIKit/SwiftUI: compila e testa também no Linux. |
| `OrvyaKit/Tests/OrvyaKitTests` | Testes de unidade (decodificação com JSON real do backend, cookies, CSRF, permissões, formatos) |
| `OrvyaKit/Tests/OrvyaIntegrationTests` | Testes de integração contra um backend real (pulam sem `ORVYA_IT_BASE_URL`) |
| `Orvya/App` | Entrada do app, sessão (`SessionStore`), navegação (`AppRouter`: seção do menu, pilha e folhas), contadores (`Badges`), push |
| `Orvya/Core` | Carregadores (`Loader`, `PagedLoader`, `ActionRunner`), arquivos (Quick Look, anexos, digitalização), bloqueio por Face ID |
| `Orvya/DesignSystem` | Design system do web: tokens (primária #006ED5, neutros, status), fonte Inter (Resources/Fonts), ícones Lucide do web (Assets.xcassets/Icons, `OIcon`), botões em pílula, campos, selos, abas, cartões, listas, folhas de formulário e toasts, modo claro e escuro |
| `Orvya/Shell` | Casca do escritório: menu lateral que desliza da esquerda (fixo no iPad), barra do topo (menu, sino e Adicionar), rotas e folhas globais |
| `Orvya/Features/<Grupo>` | Telas por grupo de módulos: Auth, Workspace (Início, Notificações, Pesquisa), Activities (Agenda e Atividades), Matters, Contacts (e Atendimentos), Documents, Signatures (ODSign), Publications (e Monitor de buscas), Financial (e Cobranças), Calculations, Reports, Assistant, Account, Settings, Portal |
| `OrvyaUITests` | XCUITest: sem servidor (`LaunchTests`, `LayoutPreviewTests`), ponta a ponta contra o backend (`NavigationFlowTests`) e capturas da App Store |
| `Config` | `Base/Debug/Release.xcconfig` (versão, bundle, equipe, URL do servidor, ambiente do APNs) |
| `scripts` | `local-checks.sh` e `e2e-stack.sh` |

## Interface (redesenho 1.1, dezembro de 2026)

A interface foi refeita do zero com as cores, os ícones e os tamanhos do app web (`frontend/apps/web` e
`frontend/packages/tokens/tokens.json` do repositório `orvya`: primária #2781F6, texto #333333, grafite #666666, linhas
#CCCCCC, fonte Inter, ícones Lucide com traço 1,6 na escala 12/16/20, gerados de `frontend/packages/ui/src/icon-paths.ts`
por `ios/scripts/icons.py`) e a forma de app nativo: fundo cinza com o conteúdo em cartões brancos arredondados, botões
redondos no topo, "<" para voltar e "x" para fechar (sem botões "Fechar"). A navegação é por menu lateral que desliza da
esquerda, como no app do Claude, sem barra de abas: a conta e o escritório no topo e os itens do web (Início, Assinatura
digital, Agenda, Atividades, Contatos, Atendimentos, Processos, Financeiro, Cobranças, Cálculos, Documentos,
Publicações, Monitor de buscas, Relatórios e Configurações), conforme o plano e as permissões. No topo das seções:
pesquisa, sino e "Adicionar". O Assistente fica numa cápsula no rodapé das telas e abre em tela cheia. O Início mostra
os três cards do web: Compromissos, Processos e Assinatura digital. Seguem valendo: nada é vendido no app (sem plano nem
créditos), exclusão de conta em Meu perfil, sem cadastro de escritório e entrada com e-mail, Google e Apple. O Super
Admin não faz parte do app.

## Sessão e segurança

- O backend usa sessão por cookie. O app guarda `orvya_sid` e `orvya_csrf` no Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), envia-os no cabeçalho `Cookie`, repete o CSRF em `X-CSRF-Token` nas mutações e manda `X-Orvya-Context` com a identidade do `/auth/me`. A URLSession é efêmera, sem cache nem cookies próprios.
- Expiração, revogação em outro aparelho e troca de escritório: o servidor responde 401/409, o app volta ao login ou relê a sessão e descarta respostas do contexto anterior. Ao sair ou trocar de escritório, apaga o Keychain e os arquivos baixados.
- Nenhum segredo de serviço no app. A URL do servidor vem do `Info.plist` (`OrvyaBaseURL`).

## Gerar e abrir o projeto (macOS)

```bash
brew install xcodegen   # ou o binário 2.49.0 dos releases do XcodeGen
cd ios && xcodegen generate && open Orvya.xcodeproj
```

Esquema `Orvya`: Debug (servidor `https://app.orvya.net`, APNs sandbox) e Release (APNs produção). Para apontar para outro servidor nos testes de interface, use a variável `ORVYA_BASE_URL` com o argumento `-ui-testing`.

## Testes

| O quê | Onde | Comando |
| --- | --- | --- |
| Unidade do OrvyaKit | servidor de desenvolvimento (Linux) | `ios/scripts/local-checks.sh kit` |
| Backend (Pint, PHPStan, PHPUnit filtrado) | executor isolado `review-checks` | `ios/scripts/local-checks.sh backend "AccountDeletionTest\|WorkflowsTest"` |
| Integração contra o backend real | pilha isolada local | `ios/scripts/e2e-stack.sh up` e `ios/scripts/local-checks.sh integration` |
| Compilação, testes no simulador, ponta a ponta, capturas e Release | GitHub Actions (macOS) | `gh variable set ORVYA_E2E_URL --body "$(ios/scripts/e2e-stack.sh tunnel)"` e `git push -f origin HEAD:ci/ios-macos` |

A pilha local (`e2e-stack.sh`) usa o projeto compose `orvya-ios-e2e`, imagens com a versão `ios-e2e`, a porta 18088 e o seed sintético de demonstração: não toca na produção. O túnel (cloudflared, sem conta) só fica aberto durante a execução no macOS; feche com `ios/scripts/e2e-stack.sh untunnel`. A senha das contas de demonstração vai no segredo `ORVYA_E2E_PASSWORD` do repositório.

Os artefatos do workflow trazem os `.xcresult` (testes e capturas), `build.log` e `release.log`. Os testes de ponta a ponta digitam a senha das contas de demonstração da pilha descartável; nenhuma credencial real é usada.

## O que só um aparelho físico valida

Câmera (digitalização de documentos), Face ID, recebimento real de push pelo APNs (precisa da chave `.p8` no servidor e do app assinado) e desempenho em aparelho. O simulador cobre a interface, a navegação, a acessibilidade e a integração com a API.

## Documentação

- Convenções: `docs/ios/CONVENCOES.md`
- Inventário do web: `docs/ios/inventario/`
- Matriz de paridade: `docs/ios/paridade/` (índice em `docs/ios/MATRIZ-PARIDADE.md`)
- Contratos novos do backend: `docs/ios/CONTRATOS-BACKEND.md`
- Distribuição: `docs/ios/distribuicao/`

## Envio ao TestFlight

Pelo Codemagic, sem Mac: veja `docs/ios/distribuicao/CODEMAGIC.md` (alternativa com um Mac: `XCODE-CLOUD.md`). Depois de criar ou mover arquivos do app, regenere o projeto com `ios/scripts/xcodeproj.sh` e versione `ios/Orvya.xcodeproj`.
