package net.orvya.feature.financial

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import java.io.File
import java.math.BigDecimal
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.shareFile
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.ActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinAccount
import net.orvya.feature.financial.data.FinCategory
import net.orvya.feature.financial.data.FinCategoryList
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinCostCenter
import net.orvya.feature.financial.data.FinUpload
import net.orvya.feature.financial.data.FinancialBillingService
import net.orvya.feature.financial.data.FinancialChargesService
import net.orvya.feature.financial.data.FinancialService
import net.orvya.core.files.PickedFile
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.Me
import net.orvya.kit.MemberLookup
import net.orvya.kit.OfficeAction
import net.orvya.kit.Page
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can
import net.orvya.kit.parseLocalDate
import net.orvya.kit.todayIn

// Peças compartilhadas pelas telas do Financeiro, Honorários e Cobranças.

// MARK: - Serviços e permissões

/** Permissões e plano do Financeiro (como `perms.can`/`perms.feature` do web). */
internal class FinAccess(val me: Me?) {
    private val member = me?.membership
    val financial: Boolean get() = member?.can(OfficeAction.FINANCIAL_ACCESS) == true
    val honoraries: Boolean get() = member?.can(OfficeAction.HONORARIES_ACCESS) == true
    val admin: Boolean get() = member?.can(OfficeAction.ADMIN_ACCESS) == true

    /** Fluxo de caixa, faturas e escrita das configurações. */
    val planFinancial: Boolean get() = me?.feature("financial") ?: false

    /** Honorários e despesas. */
    val planBilling: Boolean get() = me?.feature("billing") ?: false
    val readOnly: Boolean get() = me?.isReadOnly ?: true
    val canWrite: Boolean get() = !readOnly
    val timeZone: ZoneId get() = me?.timeZone ?: SaoPaulo
    val today: LocalDate get() = todayIn(timeZone)
    val userId: String get() = me?.user?.id ?: ""
    val userName: String get() = me?.user?.name ?: ""
}

internal val SessionStore.finAccess: FinAccess get() = FinAccess(me)
internal val SessionStore.finService: FinancialService get() = FinancialService(client)
internal val SessionStore.finBilling: FinancialBillingService get() = FinancialBillingService(client)
internal val SessionStore.finCharges: FinancialChargesService get() = FinancialChargesService(client)

internal val PickedFile.finUpload: FinUpload get() = FinUpload(name, data, mimeType)

// MARK: - Estado de carregamento

/** Lista paginada por cursor com um dado extra da primeira página (totais), como o `FinCursorList` do iOS. */
@Stable
internal class FinCursorList<T : Any, M>(private val key: (T) -> String) {
    var fetch: suspend (cursor: String?) -> Pair<Page<T>, M?> = { Page<T>() to null }
    val items = mutableStateListOf<T>()
    var total by mutableStateOf<Int?>(null)
        private set
    var meta by mutableStateOf<M?>(null)
        private set
    var loading by mutableStateOf(false)
        private set
    var loadingMore by mutableStateOf(false)
        private set
    var error by mutableStateOf<Throwable?>(null)
        private set
    var loadedOnce by mutableStateOf(false)
        private set
    private var cursor: String? = null
    private var generation = 0

    val hasMore: Boolean get() = cursor != null

    suspend fun reload() {
        generation += 1
        val gen = generation
        loading = true
        try {
            val (page, m) = fetch(null)
            if (gen != generation) return
            items.clear()
            items.addAll(page.items)
            total = page.total
            meta = m
            cursor = page.nextCursor
            error = null
            loadedOnce = true
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (gen != generation) return
            error = e
            loadedOnce = true
        } finally {
            if (gen == generation) loading = false
        }
    }

    suspend fun loadMore(after: T) {
        if (cursor == null || loadingMore || items.lastOrNull()?.let(key) != key(after)) return
        loadingMore = true
        val gen = generation
        try {
            val (page, _) = fetch(cursor)
            if (gen != generation) return
            val known = items.map(key).toHashSet()
            items.addAll(page.items.filter { key(it) !in known })
            cursor = page.nextCursor
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            cursor = null
        } finally {
            loadingMore = false
        }
    }

