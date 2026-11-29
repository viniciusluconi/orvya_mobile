# App iOS do Orvya — convenções de implementação

Fonte de verdade do comportamento: o código atual do backend (`backend/app/Modules`) e do web (`frontend/apps/web/src/modules`). Os inventários em `docs/ios/inventario/` resumem telas, ações e contratos; confira no código quando houver dúvida.

## Camadas

| Camada | Onde | Regras |
| --- | --- | --- |
| Dados (`OrvyaKit`) | `ios/OrvyaKit/Sources/OrvyaKit/Models/<Módulo>.swift` e `Services/<Módulo>Service.swift` | Sem UIKit/SwiftUI. Compila e testa no Linux. `struct XService: Sendable { let client: APIClient }` com um método `async throws` por endpoint. |
| Interface | `ios/Orvya/Features/<Grupo>/` | SwiftUI, iOS 18, Swift 6 com concorrência estrita. Uma pasta por grupo. |
| Testes de integração | `ios/OrvyaKit/Tests/OrvyaIntegrationTests/<Módulo>IntegrationTests.swift` | Contra o backend real do CI (seed sintético). Criam e apagam os próprios dados. |
| Testes de interface | `ios/OrvyaUITests/` | XCUITest. Os fluxos contra o backend usam `ORVYA_BASE_URL` e as contas do seed. |

## OrvyaKit

- `APIClient.send(_:as:)` decodifica; `execute(_:)` ignora a resposta; `download(_:)` devolve `DownloadedFile` (nome pelo `Content-Disposition`).
- `Endpoint.get/post/put/patch/delete`, `Endpoint(.post, path, body: .multipart(form), headers: [...])`. `Query` monta a query string (ignora vazios, repete listas).
- Cabeçalhos: `Idempotency-Key` onde o backend aceita (criação de contato, monitor, conclusão de atividade…): use a chave do `ActionRunner` (`runner.run { key in ... }`). `If-Match: <version>` nas edições com versão (processos, atividades); trate `409 VERSION_CONFLICT` relendo o registro.
- Modelos: `Decodable, Sendable, Identifiable, Hashable` quando fizer sentido. Campos que podem faltar ou vir nulos são opcionais. Enums de status como `String` (ou enum com `unknown`), para não quebrar com valores novos do servidor.
- Dinheiro: sempre `String` decimal da API (`"1234.5"`); exibir com `BR.money(_:)`, enviar com `BR.parseMoney(_:)`. Nunca `Double` para valores monetários.
- Datas: instantes como `Date` (ISO com milissegundos). Datas civis (vencimento, prazo, nascimento) como `LocalDate`, que aceita `YYYY-MM-DD` e `YYYY-MM-DDT00:00:00.000Z` sem recuar um dia. Exibir com `BR.date/BR.dateTime/BR.time` no fuso `session.me?.timeZone` (padrão America/Sao_Paulo). Data-hora enviada leva o fuso (`OrvyaJSON.formatInstant`).
- Paginação: `Page<T>` (cursor), `NumberedPage<T>` (página). Outros formatos: modele o que o backend devolve.
- Partes sem esquema fixo: `JSONValue`.
- Consultas de apoio já prontas: `LookupService` (`/suggest`, `/lookups/members`, `/lookups/teams`).

## Interface

- Ambiente: `@Environment(SessionStore.self) var session` (`session.client`, `session.me`, `session.member`), `@Environment(ToastCenter.self) var toasts`, `@Environment(AppRouter.self) var router`.
- Estados: `Loader` (valor único), `PagedLoader` + `PagedList` (listas por cursor, puxar para atualizar, rolagem infinita), `ActionRunner` (ações com indicador, erro e chave de idempotência; `runner.message(for: "campo")` para erros de campo). Componentes: `LoadingStateView`, `ErrorStateView` (sem conexão, acesso negado, não encontrado, plano), `EmptyStateView`, `BannerView`, `StatusBadge`, `AvatarView`, `InfoRow`, `FieldErrorText`, `.confirmDelete`.
- Seletores: `EntityPicker` (busca em `/suggest`), `MemberPicker`. Arquivos: `AttachmentPicker` + `PickedFilesList` (Arquivos, Fotos, digitalização pela câmera), `FilePreviewer` + `.filePreview(...)` (Quick Look com compartilhar/salvar), `MultipartForm.addFiles`.
- Navegação: `NavigationLink(value: AppRoute.matter(id:))` etc. já tem destino registrado em todos os destinos do menu lateral (`RouteDestination`). Telas internas do módulo: `NavigationLink { Tela() } label: {...}` ou `.navigationDestination(for: RotaDoMódulo.self)` declarado na tela raiz do módulo. Formulários de criação/edição em `.sheet` com `NavigationStack`, `Form`, botões "Cancelar" (`.cancellationAction`) e "Salvar" (`.confirmationAction`).
- Retorno visual: `toasts.success("Processo salvo.")` depois de confirmado pelo servidor; nunca antes.
- Permissões: esconda ou desabilite com `session.member?.can(...)`, `canEditActivity`, `canViewMatter`, `session.me?.feature("chave")` e `session.me?.isReadOnly` (escritório somente leitura ou impersonação só leitura). O servidor confere de novo: 403/404 aparecem pelo `ErrorStateView` ou pelo toast.
- Textos em português do Brasil com acentuação correta e os mesmos nomes do web. Nada de "em breve", botão sem ação ou dado fictício.
- Acessibilidade: fontes do sistema (Dynamic Type; nada de tamanho fixo em texto), `accessibilityLabel` em botões só de ícone, `accessibilityIdentifier` nos elementos usados pelos testes (`<módulo>.<elemento>`), cores do sistema e do catálogo (modo escuro), áreas de toque de 44 pt.
- iPhone primeiro; o app declara só iPhone (`TARGETED_DEVICE_FAMILY = 1`).
- Compras: o app não vende planos, créditos de IA nem nada digital (App Review 3.1.1). Telas de plano mostram uso e situação, sem preço, botão de contratar ou link de pagamento.

