package net.orvya.feature.matters

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalStackDepth
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSearchBar
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.SheetStyle
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.ActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormDateField
import net.orvya.core.ui.FormLabeledTextField
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.MemberPicker
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.rowPress
import net.orvya.core.ui.sfIcon
import net.orvya.core.theme.StatusTone
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.todayIn

// Componentes e utilidades do módulo de Processos (prefixo `Matter` para não colidir com os outros grupos).

/** Fuso das datas exibidas (preferência da pessoa; padrão America/Sao_Paulo). */
internal val SessionStore.matterZone: ZoneId get() = me?.timeZone ?: SaoPaulo

internal val SessionStore.matterReadOnly: Boolean get() = me?.isReadOnly ?: true

/** Hoje no fuso da pessoa. */
internal fun SessionStore.matterToday(): LocalDate = todayIn(matterZone)

/** "HH:MM". */
internal fun matterTimeString(hour: Int, minute: Int): String = "%02d:%02d".format(hour, minute)

/** Executa uma ação rápida com retorno visual: sucesso só depois da confirmação do servidor. */
internal suspend fun matterPerform(toasts: ToastCenter, success: String? = null, work: suspend () -> Unit): Boolean {
    return try {
        work()
        if (success != null) toasts.success(success)
        true
    } catch (e: ApiError.Cancelled) {
        false
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        toasts.error(e)
        false
    }
}

/**
 * Avisa a lista de processos que um processo mudou no detalhe (edição, importante, encerramento, vínculo com o tribunal,
 * apensos, andamentos, exclusão): a lista aberta por baixo da folha se atualiza, como a invalidação do web. As atividades
 * criadas pelo processo também avisam, para os contadores do detalhe.
 */
internal object MatterEvents {
    var revision by mutableIntStateOf(0)
        private set
    var activityRevision by mutableIntStateOf(0)
        private set

    fun changed() { revision += 1 }
    fun activitiesChanged() { activityRevision += 1 }
}

/**
 * Chama `onReturn` quando a tela volta a ficar no topo da pilha (de volta de uma tela empilhada: atividade, contato,
 * documento), como o `onAppear` repetido do iOS.
 */
@Composable
internal fun OnReturnToScreen(onReturn: () -> Unit) {
    val stack = LocalNavigator.current
    val depth = LocalStackDepth.current
    val current by rememberUpdatedState(onReturn)
    var wasCovered by remember { mutableStateOf(false) }
    val covered = stack.depth > depth
    LaunchedEffect(covered) {
        if (covered) {
            wasCovered = true
        } else if (wasCovered) {
            wasCovered = false
            current()
        }
    }
}

/** Ícone do vínculo com o tribunal: ativo (verde), com problema (âmbar) ou desligado. */
@Composable
internal fun MatterMonitorIcon(monitored: Boolean, status: String?) {
    val state = MatterLabels.monitorState(monitored, status)
    val c = Orvya.colors
    Icon(
        sfIcon(
            when (state) {
                MatterLabels.MonitorState.ACTIVE -> "wifi"
                MatterLabels.MonitorState.PROBLEM -> "wifi.exclamationmark"
                MatterLabels.MonitorState.OFF -> "wifi.slash"
            },
        ),
        contentDescription = MatterLabels.monitorDescription(monitored, status),
        tint = when (state) {
            MatterLabels.MonitorState.ACTIVE -> c.statusSuccess
            MatterLabels.MonitorState.PROBLEM -> c.statusWarning
            MatterLabels.MonitorState.OFF -> c.icon
        },
        modifier = Modifier.size(16.dp),
    )
}

/** "Nenhum selecionado", "1 selecionado", "3 selecionados" (barras de seleção em lote). */
internal fun matterSelectionText(count: Int): String = when (count) {
    0 -> "Nenhum selecionado"
    1 -> "1 selecionado"
    else -> "${BR.integer(count)} selecionados"
}

/** Conflito de versão (409): mensagem padrão do processo. */
internal const val MATTER_VERSION_CONFLICT_MESSAGE =
    "O processo foi alterado por outra pessoa. Os dados foram recarregados: revise e salve novamente."

/** "parties[0].contactId" → "parties.0.contactId" (os dois formatos de caminho dos erros de campo). */
internal fun String.dottedPath(): String = replace(Regex("\\[(\\d+)]"), ".$1")