    fun remove(id: String) {
        val before = items.size
        items.removeAll { key(it) == id }
        if (items.size < before) total = total?.let { maxOf(0, it - 1) }
    }

    fun replace(item: T) {
        val i = items.indexOfFirst { key(it) == key(item) }
        if (i >= 0) items[i] = item
    }
}

/** Contas, categorias e centros de custo usados nos formulários e filtros. */
@Stable
internal class FinLookups {
    var accounts by mutableStateOf<List<FinAccount>>(emptyList())
        private set
    var categories by mutableStateOf<FinCategoryList?>(null)
        private set
    var costCenters by mutableStateOf<List<FinCostCenter>>(emptyList())
        private set
    var members by mutableStateOf<List<MemberLookup>>(emptyList())
        private set
    var error by mutableStateOf<Throwable?>(null)
        private set
    var loaded by mutableStateOf(false)
        private set

    val activeAccounts: List<FinAccount> get() = accounts.filter { it.isActive }
    val defaultAccount: FinAccount? get() = accounts.firstOrNull { it.isDefault && it.isActive } ?: activeAccounts.firstOrNull()
    fun account(id: String?): FinAccount? = accounts.firstOrNull { it.id == id }
    fun category(id: String?): FinCategory? = categories?.flattened?.firstOrNull { it.id == id }
    fun memberName(id: String?): String = members.firstOrNull { it.userId == id }?.name ?: ""

    suspend fun load(session: SessionStore, force: Boolean = false) {
        if (loaded && !force) return
        val fin = session.finService
        val lookup = LookupService(session.client)
        try {
            coroutineScope {
                val a = async { fin.accounts() }
                val c = async { fin.categories() }
                val cc = async { fin.costCenters() }
                val m = async { runCatching { lookup.members() }.getOrNull() }
                accounts = a.await()
                categories = c.await()
                costCenters = cc.await()
                members = m.await() ?: emptyList()
            }
            error = null
            loaded = true
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
    }

    suspend fun reloadAccounts(session: SessionStore) {
        try {
            accounts = session.finService.accounts()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
        }
    }
}

/** Carrega a lista de membros do escritório (responsável), sem erro visível (o seletor mostra a pessoa da sessão). */
internal suspend fun loadMembers(session: SessionStore): List<MemberLookup> = try {
    LookupService(session.client).members()
} catch (e: CancellationException) {
    throw e
} catch (_: Throwable) {
    emptyList()
}

// MARK: - Formatação

internal object FinFormat {
    fun signedMoney(value: String, direction: String): String = if (direction == "OUT") "− " + BR.money(value) else BR.money(value)

    /** Texto de entrada a partir da string da API ("1234.5" → "1.234,50"). */
    fun input(value: String?): String {
        if (value.isNullOrEmpty()) return ""
        return BR.moneyInput(value).ifEmpty { value }
    }

    /** "1.234,56" → "1234.56"; vazio → null. */
    fun api(text: String): String? {
        val t = text.trim()
        if (t.isEmpty()) return null
        return BR.parseMoney(t)
    }

    /**
     * Percentual digitado ("2,5" ou "2.5") → 2.5. Com vírgula, o ponto é separador de milhar (como `BR.parseMoney`); sem
     * vírgula, o ponto é a casa decimal (teclados que mostram o ponto).
     */
    fun number(text: String): Double {
        var t = text.trim()
        if (t.contains(",")) t = t.replace(".", "").replace(",", ".")
        return t.toDoubleOrNull() ?: 0.0
    }

    fun numberInput(value: Double?): String = value?.let { BR.number(it, 2) } ?: ""

    fun monthTitle(year: Int, month: Int): String = BR.monthYear(LocalDate.of(year, month, 1))

