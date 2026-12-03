# App Android do Orvya — convenções de implementação

O app Android é o porte do app iOS (pasta `ios/` deste repositório, Swift 6 + SwiftUI) para Kotlin + Jetpack Compose, **com o mesmo
layout, as mesmas telas, a mesma ordem de botões e o mesmo jeito de abrir e fechar telas**. Muda só o que é da plataforma
(diálogos do Android, seletor de data/hora do sistema, folha de compartilhar, toque longo no lugar do deslizar).

Fonte de verdade do comportamento: o código Swift do app iOS (telas em `ios/Orvya/Features/<Grupo>`, dados em
`ios/OrvyaKit/Sources/OrvyaKit`), as convenções do iOS (`docs/ios/CONVENCOES.md`, na raiz deste repositório) e, na dúvida sobre um
contrato, o backend (`/opt/orvya/backend/app/Modules`). Textos em português do Brasil, com acentuação, iguais aos do iOS.

## Módulos

| Módulo | Conteúdo |
| --- | --- |
| `:kit` (Kotlin/JVM) | Cliente HTTP (`ApiClient`), `Endpoint`, `Query`, `Page`, `ApiError`, JSON (`OrvyaJson`), datas, `BR` (formatos), `Me`, permissões, `AuthService`, `LookupService`. Porte do núcleo do OrvyaKit. |
| `:core` (Android) | Design system (`theme/`, `ui/`), navegação (`nav/`), carregadores (`state/`), sessão e toasts (`session/`), arquivos (`files/`). |
| `:feature:<grupo>` | Modelos, serviços e telas de um grupo (um por pasta `Features/<Grupo>` do iOS). Dependem só de `:core` (e `:kit`). **Um módulo nunca depende de outro módulo de feature.** |
| `:app` | `MainActivity`, sessão, login, barra de abas, Menu, `RouteDestination` (liga as rotas às telas de cada módulo), push. |

Cada módulo de feature tem um `Entry.kt` com os pontos de entrada públicos usados pelo `:app` (assinaturas fixas; não mude o
nome nem os parâmetros). O resto do módulo pode ser `internal`.

## Dados (porte do OrvyaKit para dentro do módulo)

- Modelos em `net.orvya.feature.<grupo>.data` (`Models*.kt`) e serviços (`*Service.kt`), um método `suspend` por endpoint,
  como no iOS: `class MattersService(private val client: ApiClient) { suspend fun detail(id: String): MatterDetail = client.send(Endpoint.get("/matters/$id")) }`.
- Modelos: `@Serializable data class`, com `@file:UseSerializers(InstantSerializer::class, LocalDateSerializer::class)` no topo
  do arquivo. Campos que podem faltar ou vir nulos: tipo anulável com `= null`; listas com `= emptyList()`; booleanos com
  padrão. **Sempre dê valor padrão a todo campo que não for o `id`** (o JSON do servidor muda e o app não pode quebrar).
- Status e enums do servidor como `String` (ou `enum` com valor padrão) — nunca quebrar com valor novo.
- Dinheiro: sempre `String` decimal da API (`"1234.5"`); use `@Serializable(with = DecimalStringSerializer::class)` quando o
  servidor puder mandar número. Exibir com `BR.money(...)`, enviar com `BR.parseMoney(...)`. Nunca `Double` para dinheiro.
- Datas: instantes como `java.time.Instant`; datas civis (vencimento, prazo, nascimento) como `java.time.LocalDate`
  (`LocalDateSerializer` aceita `YYYY-MM-DD` e `YYYY-MM-DDT00:00:00.000Z`). Exibir com `BR.date/BR.dateTime/BR.time` no fuso
  `session.me?.timeZone` (padrão `SaoPaulo`). Enviar instante com `OrvyaInstant.format(i)`; data civil com `date.iso`.
- `JSONValue` do iOS → `kotlinx.serialization.json.JsonElement` (ajudantes `el["k"]`, `.stringValue`, `.doubleValue`...).
- Corpos: `Endpoint.post(path, body)` com um `@Serializable` ou com `jsonObjectOf("a" to x, "b" to y)` (valores nulos são
  omitidos, como no Swift; para mandar `null` explícito — o `Patch.null` do iOS — passe `JsonNull`).