## Layout (desde a 1.0.5, inspirado no app do Claude)

- Navegação pelo **menu lateral** (`Features/Shell`): `SideMenuContainer` empurra a tela atual para a direita, com cantos arredondados e sombra, e revela o menu num fundo opaco (o azul 50 da marca, `Color.orvyaMenu`). Abre pelo botão de dois traços à esquerda da barra das telas raiz (`shell.menu`) ou arrastando da borda esquerda, só na raiz da pilha (para não disputar com o gesto de voltar); fecha ao tocar na tela, ao arrastar para a esquerda ou ao escolher um destino.
- `AppRouter`: um destino por vez (`AppDestination`, os módulos do menu da web) com a própria pilha (`path`). `select(_:)` abre o destino na raiz; `push(_:on:)` empilha no destino atual ou no informado; `navigate(to:)` abre links, notificações e Recentes no destino de origem da rota. Não há mais barra de abas: `hidesTabBar` ficou sem efeito.
- Menu do escritório (`OfficeMenuView`): logo, pesquisa (folha, como a do Claude) e notificações no topo; Início, Processos, Agenda e Publicações; as seções recolhíveis Escritório, Financeiro, Ferramentas e Administração (com as mesmas regras de plano e perfil do web); os **Recentes** (`RecentsStore`, só no aparelho, por pessoa e escritório, apagados ao sair; registre com `.recordsRecent(_:id:title:)` no detalhe); no rodapé, o avatar (abre a Conta em folha) e o botão "Nova atividade". Identificadores de teste: `more.<módulo>`, `more.profile`, `menu.search`, `menu.alerts`, `menu.novo`. O Portal do Cliente usa o mesmo menu (`portal.tab.*`).
- Conta (`ProfileView`), no formato das Configurações do Claude: cartão da pessoa com a troca de escritório, Perfil, Notificações, Fuso horário, Segurança, Privacidade, Plano de uso, Configurações do escritório, Ajuda e suporte, Sair e Excluir minha conta.
- Superfícies opacas: toda `List`/`Form` termina em `.orvyaCanvas()` (fundo `Color.orvyaCanvas`, cinza puro quase branco, atrás de cartões brancos); as barras do UIKit são opacas na mesma cor, sem linha (`OrvyaChrome`); painéis flutuantes usam `.orvyaSurface(_:)` no lugar de materiais translúcidos. Cores do design system do web em `Theme.swift` (`orvyaCard`, `orvyaLine`, `orvyaInk`, `orvyaMenuSelection`), com o par do tema escuro.
- Ícones: SF Symbols em traço fino. `OrvyaLabelStyle` (aplicado na raiz) deixa os ícones dos rótulos no peso Light e na escala pequena; menu lateral e linhas de configuração (`SettingsLabel`) usam o peso Light na escala média, na cor do texto. Botões com texto principal e secundário são cápsulas (`.orvyaPrimary`, `.orvyaSecondary`).

## Como verificar

- Camada de dados: `docker run --rm -v /opt/orvya-ios/ios/OrvyaKit:/pkg -w /pkg swift:6.2-noble swift build --build-tests` e `swift test --skip OrvyaIntegrationTests`.
- A interface só compila no macOS (CI). Use apenas APIs públicas do SwiftUI/UIKit do iOS 18 que você tem certeza de que existem, com assinaturas exatas; marque com `@MainActor` delegados e coordenadores de UIKit.
- Fora do macOS, tudo roda no servidor de desenvolvimento (decisão do dono em 28/11/2026): `ios/scripts/local-checks.sh kit|backend|integration`. A pilha de integração é isolada (`ios/scripts/e2e-stack.sh up`: projeto `orvya-ios-e2e`, imagens `ios-e2e`, porta 18088, seed sintético) e não toca na produção.
- O GitHub Actions é só para o macOS: `gh variable set ORVYA_E2E_URL --body "$(ios/scripts/e2e-stack.sh tunnel)"` e `git push -f origin HEAD:ci/ios-macos` (a senha das contas de demonstração vai no segredo `ORVYA_E2E_PASSWORD`).

## Matriz de paridade

Cada grupo mantém `docs/ios/paridade/<grupo>.md` com a tabela:

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |

Situação: `implementado` (código pronto, aguardando CI), `verificado` (teste executado no CI, com o link), `adaptado` (com o motivo) ou `fora do iOS` (com o motivo verificável). Nada é omitido.