    fun isNegative(value: String?): Boolean = BR.decimal(value) < BigDecimal.ZERO

    /** Valor decimal do texto digitado (dinheiro), para cálculos locais. */
    fun amount(text: String): BigDecimal = BR.decimal(api(text) ?: "0")

    /** Percentual da API ("4.65") com vírgula ("4,65"). */
    fun pct(raw: String): String = raw.replace(".", ",")

    /** Data do provedor ("2026-10-28 15:16:52") em "28/10/2026 15:16". */
    fun providerDateTime(s: String?): String {
        val d = parseLocalDate(s) ?: return "—"
        val time = if (s!!.length >= 16) s.substring(11, 16) else ""
        return BR.date(d) + if (time.isEmpty() || time == "00:00") "" else " $time"
    }

    /** "1 lançamento" / "3 lançamentos". */
    fun count(n: Int, one: String, many: String): String = "$n ${if (n == 1) one else many}"
}

// MARK: - Tons

internal object FinTone {
    fun entry(status: String): StatusTone = when (status) {
        "settled" -> StatusTone.SUCCESS
        "overdue" -> StatusTone.DANGER
        else -> StatusTone.WARNING
    }

    fun bill(status: String): StatusTone = when (status) {
        "PAID" -> StatusTone.SUCCESS
        "OVERDUE" -> StatusTone.DANGER
        "OPEN" -> StatusTone.INFO
        else -> StatusTone.NEUTRAL
    }

    fun billing(status: String): StatusTone = when (status) {
        "TO_BILL", "TO_REIMBURSE" -> StatusTone.WARNING
        "BILLED" -> StatusTone.INFO
        "RECEIVED", "REIMBURSED" -> StatusTone.SUCCESS
        "ADVANCED" -> StatusTone.INFO
        else -> StatusTone.NEUTRAL
    }

    fun chargeGroup(group: String?): StatusTone = when (group) {
        "RECEIVED", "CONFIRMED" -> StatusTone.SUCCESS
        "PENDING" -> StatusTone.INFO
        "OVERDUE" -> StatusTone.DANGER
        else -> StatusTone.NEUTRAL
    }