/** Erro de campo do servidor pelos dois formatos de caminho. */
internal fun ActionRunner.fieldMessage(path: String): String? = message(path) ?: message(path.dottedPath())

/** Mensagem de erro de campo dentro de um formulário, na margem. */
@Composable
internal fun MatterFieldError(message: String?) {
    if (message != null) FieldErrorText(message, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
}

/** Faixa de erro geral do formulário (erro sem campos do servidor). */
@Composable
internal fun MatterFormError(runner: ActionRunner) {
    val message = runner.generalMessage ?: return
    Column(Modifier.fillMaxWidth().padding(top = 16.dp)) {
        FieldErrorText(message, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
        RowDivider()
    }
}

/** Texto em grafite numa linha de formulário (rodapés e avisos dentro da seção). */
@Composable
internal fun MatterNote(text: String, color: Color = Orvya.colors.graphite) {
    Text(text, style = Orvya.type.footnote, color = color, modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
}

/** Linha "rótulo — valor" com o valor em tinta (o `LabeledContent("Processo", value:)` dos formulários). */
@Composable
internal fun MatterValueRow(label: String, value: String) {
    FormRow {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink)
        Spacer(Modifier.width(12.dp))
        Text(value, style = Orvya.type.body, color = Orvya.colors.graphite, textAlign = TextAlign.End, maxLines = 3, modifier = Modifier.weight(1f))
    }
}

/**
 * Linha com ações no toque longo (no iPhone, o menu de contexto e o deslizar). Com `onClick`, a linha também responde ao
 * toque com o fundo cinza.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun MatterLongPressRow(
    actions: List<MenuItem>,
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    background: Color = Color.Transparent,
    content: @Composable BoxScope.() -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val interaction = remember { MutableInteractionSource() }
    Box(modifier.fillMaxWidth().background(background)) {
        Box(
            Modifier.fillMaxWidth().then(
                when {
                    onClick != null -> Modifier.rowPress(onLongClick = if (actions.isNotEmpty()) ({ menu = true }) else null, onClick = onClick)
                    actions.isNotEmpty() -> Modifier.combinedClickable(interactionSource = interaction, indication = null, onClick = {}, onLongClick = { menu = true })
                    else -> Modifier
                },
            ),
            content = content,
        )
        if (actions.isNotEmpty()) {
            Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
                OrvyaDropdown(menu, { menu = false }, actions)
            }
        }
    }
}

/** Barra da seleção em lote embaixo da aba: contagem e a ação (Excluir). */
@Composable
internal fun MatterSelectionBar(count: Int, actionTitle: String, enabled: Boolean, destructive: Boolean = true, onAction: () -> Unit) {
    val c = Orvya.colors
    Column(Modifier.fillMaxWidth().background(c.canvas)) {
        OrvyaDivider()
        Row(
            Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = OrvyaLayout.margin),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(matterSelectionText(count), style = Orvya.type.footnote, color = c.graphite, modifier = Modifier.weight(1f))
            net.orvya.core.ui.TextLinkButton(
                actionTitle,
                enabled = enabled,
                color = if (destructive) c.statusDanger else c.brandPrimary,
                style = Orvya.type.body.w(FontWeight.Medium),
                onClick = onAction,
            )
        }
    }
}

/** Cabeçalho de seção numa lista preguiçosa, com ações à direita. */
@Composable
internal fun MatterSectionHeader(title: String, trailing: (@Composable androidx.compose.foundation.layout.RowScope.() -> Unit)? = null) {
    net.orvya.core.ui.SectionHeader(title, trailing = trailing)
}

/** Indicador centralizado numa linha (carregando a lista ou a próxima página). */
@Composable
internal fun MatterRowSpinner() {
    Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
}

/**
 * Seleção com busca em `/suggest`, com a opção de criar um nome novo (partes, qualificações e classes). Com `addField`, o
 * campo cinza de adicionar ("Adicionar cliente"); sem ele, a linha com o título e o valor escolhido.
 */
@Composable
internal fun MatterSuggestField(
    title: String,
    type: SuggestType,
    selection: SuggestOption?,
    onSelect: (SuggestOption?) -> Unit,
    creatable: Boolean = false,
    placeholder: String = "Selecionar",
    exclude: Set<String> = emptySet(),
    testTag: String? = null,
    addField: Boolean = false,
    divider: Boolean = true,
) {
    var presented by remember { mutableStateOf(false) }
    val tag = testTag ?: "matters.picker.${type.raw}"
    if (addField) {
        Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp)) {
            AddFieldButton(title, icon = "plus", modifier = Modifier.testTag(tag)) { presented = true }
        }
    } else {
        FormRow(Modifier.testTag(tag), onClick = { presented = true }, divider = divider) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Spacer(Modifier.width(12.dp))
            Text(
                selection?.label ?: placeholder,
                style = Orvya.type.body,
                color = if (selection == null) Orvya.colors.graphite else Orvya.colors.ink,
                maxLines = 2,
                textAlign = TextAlign.End,
                modifier = Modifier.weight(1f),
            )
        }
    }
    OrvyaSheet(visible = presented, onDismiss = { presented = false }, style = SheetStyle.FORM) {
        MatterSuggestList(
            type = type,
            title = title,
            creatable = creatable,
            exclude = exclude,
            onClear = if (selection != null) ({ onSelect(null); presented = false }) else null,
        ) { option ->
            onSelect(option)
            presented = false
        }
    }
}