- Cabeçalhos: `Endpoint(...).withHeaders(mapOf("Idempotency-Key" to key, "If-Match" to "$version"))`.
- `Query`: `Endpoint.get("/x", query { add("q", q); add("status", list) })` (ignora vazios, repete listas).
- Multipart: `MultipartForm().add("campo", valor).addFiles("files", pickedFiles)` + `Endpoint.multipart(HttpMethod.POST, path, form)`.
- Downloads: `client.download(endpoint)` → `DownloadedFile`.
- `client.send<T>(endpoint)` decodifica; `client.execute(endpoint)` ignora a resposta.
- **Smart cast**: propriedade de classe de outro módulo (ex.: `Me`, `SuggestOption`) não faz smart cast; use `?.let { }`.

## Interface: equivalências SwiftUI → Compose (`net.orvya.core`)

| iOS | Android |
| --- | --- |
| `@Environment(SessionStore.self) var session` | `val session = LocalSession.current` (`session.client`, `session.me`, `session.member`) |
| `@Environment(ToastCenter.self) var toasts` | `val toasts = LocalToasts.current` → `toasts.success("Processo salvo.")`, `toasts.error(e)` |
| `@Environment(AppRouter.self) var router` | `val router = LocalRouter.current` (`present(route)`, `push(route)`, `select(tab)`) |
| `@Environment(\.dismiss)` | `val dismiss = rememberDismiss()` (volta na pilha ou fecha a folha) |
| `.task { await x() }` | `LaunchedEffect(Unit) { x() }`; ações em botões: `val scope = rememberCoroutineScope(); scope.launch { ... }` |
| `Loader` | `val loader = rememberLoader(id) { service.detail(id) }` (já carrega) + `LoaderView(loader) { value -> }`; `loader.load()`, `loader.set(v)` |
| `PagedLoader` + `PagedList` | `val loader = rememberPagedLoader(filtro, busca, key = { it.id }) { cursor -> service.list(cursor, ...) }` + `PagedList(loader, key = { it.id }, emptyTitle = ...) { item -> Row }` |
| `ActionRunner` | `val runner = rememberActionRunner()`; `scope.launch { if (runner.run { key -> ... }) { ... } }`; `runner.isRunning`, `runner.message("campo")`, `runner.generalMessage` |
| `NavigationStack` + `.navigationTitle` + `.toolbar` | `OrvyaScreen(title = "...", actions = { TopBarIconButton(...) }, leading = { ... }) { conteúdo }` — título centralizado em negrito, botões azuis |
| `ToolbarItem(.cancellationAction) { SheetCloseButton("Cancelar") }` | automático: na raiz de uma folha `FORM` aparece o X à esquerda; em `ROUTE`, a seta |
| `ToolbarItem` com ícone / texto | `TopBarIconButton(icon = "plus", contentDescription = "Adicionar")`, `TopBarTextButton("Limpar")`, `TopBarMenuButton(icon, desc, items)` |
| `.orvyaBottomAction("Salvar", isLoading:, identifier:)` | `OrvyaScreen(bottomBar = { BottomAction("Salvar", loading = runner.isRunning, testTag = "x.salvar") { ... } })` |
| `.orvyaBottomBar { secundário; principal }` | `bottomBar = { BottomSecondaryAction("Cancelar tarefa") {...}; BottomAction("Concluir") {...} }` |
| `.orvyaSearch(text:prompt:)` | `OrvyaScreen(search = ScreenSearch(text, { text = it }, "Buscar processos"))` (lupa no topo, pesquisa em tela inteira) |
| `NavigationLink { Tela() } label: { }` | `NavLink(destination = { Tela() }) { label }` ou `LocalNavigator.current.push { Tela() }` |
| `RouteLink(.matter(id:)) { }` | `RouteLink(AppRoute.Matter(id)) { label }` (raiz de aba → folha; dentro de folha → empilha). Abrir sem linha: `rememberRouteOpener()(route)` |
| `.sheet(isPresented:) { NavigationStack { Form } }` | `OrvyaSheet(visible = show, onDismiss = { show = false }) { FormularioView(...) }` — a folha já tem a própria pilha; dentro use `OrvyaScreen` |
| `.sheet(item:)` | `OrvyaSheet(item = editing, onDismiss = { editing = null }) { item -> ... }` |
| `.fullScreenCover` | `OrvyaSheet(..., style = SheetStyle.FULL_SCREEN)` |
| `.interactiveDismissDisabled(x)` | `OrvyaSheet(..., dismissEnabled = !x)` |
| `.orvyaActionSheet(isPresented:title:actions:)` | `OrvyaActionSheet(visible, onDismiss, title) { listOf(SheetAction("Editar", OrvyaIcon.edit) { ... }) }` |
| `.confirmationDialog` / `.alert` | `OrvyaDialog(visible, onDismiss, title, message, buttons = listOf(DialogButton("Excluir", DialogRole.DESTRUCTIVE) {...}, DialogButton("Cancelar", DialogRole.CANCEL)))` |
| `.confirmDelete(...)` | `ConfirmDeleteDialog(visible, onDismiss, title, message) { ... }` |
| `.alert` com `TextField` | `PromptDialog(visible, onDismiss, title, message, placeholder) { texto -> }` |
| `Menu { Button(...) } label:` | `MenuButton(items = listOf(MenuItem("Editar", icon = OrvyaIcon.edit) {...})) { open -> ... }`, `MenuIconButton(icon, desc, items)`, `OrvyaDropdown(expanded, onDismiss, items)` |
| `.swipeActions` / `.contextMenu` | `ListRow(onClick = ..., actions = listOf(MenuItem(...)))` — toque longo abre as ações (padrão do Android) |
| `List { Section("T") { ... } }` (listas) | `LazyColumn { sectionHeader("T"); dividedItems(lista, key = { it.id }) { item -> ListRow {...} } }` |
| `Form { Section("T", footer:) { linhas } }` | `OrvyaForm { FormSection("T", footer = "...") { linhas } }` |
| `TextField("Nome", text:)` em Form | `FormTextField("Nome", value, { value = it }, keyboardType = ..., error = runner.message("name"))` |
| `LabeledContent("Valor") { TextField }` | `FormLabeledTextField("Valor", value, onChange, placeholder = "0,00", keyboardType = KeyboardType.Decimal)` |
| `TextField(axis: .vertical)` / `TextEditor` | `FormMultilineField("Descrição", value, onChange)` |
| `SecureField` | `FormTextField(..., secure = true)` |
| `Toggle("x", isOn:)` | `FormToggle("x", checked, { checked = it })` |
| `Picker("Tipo", selection:)` (menu) | `FormPicker("Tipo", options = listOf(ChoiceOption("TASK", "Tarefa")), selection, onSelect)` |
| `Picker(...).pickerStyle(.segmented)` | `SegmentedControl(options, selection, onSelect)` (padrão do sistema) ou `SegmentedChoice` (o do Astrea) |
| `DatePicker(.date)` | `FormDateField("Vencimento", date, { date = it })` (abre o calendário do sistema) |
| `DatePicker(.date, .hourAndMinute)` | `FormDateTimeField("Início", instant, { instant = it }, zone = session.me?.timeZone ?: SaoPaulo)` |
| `Stepper` | `FormStepper("Parcelas", n, { n = it }, 1..120)` |
| `LabeledContent("R", value:)` / `InfoRow` | `LabeledRow("Rótulo", valor)` / `InfoRow("Rótulo", valor)` (some se vazio) |
| `NavigationLink` em Form | `FormNavRow("Título", value = "valor", icon = "...") { navigator.push { Tela() } }` |
| `Button("x")` em Form | `FormButton("x", destructive = false) { ... }` |
| `EntityPicker(title:type:selection:)` | `EntityPicker("Cliente", SuggestType.CLIENT, selection, { selection = it })` |
| `MemberPicker` | `NavLink(destination = { MemberPicker("Responsável", selection, { selection = it }, single = true) }) { ... }` |
| `.refreshable` | `RefreshBox(onRefresh = { loader.load() }) { ... }` (o `LoaderView` e o `PagedList` já têm) |
| `ScrollView { VStack }` | `ScrollPage { ... }` (margem de 16 dp e espaçamento) ou `Column(Modifier.verticalScroll(rememberScrollState()))` |
| `LoadingStateView`, `ErrorStateView`, `EmptyStateView`, `StateMessageView`, `BannerView`, `StatusBadge`, `AvatarView`, `FieldErrorText` | mesmos nomes em `net.orvya.core.ui` |
| `FilterCard`, `FilterCardBar`, `TypeCaption`, `FieldBlock`, `FilledTextField`, `FilledValueLabel`, `TitleField`, `SegmentedChoice`, `FloatingPill`, `MetaRow`, `DateChip`, `OrvyaDivider`, `CountBadge` | mesmos nomes |
| `.buttonStyle(.orvyaPrimary/.orvyaSecondary/.orvyaDanger)` | `PillButton("Texto", kind = PillKind.PRIMARY/SECONDARY/DANGER, loading = ..., enabled = ...)` |
| `Image(systemName:).orvyaActionIcon()` (botão de ícone no conteúdo) | `ActionIconButton("square.and.pencil", "Editar") { }` |
| `.orvyaAddField()` | `AddFieldButton("Adicionar telefone", icon = "plus") { }` |
| `AttachmentPicker` + `PickedFilesList` | mesmos nomes (`net.orvya.core.files`); `MultipartForm.addFiles(name, files)` |
| `FilePreviewer` + `.filePreview` | `val previewer = rememberFilePreviewer()`; `scope.launch { previewer.open { service.download(id) } }`; `FilePreviewOverlay(previewer)` na tela |
| `ShareLink` | `shareText(context, texto)` / `shareFile(...)` |
| `hidesTabBar(x)` | `HideTabBar(x)` |
| `.accessibilityIdentifier("x.y")` | `Modifier.testTag("x.y")` (mesmos identificadores do iOS) |
| `.accessibilityLabel` em botão só de ícone | `contentDescription` (os componentes já pedem) |
| SF Symbol `"square.and.pencil"` | `sfIcon("square.and.pencil")` devolve o equivalente Material; ações: constantes `OrvyaIcon.edit`, `.delete`, `.more`... |
| `SessionBanners()` / logotipo da Agenda | `SessionBanners()`, `BarLogo()` (em `leading` da Agenda) |
| `MenuRow` (Menu/Configurações) | `MenuRow(title, icon) { }` |