    fun carnet(status: String): StatusTone = when (status) {
        "UP_TO_DATE" -> StatusTone.INFO
        "OVERDUE" -> StatusTone.DANGER
        "PAID" -> StatusTone.SUCCESS
        else -> StatusTone.NEUTRAL
    }
}

/** Cor da categoria ("#RRGGBB"); inválida vira `null`. */
internal fun parseFinHex(hex: String?): Color? {
    val s = (hex ?: "").trim().trimStart('#')
    if (s.length != 6) return null
    val v = s.toLongOrNull(16) ?: return null
    return Color(0xFF000000 or v)
}

@Composable
internal fun finColor(hex: String?): Color = parseFinHex(hex) ?: Orvya.colors.graphite

/** "#RRGGBB" a partir de uma cor (seletor de cor das categorias). */
internal fun Color.finHex(): String {
    fun c(v: Float) = (v * 255).toInt().coerceIn(0, 255)
    return String.format(java.util.Locale.ROOT, "#%02X%02X%02X", c(red), c(green), c(blue))
}

// MARK: - Estrutura das telas

/** Título e cabeçalho fixo (as abas do Financeiro) de uma seção: a mesma tela serve embutida ou sozinha. */
internal class FinChrome(val title: String, val header: (@Composable () -> Unit)? = null)

/** Tela de seção do Financeiro: topo com título, ações e pesquisa; o cabeçalho fixo (abas) e o conteúdo. */
@Composable
internal fun FinPage(
    chrome: FinChrome,
    actions: (@Composable RowScope.() -> Unit)? = null,
    search: ScreenSearch? = null,
    bottomBar: (@Composable RowScope.() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    OrvyaScreen(title = chrome.title, actions = actions, search = search, bottomBar = bottomBar) {
        Column(Modifier.fillMaxSize()) {
            chrome.header?.invoke()
            Box(Modifier.weight(1f).fillMaxWidth(), content = content)
        }
    }
}

/** Controle segmentado com a margem do app (o `Picker(.segmented)` do iOS). */
@Composable
internal fun FinSegmented(options: List<ChoiceOption<String>>, selection: String, testTag: String? = null, enabled: Boolean = true, onSelect: (String) -> Unit) {
    Box(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).alpha(if (enabled) 1f else 0.5f)
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
    ) {
        SegmentedControl(options, selection, { if (enabled) onSelect(it) })
    }
}

/** Escolha em linhas com a marca (o `Picker(.inline)` do iOS). */
@Composable
internal fun FinInlineChoice(options: List<ChoiceOption<String>>, selection: String, onSelect: (String) -> Unit) {
    options.forEach { o ->
        FormRow(onClick = { onSelect(o.value) }) {
            Text(o.title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            if (o.value == selection) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
        }
    }
}

/** Linha da lista com seleção em lote: na seleção, o toque marca a linha; fora dela, abre e o toque longo mostra as ações. */
@Composable
internal fun FinSelectableRow(
    selecting: Boolean,
    selected: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier,
    actions: List<MenuItem> = emptyList(),
    onClick: (() -> Unit)?,
    content: @Composable RowScope.() -> Unit,
) {
    ListRow(modifier, onClick = if (selecting) onToggle else onClick, actions = if (selecting) emptyList() else actions) {
        if (selecting) {
            SelectionMark(selected)
            Spacer(Modifier.width(12.dp))
        }
        content()
        if (!selecting && onClick != null) {
            Spacer(Modifier.width(8.dp))
            Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
        }
    }
}

/** Barra de baixo da seleção em lote: "Selecionar todos" à esquerda e o menu "Ações (n)" à direita. */
@Composable
internal fun RowScope.FinSelectionBar(
    selectTitle: String,
    selectEnabled: Boolean,
    onSelect: () -> Unit,
    actionsTitle: String,
    actionsEnabled: Boolean,
    actions: List<MenuItem>,
    actionsTag: String? = null,
) {
    TextLinkButton(selectTitle, enabled = selectEnabled, onClick = onSelect)
    Spacer(Modifier.weight(1f))
    var open by remember { mutableStateOf(false) }
    Box(if (actionsTag != null) Modifier.testTag(actionsTag) else Modifier) {
        Row(
            Modifier.heightIn(min = 44.dp).pressDim(actionsEnabled) { open = true },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val color = if (actionsEnabled) Orvya.colors.brandPrimary else Orvya.colors.graphite
            Icon(sfIcon("ellipsis.circle"), contentDescription = null, tint = color, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(6.dp))
            Text(actionsTitle, style = Orvya.type.body, color = color)
        }
        net.orvya.core.ui.OrvyaDropdown(open, { open = false }, actions)
    }
}

// MARK: - Campos

/** Campo de texto de formulário com o identificador de teste no próprio campo. */
@Composable
internal fun FinTextField(
    placeholder: String,
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    testTag: String? = null,
    keyboardType: KeyboardType = KeyboardType.Text,
    multiline: Boolean = false,
    enabled: Boolean = true,
    secure: Boolean = false,
    autoCorrect: Boolean = true,
    error: String? = null,
    maxLength: Int? = null,
) {
    Column(modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            OrvyaTextInput(
                value, { v -> onValueChange(if (maxLength != null && v.length > maxLength) v.take(maxLength) else v) }, placeholder,
                Modifier.weight(1f).then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
                singleLine = !multiline, minLines = if (multiline) 2 else 1, maxLines = if (multiline) 6 else 1,
                keyboardType = keyboardType, enabled = enabled, secure = secure,
                autoCorrect = autoCorrect && !secure && keyboardType == KeyboardType.Text,
                capitalization = if (autoCorrect) androidx.compose.ui.text.input.KeyboardCapitalization.Sentences else androidx.compose.ui.text.input.KeyboardCapitalization.None,
            )
        }
        if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
        RowDivider()
    }
}

/** Campo com o rótulo à esquerda, o valor à direita e um prefixo/sufixo ("R$", "%"). */
@Composable
private fun FinAffixField(
    title: String,
    text: String,
    onTextChange: (String) -> Unit,
    placeholder: String,
    prefix: String?,
    suffix: String?,
    keyboardType: KeyboardType,
    error: String?,
    enabled: Boolean,
    testTag: String?,
) {
    Column(Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.6f)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Spacer(Modifier.width(12.dp))
            Spacer(Modifier.weight(1f))
            if (prefix != null) {
                Text(prefix, style = Orvya.type.body, color = Orvya.colors.graphite)
                Spacer(Modifier.width(4.dp))
            }
            OrvyaTextInput(
                text, onTextChange, placeholder,
                Modifier.width(140.dp).then(if (testTag != null) Modifier.testTag(testTag) else Modifier),
                style = Orvya.type.body.copy(textAlign = TextAlign.End),
                keyboardType = keyboardType, enabled = enabled, autoCorrect = false,
            )
            if (suffix != null) {
                Spacer(Modifier.width(4.dp))
                Text(suffix, style = Orvya.type.body, color = Orvya.colors.graphite)
            }
        }
        if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
        RowDivider()
    }
}