/** Lista de busca do [MatterSuggestField]. */
@Composable
internal fun MatterSuggestList(
    type: SuggestType,
    title: String,
    creatable: Boolean = false,
    exclude: Set<String> = emptySet(),
    onClear: (() -> Unit)? = null,
    onSelect: (SuggestOption) -> Unit,
) {
    val session = LocalSession.current
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<SuggestOption>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    val trimmed = query.trim()
    LaunchedEffect(query, attempt) {
        delay(250)
        loading = true
        try {
            results = LookupService(session.client).suggest(type, trimmed, 20)
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }
    val shown = results.filter { it.id !in exclude }
    val canCreate = creatable && trimmed.isNotEmpty() && results.none { it.label.equals(trimmed, ignoreCase = true) }
    OrvyaScreen(title = title, actions = { if (onClear != null) TopBarTextButton("Limpar", onClick = onClear) }) {
        Column(Modifier.fillMaxSize()) {
            OrvyaSearchBar(query, { query = it }, "Buscar", autoFocus = true, onClose = { query = "" })
            Box(Modifier.weight(1f).fillMaxWidth()) {
                LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                    if (canCreate) {
                        item(key = "__create") {
                            Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                                AddFieldButton(
                                    "Adicionar “$trimmed”",
                                    icon = "plus",
                                    modifier = Modifier.testTag("matters.suggest.create").semantics { contentDescription = "Adicionar “$trimmed”" },
                                ) { onSelect(SuggestOption(id = "new:$trimmed", label = trimmed, sublabel = "Novo")) }
                            }
                        }
                    }
                    val err = error
                    if (err != null) {
                        item(key = "__error") { Box(Modifier.fillParentMaxSize()) { ErrorStateView(err) { attempt++ } } }
                    } else if (shown.isEmpty() && !loading && !canCreate) {
                        item(key = "__empty") {
                            Box(Modifier.fillParentMaxSize()) {
                                EmptyStateView(if (trimmed.isEmpty()) "Digite para buscar" else "Nenhum resultado", icon = "magnifyingglass")
                            }
                        }
                    }
                    dividedItems(shown, key = { it.id }) { option ->
                        net.orvya.core.ui.ListRow(onClick = { onSelect(option) }) {
                            Column(Modifier.weight(1f)) {
                                Text(option.label, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2)
                                option.sublabel?.takeIf { it.isNotEmpty() }?.let { sub ->
                                    Text(sub, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1)
                                }
                            }
                        }
                    }
                }
                if (loading && results.isEmpty()) Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
            }
        }
    }
}

/** Membro do escritório (responsável): mostra o nome e abre o seletor de membros empilhado. */
@Composable
internal fun MatterMemberField(title: String, userId: String?, onChange: (String) -> Unit, testTag: String = "matters.member") {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    LaunchedEffect(Unit) {
        if (members.isEmpty()) members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList())
    }
    val me = session.me
    val name: String? = when {
        userId == null -> null
        userId == me?.user?.id -> me?.user?.name
        else -> members.firstOrNull { it.userId == userId }?.name
    }
    val current by rememberUpdatedState(userId)
    FormNavRow(title, Modifier.testTag(testTag), value = name ?: "Selecionar") {
        navigator.push {
            MemberPicker(title, selection = setOfNotNull(current), onSelectionChange = { set -> set.firstOrNull()?.let { if (it != current) onChange(it) } }, single = true)
        }
    }
}