Cores e tipografia: `Orvya.colors.ink` (texto), `.graphite` (secundário), `.icon`, `.soft` (cinza névoa), `.canvas`, `.line`,
`.divider`, `.brandPrimary` (azul), `.buttonPrimary`, `.statusSuccess/.statusWarning/.statusDanger`, `.aiViolet`, `.gold`,
`.blue100`; `StatusTone.SUCCESS.color()`. Texto: `Orvya.type.body`, `.headline`, `.subheadline`, `.footnote`, `.caption`,
`.caption2`, `.title`, `.title2`, `.title3`, `.largeTitle`; peso com `.w(FontWeight.SemiBold)`. Nunca use preto puro nem
`MaterialTheme` direto nas telas. Margem lateral única: `OrvyaLayout.margin` (16 dp). Raios: `OrvyaRadius.control/card/sheet`.
Divisória única de 3 dp (`OrvyaDivider`, `RowDivider` entre as margens) — as linhas de formulário (`FormRow` e afins) já
desenham a divisória embaixo; `dividedItems`/`PagedList` também.

## Regras de layout (iguais ao iOS)

- Formulários de criação/edição abrem em `OrvyaSheet` (estilo `FORM`): X para fechar no topo à esquerda (automático), título
  centralizado, **ação principal fixa embaixo** (`bottomBar = { BottomAction(...) }`), nunca no canto direito do topo. Texto:
  verbo + objeto na criação ("Adicionar contato"), "Salvar" na edição. Destrutivo em vermelho (`destructive = true`).