/** Campo de valor em reais (teclado decimal, "1.234,56"). */
@Composable
internal fun FinMoneyField(
    title: String,
    text: String,
    onTextChange: (String) -> Unit,
    error: String? = null,
    allowsNegative: Boolean = false,
    enabled: Boolean = true,
    testTag: String = "financial.valor",
) {
    FinAffixField(
        title, text, onTextChange, "0,00", "R$", null,
        if (allowsNegative) KeyboardType.Text else KeyboardType.Decimal, error, enabled, testTag,
    )
}

/** Campo de percentual. */
@Composable
internal fun FinPercentField(title: String, text: String, onTextChange: (String) -> Unit, error: String? = null, enabled: Boolean = true) {
    FinAffixField(title, text, onTextChange, "0", null, "%", KeyboardType.Decimal, error, enabled, null)
}

/** Número inteiro com o rótulo ao lado (dias, próxima fatura). */
@Composable
internal fun FinNumberField(title: String, text: String, onTextChange: (String) -> Unit, placeholder: String = "", error: String? = null, enabled: Boolean = true) {
    FinAffixField(title, text, { v -> onTextChange(v.filter { it.isDigit() }) }, placeholder, null, null, KeyboardType.Number, error, enabled, null)
}

/** Erro geral do formulário (sem campo específico) ou o aviso de campos a revisar. */
@Composable
internal fun FinFormError(runner: ActionRunner) {
    val e = runner.error ?: return
    val text = if (e.fieldMessages.isEmpty()) e.userMessage else ApiError.VALIDATION_MESSAGE
    Row(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("financial.erro"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        Text(text, style = Orvya.type.footnote, color = Orvya.colors.statusDanger)
    }
    RowDivider()
}

/** Seleção de membro do escritório (responsável) num seletor de menu. */
@Composable
internal fun FinMemberPicker(title: String, members: List<MemberLookup>, selection: String, fallbackName: String, onSelect: (String) -> Unit) {
    val options = if (members.isEmpty()) {
        listOf(ChoiceOption(selection, fallbackName))
    } else {
        members.filter { it.status == null || it.status == "ACTIVE" || it.userId == selection }.map { ChoiceOption(it.userId, it.name) }
    }
    FormPicker(title, options, selection, onSelect)
}

/** Texto de apoio em grafite numa linha de formulário. */
@Composable
internal fun FinNote(text: String, color: Color = Orvya.colors.graphite, divider: Boolean = true) {
    Text(text, style = Orvya.type.footnote, color = color, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp))
    if (divider) RowDivider()
}