/** Texto para o campo de dinheiro a partir da API ("1500.5" → "1.500,50"). */
internal fun matterMoneyText(api: String?): String {
    if (api.isNullOrEmpty()) return ""
    return BR.money(api).replace("R$", "").trim().replace(" ", "").trim()
}

/** Valor para a API (vazio → nulo). */
internal fun matterMoneyApi(text: String): String? = if (text.isBlank()) null else BR.parseMoney(text)

/** Valor em reais digitado ("1.234,56"), com o rótulo à esquerda. */
@Composable
internal fun MatterMoneyField(title: String, text: String, onChange: (String) -> Unit, testTag: String = "matters.money") {
    FormLabeledTextField(title, text, onChange, Modifier.testTag(testTag), placeholder = "R$ 0,00", keyboardType = KeyboardType.Decimal)
}

/** Percentual com o rótulo à esquerda (só algarismos, vírgula e ponto). */
@Composable
internal fun MatterPercentField(title: String, text: String, onChange: (String) -> Unit, error: String? = null) {
    FormLabeledTextField(
        title, text, { v -> onChange(v.filter { it.isDigit() || it == ',' || it == '.' }) },
        placeholder = "0", keyboardType = KeyboardType.Decimal, error = error,
    )
}

/** Data opcional com chave "Informar". */
@Composable
internal fun MatterOptionalDateField(title: String, date: LocalDate?, onChange: (LocalDate?) -> Unit, today: LocalDate) {
    FormToggle(title, date != null, { on -> onChange(if (on) (date ?: today) else null) })
    if (date != null) FormDateField(title, date, { it?.let(onChange) })
}

/** Selo de situação do processo. */
@Composable
internal fun MatterStatusBadges(status: String, important: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        StatusBadge(if (status == "ACTIVE") "Ativo" else "Encerrado", if (status == "ACTIVE") StatusTone.SUCCESS else StatusTone.NEUTRAL)
        if (important) StatusBadge("Importante", StatusTone.DANGER)
    }
}

/** Texto do andamento/registro com "Ler mais" quando passa de 4 linhas (medido na largura e no tamanho de letra da tela). */
@Composable
internal fun MatterExpandableText(
    text: String,
    style: TextStyle = Orvya.type.subheadline,
    color: Color = Orvya.colors.ink,
    expanded: Boolean = false,
) {
    var open by remember(text) { mutableStateOf(false) }
    var truncated by remember(text) { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text,
            style = style,
            color = color,
            maxLines = if (open || expanded) Int.MAX_VALUE else 4,
            onTextLayout = { if (!open && !expanded && it.hasVisualOverflow) truncated = true },
            modifier = Modifier.fillMaxWidth(),
        )
        if (!expanded && (open || truncated)) {
            Box(Modifier.heightIn(min = 32.dp).pressDim { open = !open }, contentAlignment = Alignment.CenterStart) {
                Text(if (open) "Ler menos" else "Ler mais", style = Orvya.type.footnote.w(FontWeight.Medium), color = Orvya.colors.brandPrimary)
            }
        }
    }
}

/**
 * Número do processo (CNJ) numa linha de formulário, com a máscara aplicada durante a digitação e o cursor sempre no fim
 * (a máscara insere os separadores).
 */
@Composable
internal fun MatterCnjField(value: String, onValueChange: (String) -> Unit, modifier: Modifier = Modifier, placeholder: String = "Número do processo (CNJ)") {
    val c = Orvya.colors
    var field by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    if (field.text != value) field = TextFieldValue(value, TextRange(value.length))
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            BasicTextField(
                value = field,
                onValueChange = { new ->
                    val masked = net.orvya.feature.matters.data.MatterCNJ.mask(new.text)
                    field = TextFieldValue(masked, TextRange(masked.length))
                    if (masked != value) onValueChange(masked)
                },
                singleLine = true,
                textStyle = Orvya.type.body.copy(color = c.ink, fontFeatureSettings = "tnum"),
                cursorBrush = SolidColor(c.brandPrimary),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f),
                decorationBox = { inner ->
                    Box(contentAlignment = Alignment.CenterStart) {
                        if (field.text.isEmpty()) Text(placeholder, style = Orvya.type.body, color = c.graphite, maxLines = 1)
                        inner()
                    }
                },
            )
        }
        RowDivider()
    }
}