- Registros (processo, atividade, contato...) abrem pela rota (`RouteLink`): nas raízes das abas sobem em folha sobre as
  abas; dentro de uma folha, empilham.
- Pesquisa em listas: lupa no topo e pesquisa em tela inteira (`search = ScreenSearch(...)`), nada de barra fixa.
- Toast só depois de confirmado pelo servidor.
- Permissões: esconda/desabilite com `session.member?.can(OfficeAction.X)`, `canEditActivity(...)`, `session.me?.feature("chave")`,
  `session.me?.isReadOnly`. O servidor confere de novo.
- Nada de "em breve", botão sem ação ou dado fictício. O app não vende nada (planos sem preço/compra).
- Acessibilidade: `contentDescription` em botões só de ícone, áreas de toque de 44 dp (os componentes já garantem).

## Verificação

- Compile só o seu módulo: `scripts/check.sh <grupo>` (e `scripts/check.sh <grupo> test` para os testes de unidade). O script
  serializa as compilações da máquina (lock); a máquina é compartilhada com a produção, então **nunca rode builds em
  paralelo nem `./gradlew` direto sem o lock**, e não rode `clean`.
- Testes de unidade (JVM) em `feature/<grupo>/src/test/kotlin/...`: decodificação dos modelos com o JSON real dos testes
  do iOS (`ios/OrvyaKit/Tests/OrvyaKitTests/*DecodingTests.swift`), e regras puras (formatos, permissões, cálculos locais).
- O CI (GitHub Actions) compila tudo, roda os testes de unidade, o lint, o Release (R8) e os testes de interface no emulador.