/** Faixa de aviso numa linha de formulário. */
@Composable
internal fun FinBanner(text: String, tone: StatusTone = StatusTone.WARNING, icon: String = "exclamationmark") {
    Box(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp)) { BannerView(text, tone, icon) }
}

/** Linha de total (rótulo e valor), negativa com "−". */
@Composable
internal fun FinTotalRow(label: String, value: String?, bold: Boolean = false, negative: Boolean = false) {
    FormRow {
        val style = Orvya.type.body.w(if (bold) FontWeight.SemiBold else FontWeight.Normal)
        Text(label, style = style, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(12.dp))
        Text((if (negative) "− " else "") + BR.money(value), style = style.monospacedDigits(), color = Orvya.colors.ink)
    }
}

/** Linha com carregando. */
@Composable
internal fun FinLoadingRow(text: String? = null) {
    Row(Modifier.fillMaxWidth().padding(16.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        net.orvya.core.ui.ProgressSpinner()
        if (text != null) {
            Spacer(Modifier.width(10.dp))
            Text(text, style = Orvya.type.body, color = Orvya.colors.graphite)
        }
    }
}

// MARK: - Indicadores

internal class FinKpiData(
    val label: String,
    val value: String,
    val hint: String? = null,
    val tone: StatusTone = StatusTone.NEUTRAL,
    val enabled: Boolean = true,
    val onClick: (() -> Unit)? = null,
)

/** Indicador (KPI) compacto. */
@Composable
internal fun FinKpi(k: FinKpiData, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Column(
        modifier.clip(RoundedCornerShape(OrvyaRadius.card)).background(c.soft)
            .then(if (k.onClick != null) Modifier.pressDim(k.enabled, onClick = k.onClick) else Modifier)
            .alpha(if (k.onClick != null && !k.enabled) 0.6f else 1f)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(k.label, style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(
            k.value,
            style = Orvya.type.headline.monospacedDigits(),
            color = if (k.tone == StatusTone.NEUTRAL) c.ink else k.tone.color(),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (k.hint != null) Text(k.hint, style = Orvya.type.caption2, color = c.graphite, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Grade de indicadores em duas colunas. */
@Composable
internal fun FinKpiGrid(items: List<FinKpiData>, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        items.chunked(2).forEach { pair ->
            Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                pair.forEach { FinKpi(it, Modifier.weight(1f).fillMaxSize()) }
                if (pair.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

/** Navegação de mês ("‹ Novembro de 2026 ›"). */
@Composable
internal fun FinMonthNav(year: Int, month: Int, onChange: (year: Int, month: Int) -> Unit) {
    fun shift(n: Int) {
        var m = month + n
        var y = year
        if (m < 1) { m = 12; y -= 1 }
        if (m > 12) { m = 1; y += 1 }
        onChange(y, m)
    }
    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).testTag("financial.mes"), verticalAlignment = Alignment.CenterVertically) {
        ActionIconButton("chevron.left", "Mês anterior") { shift(-1) }
        Text(FinFormat.monthTitle(year, month), style = Orvya.type.headline, color = Orvya.colors.ink, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
        ActionIconButton("chevron.right", "Próximo mês") { shift(1) }
    }
}

/** Etiqueta removível de filtro ativo. */
@Composable
internal fun FinFilterChip(label: String, onClear: () -> Unit) {
    Row(
        Modifier.heightIn(min = 32.dp).clip(CircleShape).background(Orvya.colors.soft)
            .pressDim(onClick = onClear).padding(horizontal = 10.dp)
            .then(Modifier.testTag("financial.filtro")),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(sfIcon("xmark.circle.fill"), contentDescription = "Remover filtro $label", tint = Orvya.colors.graphite, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(4.dp))
        Text(label, style = Orvya.type.caption, color = Orvya.colors.ink)
    }
}

@Composable
internal fun FinChipsRow(content: @Composable RowScope.() -> Unit) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        content = content,
    )
}

/** Estado vazio para quem não tem acesso (como os empty states de bloqueio do web). */
@Composable
internal fun FinLockedView(title: String, message: String) {
    StateMessageView(title, message, "lock", Modifier.testTag("financial.bloqueado"))
}

// MARK: - Copiar, compartilhar e cobrança

internal fun finCopy(context: Context, text: String, toasts: ToastCenter, message: String) {
    copyToClipboard(context, text)
    toasts.success(message)
}

/** Valor longo (linha digitável, Pix, link) com o botão de copiar. */
@Composable
internal fun FinCopyRow(label: String, value: String, copiedMessage: String, identifier: String) {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, style = Orvya.type.caption, color = Orvya.colors.graphite)
        SelectionContainer {
            Text(value, style = Orvya.type.footnote.copy(fontFamily = FontFamily.Monospace), color = Orvya.colors.ink, maxLines = 4, overflow = TextOverflow.Ellipsis)
        }
        Row(
            Modifier.heightIn(min = 36.dp).pressDim { finCopy(context, value, toasts, copiedMessage) }.testTag("$identifier.copiar"),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(sfIcon("doc.on.doc"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("Copiar", style = Orvya.type.subheadline, color = Orvya.colors.brandPrimary)
        }
    }
    RowDivider()
}

/** Linha que abre um endereço no navegador (o `Link` do iOS). */
@Composable
internal fun FinLinkRow(title: String, icon: String, url: String, testTag: String? = null) {
    val context = LocalContext.current
    net.orvya.core.ui.FormButton(title, icon = icon, modifier = if (testTag != null) Modifier.testTag(testTag) else Modifier) { openUrl(context, url) }
}

/** Cobrança (boleto/Pix) emitida para lançamento ou fatura: situação, linha digitável, Pix com QR, links. */
@Composable
internal fun FinChargeInfoSection(charge: FinChargeResult) {
    FormSection("Cobrança (boleto/Pix)") {
        charge.statusLabel?.let { InfoRow("Situação da cobrança", it) }
        charge.identificationField?.takeIf { it.isNotEmpty() }?.let {
            FinCopyRow("Linha digitável", it, "Linha digitável copiada.", "financial.linha")
        }
        charge.pix?.payload?.takeIf { it.isNotEmpty() }?.let { pix ->
            Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                FinQRCode(pix)
                charge.pix.expiresAt?.let {
                    Text("Válido até ${BR.dateTime(it, SaoPaulo)}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
            }
            RowDivider()
            FinCopyRow("Pix copia e cola", pix, "Código Pix copiado.", "financial.pix")
        }
        charge.invoiceUrl?.let { link ->
            FinCopyRow("Link da fatura", link, "Link copiado.", "financial.link")
            FinLinkRow("Abrir fatura", "safari", link)
        }
        charge.bankSlipUrl?.let { FinLinkRow("Baixar boleto", "arrow.down.doc", it) }
    }
}

/** Tela da cobrança emitida (depois de "Emitir boleto/Pix"). */
@Composable
internal fun FinChargeResultScreen(charge: FinChargeResult) {
    val dismiss = rememberDismiss()
    OrvyaScreen(
        title = "Cobrança emitida",
        actions = { TopBarTextButton("Concluir", Modifier.testTag("financial.concluir"), bold = true) { dismiss() } },
    ) {
        OrvyaForm {
            if (charge.simulated == true) {
                FormSection { FinBanner("Ambiente simulado: a cobrança é fictícia.", StatusTone.INFO, "info") }
            }
            if (charge.value != null) {
                FormSection {
                    InfoRow("Valor", BR.money(charge.value))
                    InfoRow("Vencimento", BR.date(charge.dueDate))
                }
            }
            FinChargeInfoSection(charge)
        }
    }
}

/** Arquivo baixado e gravado no aparelho para compartilhar ou salvar. */
internal class FinLocalFile(val file: File, val mimeType: String)

internal class FinFiles(val title: String, val files: List<FinLocalFile>)

/** Vários arquivos baixados (faturas, boletos) para compartilhar ou salvar (a folha de compartilhar do Android). */
@Composable
internal fun FinFilesScreen(files: FinFiles) {
    val context = LocalContext.current
    OrvyaScreen(
        title = files.title,
        actions = {
            TopBarIconButton("square.and.arrow.up", "Compartilhar todos") { shareFiles(context, files.files) }
        },
    ) {
        OrvyaForm {
            FormSection(footer = "Toque num arquivo para compartilhar, imprimir ou salvar em Arquivos.") {
                files.files.forEach { f ->
                    FormRow(onClick = { shareFile(context, f.file, f.mimeType) }) {
                        Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                        Text(f.file.name, style = Orvya.type.body, color = Orvya.colors.brandPrimary, maxLines = 2, overflow = TextOverflow.MiddleEllipsis)
                    }
                }
            }
        }
    }
}

/** Compartilha vários arquivos pela folha do sistema. */
internal fun shareFiles(context: Context, files: List<FinLocalFile>) {
    if (files.size == 1) {
        shareFile(context, files[0].file, files[0].mimeType)
        return
    }
    val uris = ArrayList(files.map { TemporaryFiles.uri(context, it.file) })
    val send = Intent(Intent.ACTION_SEND_MULTIPLE).setType(if (files.all { it.mimeType == files[0].mimeType }) files[0].mimeType else "*/*")
        .putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, "Compartilhar").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

// MARK: - Seletor de cor

private val FinPalette = listOf(
    "#006ED5", "#1F7A4D", "#067D4D", "#2E9E6A", "#626E85", "#3B4A63", "#AA3333", "#BA3630",
    "#D9534F", "#A24E00", "#E07B00", "#F5B000", "#7C3AED", "#9B59B6", "#C2185B", "#E91E63",
    "#00838F", "#0097A7", "#5D4037", "#795548", "#455A64", "#607D8B", "#2B2B2B", "#8BC34A",
)

/** Cor da categoria (no iPhone, o `ColorPicker` do sistema; aqui, a paleta num diálogo). */
@Composable
internal fun FinColorRow(label: String, hex: String, onChange: (String) -> Unit, error: String? = null) {
    var open by remember { mutableStateOf(false) }
    val current = finColor(hex)
    FormRow(onClick = { open = true }) {
        Text(label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
        Box(Modifier.size(28.dp).clip(CircleShape).background(current).border(1.dp, Orvya.colors.line, CircleShape))
    }
    if (error != null) FieldErrorText(error, Modifier.padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp))
    if (open) {
        Dialog(onDismissRequest = { open = false }) {
            Column(
                Modifier.clip(RoundedCornerShape(16.dp)).background(Orvya.colors.card).padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(label, style = Orvya.type.headline, color = Orvya.colors.ink)
                FinPalette.chunked(6).forEach { row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        row.forEach { h ->
                            val selected = h.equals(hex, ignoreCase = true)
                            Box(
                                Modifier.size(36.dp).clip(CircleShape).background(parseFinHex(h) ?: Color.Gray)
                                    .border(if (selected) 3.dp else 1.dp, if (selected) Orvya.colors.ink else Orvya.colors.line, CircleShape)
                                    .pressDim {
                                        onChange(h)
                                        open = false
                                    },
                                contentAlignment = Alignment.Center,
                            ) {
                                if (selected) Icon(sfIcon("checkmark"), contentDescription = "Selecionada", tint = Color.White, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TextLinkButton("Cancelar") { open = false }
                }
            }
        }
    }
}

/** Sessão atual (atalho). */
@Composable
internal fun rememberFinAccess(): FinAccess = FinAccess(LocalSession.current.me)

/** Algum dos valores mudou desde a abertura da tela (alterações pendentes no formulário). */
@Composable
internal fun rememberFinDirty(vararg values: Any?): Boolean {
    val initial = remember { values.toList() }
    return values.toList() != initial
}
