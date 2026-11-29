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
- Navegação: `RouteLink(.matter(id:)) { ... }` nas linhas que abrem um registro (nas raízes das abas abre em folha; dentro de uma folha, empilha) e `NavigationLink(value: AppRoute...)` dentro das folhas; as pilhas das abas e das folhas registram `RouteDestination`. Telas internas do módulo: `NavigationLink { Tela() } label: {...}` ou `.navigationDestination(for: RotaDoMódulo.self)` declarado na tela raiz do módulo. Formulários de criação/edição em `.sheet` com `NavigationStack`; nos redesenhados no padrão do Astrea (atividade, contato), título em `TitleField`, campos em `FieldBlock` preenchidos, fechar só com ícone à esquerda e "Salvar" azul em largura total embaixo; nos demais, `Form` com "Cancelar" (`.cancellationAction`) e "Salvar" (`.confirmationAction`).
- Retorno visual: `toasts.success("Processo salvo.")` depois de confirmado pelo servidor; nunca antes.
- Permissões: esconda ou desabilite com `session.member?.can(...)`, `canEditActivity`, `canViewMatter`, `session.me?.feature("chave")` e `session.me?.isReadOnly` (escritório somente leitura ou impersonação só leitura). O servidor confere de novo: 403/404 aparecem pelo `ErrorStateView` ou pelo toast.
- Textos em português do Brasil com acentuação correta e os mesmos nomes do web. Nada de "em breve", botão sem ação ou dado fictício.
- Acessibilidade: a SF Pro pelos estilos de texto do sistema (`.font(.orvya(.body))`, que acompanham o Dynamic Type; nada de tamanho fixo em texto), `accessibilityLabel` em botões só de ícone, `accessibilityIdentifier` nos elementos usados pelos testes (`<módulo>.<elemento>`), cores do sistema e do catálogo (modo escuro), áreas de toque de 44 pt.
- iPhone primeiro; o app declara só iPhone (`TARGETED_DEVICE_FAMILY = 1`).
- Compras: o app não vende planos, créditos de IA nem nada digital (App Review 3.1.1). Telas de plano mostram uso e situação, sem preço, botão de contratar ou link de pagamento.

## Layout (padrão do Astrea, com o design system do Orvya)

- **Barra de abas** embaixo (`Features/Shell/MainShellView.swift`): Início, Agenda, Processos, Notificações (com o contador de não lidas) e Menu; no iOS 26, a cápsula de vidro flutuante do sistema, e antes dele a barra opaca branca com a linha fina do web. Cada aba tem a própria pilha. O Portal do Cliente usa o mesmo formato (Meus processos, Pagamentos, Novidades e Meu perfil).
- **Folhas**: os módulos do Menu e os registros abertos das abas (processo, atividade, contato...) sobem em folha sobre as abas (`RouteSheetView`), com a própria pilha e o botão voltar em círculo à esquerda (`sheet.close`); fecham por ele ou arrastando para baixo. `AppRouter`: `select(_:)` (aba; tocar na aba atual volta à raiz), `present(_:)` (rota em folha ou a aba do módulo), `push(_:)` (empilha na folha aberta ou abre em folha) e `navigate(to:)` (links e notificações). `RouteLink` decide entre folha e pilha pelo ambiente (`routePresentation`).
- **Aba Menu** (`OfficeMenuView`): a pessoa no topo (abre a Conta), os módulos do escritório com as mesmas regras de plano e perfil do web (Escritório: Publicações, Contatos, Documentos, Monitor de buscas e Assinaturas eletrônicas; Financeiro; Ferramentas: Análise com IA; Administração: Configurações) e sair (com confirmação), em linhas com ícone cinza e divisórias grossas; a pesquisa global fica na barra (`menu.search`). Atendimentos, Cálculos, Relatórios, Painéis, Plano de uso, Ajuda e suporte e os Recentes saíram do app em 29/11/2026 (decisão do dono do produto): as telas continuam e abrem só por link e notificação. Identificadores: `more.<módulo>`, `more.profile`, `menu.logout`, `menu.logout.confirmar`.
- **Ícones das ações** (`DesignSystem/Icons.swift`, `OrvyaIcon`): um SF Symbol por ação em todas as telas (listas, menus, folhas de ações, deslizar e barras): editar `square.and.pencil`, concluir `checkmark.circle`, reabrir `arrow.uturn.backward.circle`, selecionar `checkmark.circle`, marcar como lida `envelope.open` (não lida `envelope.badge`), importante `star` (tirar `star.slash`), prioridade `flag`, reagendar `calendar.badge.clock`, responsável `person.crop.circle.badge.checkmark`, anotação `note.text.badge.plus`, duplicar `plus.square.on.square`, copiar `doc.on.doc`, excluir `trash`, mais opções `ellipsis.circle` (na barra do topo, o `ellipsis` do sistema), filtros `line.3.horizontal.decrease`. Use a constante, não o nome solto.
- **Pesquisa das listas**: nada de barra fixa; a lupa fica no cabeçalho e o campo aparece embaixo da barra depois do toque (`.orvyaSearch(text:prompt:onSubmit:)`, identificadores `search.open`, `search.field`, `search.cancel`). Seletores (processo, pessoa, título) e a Pesquisa global mantêm o campo do sistema (`.searchable`).
- **Topo das telas**: título compacto, centralizado e em negrito (`OrvyaChrome`, barras opacas brancas sem linha); ações só com ícone em `ToolbarItem`/`ToolbarItemGroup`, que no iOS 26 viram os círculos e a cápsula de vidro do Astrea. Os botões do cabeçalho são azuis: o conteúdo de cada item do topo leva `.orvyaHeaderTint()` (no iOS 26 a barra de vidro desenha os itens em preto e só o tom dentro do item vale) e a barra tem o `tintColor` da marca (o voltar do sistema). A barra de baixo (`.bottomBar`) fica no padrão do iOS.
- **Tipografia**: SF Pro, a fonte padrão do iOS (decisão do dono do produto em 29/11/2026; o web usa a Commissioner), pelos estilos de texto do sistema, com Dynamic Type. `Font.orvya(_:)` e `.orvya(_:weight:)` são o ponto único da tipografia do app (hoje `Font.system`): uma troca de fonte fica só em `Typography.swift`. Cabeçalhos e rodapés das listas ficam no estilo padrão do iOS; na barra, o título é centralizado e em negrito (`OrvyaChrome`, `OrvyaFont.uiFont`).
- **Superfícies e cores** (`Theme.swift`, tokens do web): telas brancas (`orvyaCanvas`, preto no escuro), campos e cartões em cinza névoa (`orvyaSoft`, o `primary-soft` do web), separadores finos (`orvyaLine`) e divisórias grossas (`orvyaDivider`), texto `orvyaInk` (o cinza escuro `ink` do web, #393939, no lugar do preto do sistema; use `Color.orvyaInk` em vez de `.primary`), secundário `graphite`, ícones `orvyaIcon`, Azul Profundo nos botões e no escolhido, `orvyaBlue100` no dia escolhido, `orvyaGold` na estrela de importante. Raios `OrvyaRadius`: 10 nos campos e botões, 16 nos cartões, 28 nas folhas de ações.
- **Componentes** (`Controls.swift`, `ActionSheet.swift`): cartões de filtro (`FilterCard`/`FilterCardBar`, o escolhido em azul, contador vermelho), legenda do tipo (`TypeCaption`), campos com rótulo em cima (`FieldBlock`, `FilledTextField`, `FilledValueLabel`, `TitleField`), escolha segmentada (`SegmentedChoice`), botão flutuante (`FloatingPill`, o "Hoje"), linhas de detalhe (`MetaRow`, `DateChip`), divisórias (`OrvyaDivider`) e a folha de ações do "⋮" (`.orvyaActionSheet`, com o X à esquerda, que roda a ação depois de fechar). Botões com texto principal e secundário: retângulos de cantos suaves em largura total (`.orvyaPrimary`, `.orvyaSecondary`). Estados vazio e de erro: ícone em círculo cinza névoa, título e texto centralizados.

## Como verificar

- Camada de dados: `docker run --rm -v /opt/orvya-ios/ios/OrvyaKit:/pkg -w /pkg swift:6.2-noble swift build --build-tests` e `swift test --skip OrvyaIntegrationTests`.
- A interface só compila no macOS (CI). Use apenas APIs públicas do SwiftUI/UIKit do iOS 18 que você tem certeza de que existem, com assinaturas exatas; marque com `@MainActor` delegados e coordenadores de UIKit.
- Fora do macOS, tudo roda no servidor de desenvolvimento (decisão do dono em 28/11/2026): `ios/scripts/local-checks.sh kit|backend|integration`. A pilha de integração é isolada (`ios/scripts/e2e-stack.sh up`: projeto `orvya-ios-e2e`, imagens `ios-e2e`, porta 18088, seed sintético) e não toca na produção.
- O GitHub Actions é só para o macOS: `gh variable set ORVYA_E2E_URL --body "$(ios/scripts/e2e-stack.sh tunnel)"` e `git push -f origin HEAD:ci/ios-macos` (a senha das contas de demonstração vai no segredo `ORVYA_E2E_PASSWORD`).

## Matriz de paridade

Cada grupo mantém `docs/ios/paridade/<grupo>.md` com a tabela:

| Funcionalidade web | Perfil/plano | Fluxo iOS | Contrato | Implementação | Teste | Evidência | Situação |

Situação: `implementado` (código pronto, aguardando CI), `verificado` (teste executado no CI, com o link), `adaptado` (com o motivo) ou `fora do iOS` (com o motivo verificável). Nada é omitido.
