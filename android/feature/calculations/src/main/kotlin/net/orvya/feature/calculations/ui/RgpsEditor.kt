package net.orvya.feature.calculations.ui

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.FilePreviewer
import net.orvya.core.files.openUrl
import net.orvya.core.files.readPickedFile
import net.orvya.core.nav.HideTabBar
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.PreventSheetDismiss
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.ActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.sfIcon
import net.orvya.feature.calculations.data.CalcDecimal
import net.orvya.feature.calculations.data.CalculationsService
import net.orvya.feature.calculations.data.RgpsDetail
import net.orvya.feature.calculations.data.RgpsIntegrationStatus
import net.orvya.feature.calculations.data.RgpsJSON
import net.orvya.feature.calculations.data.RgpsOptions
import net.orvya.feature.calculations.data.RgpsPdf
import net.orvya.feature.calculations.data.RgpsReadingType
import net.orvya.feature.calculations.data.RgpsSaveBody
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.Endpoint
import net.orvya.kit.MultipartForm
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.boolValue
import net.orvya.kit.doubleValue
import net.orvya.kit.get
import net.orvya.kit.intValue
import net.orvya.kit.iso
import net.orvya.kit.parseLocalDate
import net.orvya.kit.stringValue
import net.orvya.kit.userMessage

// Estado e ações comuns às calculadoras da Fábrica (RGPS Benefícios e RGPS Atrasados): carregar, salvar rascunho,
// salvar e calcular (fila da Fábrica acompanhada a cada 3 s), duplicar e excluir, com vínculos e aviso de edição em
// outra sessão. A entrada segue o contrato da Fábrica (JSON livre), editada por caminhos ("dadosSegurado.sexo").

private data class RgpsEditorSnapshot(
    val input: Map<String, JsonElement>,
    val description: String,
    val options: RgpsOptions,
    val matterId: String?,
    val contactId: String?,
)

@Stable
internal class RgpsEditorModel(initialKind: String, initialId: String?, private val defaults: () -> Map<String, JsonElement>) {
    var kind by mutableStateOf(initialKind)
    var id by mutableStateOf(initialId)
        private set
    var detail by mutableStateOf<RgpsDetail?>(null)
        private set
    var loadError by mutableStateOf<Throwable?>(null)
        private set
    var integration by mutableStateOf<RgpsIntegrationStatus?>(null)
        private set
    var input by mutableStateOf(defaults())
    var description by mutableStateOf("")
    var options by mutableStateOf(RgpsOptions())
    var matter by mutableStateOf<SuggestOption?>(null)
    var contact by mutableStateOf<SuggestOption?>(null)
    var remoteChanged by mutableStateOf(false)
    var pollTick by mutableIntStateOf(0)
        private set
    val runner = ActionRunner()
    private var baseline by mutableStateOf<RgpsEditorSnapshot?>(null)
    private var client: ApiClient? = null

    val service: CalculationsService? get() = client?.let { CalculationsService(it) }
    val isRunning: Boolean get() = detail?.isRunning == true
    private val snapshot: RgpsEditorSnapshot get() = RgpsEditorSnapshot(input, description, options, matter?.id, contact?.id)
    val dirty: Boolean get() = baseline?.let { it != snapshot } ?: false
    val currentKind: String get() = detail?.kind ?: kind

    fun editable(readOnly: Boolean): Boolean = !readOnly && (id == null || detail?.canManage == true)

    fun canRun(readOnly: Boolean): Boolean = editable(readOnly) && !runner.isRunning && !isRunning && integration?.active == true

    // MARK: Entrada por caminho

    fun value(path: String): JsonElement? = RgpsJSON.get(JsonObject(input), RgpsJSON.split(path))

    fun set(path: String, value: JsonElement?) {
        val updated = RgpsJSON.set(JsonObject(input), RgpsJSON.split(path), value ?: JsonNull)
        (updated as? JsonObject)?.let { input = it }
    }

    fun text(path: String): String = value(path).stringValue ?: ""
    fun setText(path: String, v: String, max: Int = 400) = set(path, JsonPrimitive(v.take(max)))
    fun optionalText(path: String): String? = value(path).stringValue
    fun setOptionalText(path: String, v: String?) = set(path, v?.let { JsonPrimitive(it) })
    fun date(path: String): LocalDate? = parseLocalDate(value(path).stringValue)
    fun setDate(path: String, d: LocalDate?) = set(path, d?.let { JsonPrimitive(it.iso) })

    /** Data obrigatória como texto ("" quando vazia, como o web). */
    fun setRequiredDate(path: String, d: LocalDate?) = set(path, JsonPrimitive(d?.iso ?: ""))
    fun bool(path: String): Boolean = value(path).boolValue == true
    fun setBool(path: String, v: Boolean) = set(path, JsonPrimitive(v))
    fun int(path: String): Int? = value(path).intValue
    fun setInt(path: String, v: Int?) = set(path, v?.let { JsonPrimitive(it) })
    fun choice(path: String, default: String): String = value(path).stringValue ?: default
    fun setChoice(path: String, v: String) = set(path, JsonPrimitive(v))

    /** Valor em reais guardado como número JSON (a Fábrica usa números). */
    fun money(path: String): String? = value(path).doubleValue?.let { CalcDecimal.fromDouble(it) }
    fun setMoney(path: String, v: String?) = set(path, v?.toDoubleOrNull()?.let { JsonPrimitive(it) })

    /** Fração da API (0,1) ↔ percentual digitado ("10"). */
    fun percent(path: String): String? = value(path).doubleValue?.let { CalcDecimal.fromDouble(Math.round(it * 1_000_000).toDouble() / 10_000) }
    fun setPercent(path: String, pct: String?) = set(path, pct?.toDoubleOrNull()?.let { JsonPrimitive(Math.round(it * 10_000).toDouble() / 1_000_000) })

    fun array(path: String): List<JsonElement> = (value(path) as? JsonArray) ?: emptyList()
    fun setArray(path: String, items: List<JsonElement>) = set(path, JsonArray(items))

    // MARK: Carregar e salvar

    suspend fun start(client: ApiClient, prefillMatterId: String? = null, prefillContactId: String? = null) {
        if (this.client == null) this.client = client
        if (integration == null) integration = runCatching { CalculationsService(client).rgpsStatus() }.getOrNull()
        if (id != null) {
            if (detail == null) load()
        } else if (baseline == null) {
            if (prefillMatterId != null) {
                runCatching { client.send<JsonElement>(Endpoint.get("/matters/$prefillMatterId")) }.getOrNull()?.let {
                    matter = SuggestOption(prefillMatterId, it["title"].stringValue ?: "Processo")
                }
            }
            if (prefillContactId != null) {
                runCatching { client.send<JsonElement>(Endpoint.get("/contacts/$prefillContactId")) }.getOrNull()?.let {
                    contact = SuggestOption(prefillContactId, it["name"].stringValue ?: "Pessoa")
                }
            }
            baseline = snapshot
        }
    }

    private fun hydrate(d: RgpsDetail) {
        detail = d
        input = defaults() + d.input
        description = d.description
        options = d.options
        matter = d.matter?.let { SuggestOption(it.id, it.title) }
        contact = d.contact?.let { SuggestOption(it.id, it.name) }
        baseline = snapshot
        remoteChanged = false
    }

    suspend fun load() {
        val cid = id ?: return
        val s = service ?: return
        try {
            hydrate(s.rgpsGet(cid))
            loadError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (detail == null) loadError = e
        }
    }

    /** Consulta da fila (a cada 3 s): avisa quando a Fábrica conclui ou falha; não sobrescreve edição pendente. */
    suspend fun poll(toasts: ToastCenter) {
        val cid = id ?: return
        val s = service ?: return
        if (!isRunning) return
        val fresh = runCatching { s.rgpsGet(cid) }.getOrNull()
        if (fresh == null) {
            pollTick += 1
            return
        }
        val wasRunning = isRunning
        if (dirty) detail = fresh else hydrate(fresh)
        if (wasRunning && fresh.status == "COMPUTED") toasts.success("Cálculo concluído pela Fábrica de Cálculos.")
        if (wasRunning && fresh.status == "FAILED") toasts.error("A Fábrica de Cálculos não concluiu o cálculo. Veja o motivo na tela.")
        pollTick += 1
    }

    private fun body() = RgpsSaveBody(currentKind, description, input, options, matter?.id, contact?.id, if (id == null) null else detail?.updatedAt)

    private suspend fun save(): String {
        val s = service ?: throw ApiError.Cancelled()
        val cid = id
        return if (cid != null) s.rgpsUpdate(cid, body()) else s.rgpsCreate(body())
    }

    private fun report(toasts: ToastCenter) {
        val e = runner.error ?: return
        if (e.code == "CALCULATION_CHANGED") remoteChanged = true
        toasts.error(e)
    }

    suspend fun saveDraft(toasts: ToastCenter) {
        var saved: String? = null
        val ok = runner.run { saved = save() }
        val sid = saved
        if (!ok || sid == null) return report(toasts)
        id = sid
        baseline = snapshot
        load()
        toasts.success("Cálculo salvo.")
    }

    suspend fun saveAndRun(toasts: ToastCenter) {
        val s = service ?: return
        var saved: String? = null
        val ok = runner.run {
            val newId = save()
            saved = newId
            s.rgpsRun(newId)
        }
        saved?.let { id = it }
        if (saved != null) {
            baseline = snapshot
            load()
        }
        if (!ok) return report(toasts)
        toasts.success("Cálculo enviado. O resultado aparece aqui assim que a Fábrica responder.")
    }

    suspend fun duplicate(toasts: ToastCenter): String? {
        val cid = id ?: return null
        val s = service ?: return null
        var newId: String? = null
        val ok = runner.run { newId = s.rgpsDuplicate(cid) }
        if (!ok) {
            report(toasts)
            return null
        }
        toasts.success("Cálculo duplicado.")
        return newId
    }

    suspend fun remove(toasts: ToastCenter): Boolean {
        val cid = id ?: return false
        val s = service ?: return false
        val ok = runner.run { s.rgpsDelete(cid) }
        if (!ok) {
            report(toasts)
            return false
        }
        baseline = snapshot
        toasts.success("Cálculo excluído.")
        return true
    }

    /** Descarta as alterações (sair sem salvar). */
    fun discard() {
        baseline = snapshot
    }

    /** Aplica um arquivo .calc lido pela Fábrica (só as chaves de entrada da calculadora). */
    fun applyCalcFile(result: JsonElement?, keys: List<String>) {
        if (result == null) return
        val source = (result["dados"] as? JsonObject) ?: (result as? JsonObject) ?: emptyMap()
        val merged = defaults().toMutableMap()
        var any = false
        for (key in keys) {
            source[key]?.let {
                merged[key] = it
                any = true
            }
        }
        if (any) input = merged
    }
}

@Composable
internal fun rememberRgpsModel(kind: String, id: String?, defaults: () -> Map<String, JsonElement>): RgpsEditorModel =
    remember(id) { RgpsEditorModel(kind, id, defaults) }

// MARK: - Leitura de documentos pela Fábrica

internal sealed class RgpsReadingState {
    data object Idle : RgpsReadingState()
    data class Running(val name: String) : RgpsReadingState()
    data class Done(val name: String) : RgpsReadingState()
    data class Failed(val name: String, val message: String) : RgpsReadingState()
}

/** Envia o arquivo para leitura e acompanha até concluir (`done`), falhar ou estourar o tempo. */
internal suspend fun rgpsRead(
    type: RgpsReadingType,
    fileName: String,
    data: ByteArray,
    client: ApiClient,
    onState: (RgpsReadingState) -> Unit,
): JsonElement? {
    onState(RgpsReadingState.Running(fileName))
    val service = CalculationsService(client)
    try {
        val mime = MultipartForm.mimeType(fileName.substringAfterLast('.', ""))
        val id = service.startReading(type, fileName, data, if (mime == "application/octet-stream") "application/json" else mime)
        for (attempt in 0..150) {
            delay(if (attempt < 5) 1500 else 3000)
            val r = service.reading(id)
            when (r.state) {
                "done" -> {
                    onState(RgpsReadingState.Done(fileName))
                    return r.result ?: JsonNull
                }
                "failed" -> {
                    onState(RgpsReadingState.Failed(fileName, r.error ?: "A leitura não foi concluída."))
                    return null
                }
            }
        }
        onState(RgpsReadingState.Failed(fileName, "A leitura demorou mais que o esperado. Envie o arquivo de novo."))
    } catch (e: CancellationException) {
        onState(RgpsReadingState.Idle)
        throw e
    } catch (e: Throwable) {
        onState(RgpsReadingState.Failed(fileName, e.userMessage))
    }
    return null
}

/** Botão que envia o documento para leitura pela Fábrica e devolve o resultado para a tela usar. */
@Composable
internal fun RgpsReadingButton(type: RgpsReadingType, label: String, mimeTypes: Array<String>, disabled: Boolean = false, onResult: (JsonElement) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var state by remember { mutableStateOf<RgpsReadingState>(RgpsReadingState.Idle) }
    val running = state is RgpsReadingState.Running
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val picked = readPickedFile(context, uri)
        if (picked == null) {
            toasts.error("Não foi possível abrir o arquivo.")
            return@rememberLauncherForActivityResult
        }
        if (picked.size > 20 * 1024 * 1024) {
            toasts.error("O arquivo passa de 20 MB, o limite da leitura.")
            return@rememberLauncherForActivityResult
        }
        scope.launch {
            val r = rgpsRead(type, picked.name, picked.data, session.client) { state = it }
            if (r != null) {
                onResult(r)
                toasts.success("Arquivo lido e dados importados.")
            }
        }
    }
    Column(Modifier.fillMaxWidth()) {
        FormRow(Modifier.testTag("calculations.leitura.${type.raw}"), onClick = { launcher.launch(mimeTypes) }, enabled = !disabled && !running) {
            Icon(sfIcon("doc.badge.arrow.up"), contentDescription = null, tint = if (disabled) Orvya.colors.graphite else Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(10.dp))
            Text(label, style = Orvya.type.body, color = if (disabled) Orvya.colors.graphite else Orvya.colors.brandPrimary, modifier = Modifier.weight(1f))
            if (running) ProgressSpinner()
        }
        when (val s = state) {
            is RgpsReadingState.Running -> CalcNote("Lendo ${s.name} na Fábrica…")
            is RgpsReadingState.Failed -> CalcNote(s.message, Orvya.colors.statusDanger)
            else -> Unit
        }
    }
}

// MARK: - Partes comuns das telas

/** Texto de apoio dentro de uma seção do formulário. */
@Composable
internal fun CalcNote(text: String, color: Color = Orvya.colors.graphite, style: TextStyle = Orvya.type.footnote) {
    Text(text, style = style, color = color, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
}

/** Grupo que abre e fecha (o `DisclosureGroup` do iOS). */
@Composable
internal fun CalcDisclosure(
    title: String,
    expanded: Boolean? = null,
    onExpandedChange: ((Boolean) -> Unit)? = null,
    subtitle: String? = null,
    actions: List<MenuItem> = emptyList(),
    content: @Composable ColumnScope.() -> Unit,
) {
    var local by rememberSaveable { mutableStateOf(false) }
    val open = expanded ?: local
    fun toggle() {
        if (onExpandedChange != null) onExpandedChange(!open) else local = !open
    }
    net.orvya.core.ui.ListRow(onClick = { toggle() }, actions = actions, verticalPadding = 10.dp) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            if (subtitle != null) Text(subtitle, style = Orvya.type.caption, color = Orvya.colors.graphite)
        }
        Icon(sfIcon(if (open) "chevron.up" else "chevron.down"), contentDescription = if (open) "Recolher" else "Expandir", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(16.dp))
    }
    AnimatedVisibility(open) { Column(Modifier.fillMaxWidth().padding(start = 8.dp), content = content) }
    RowDivider()
}

/** Avisos do topo: integração indisponível, edição em outra sessão, fila, falha e erros de validação. */
@Composable
internal fun RgpsNoticesSection(model: RgpsEditorModel) {
    val i = model.integration
    val message = i?.message
    if (i != null && !i.active && message != null) EditorBanner(message, StatusTone.WARNING)
    if (model.remoteChanged) EditorBanner("O cálculo mudou em outra sessão. Reabra antes de salvar.", StatusTone.WARNING)
    val d = model.detail
    if (d != null && d.isRunning) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp).testTag("calculations.rgps.fila"),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ProgressSpinner()
            Spacer(Modifier.width(12.dp))
            Column {
                Text(d.statusLabel, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                Text(d.error?.message ?: "Pode sair desta tela: o resultado fica salvo aqui.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
            }
        }
        RowDivider()
    }
    val e = d?.error
    if (d != null && d.status == "FAILED" && e != null) EditorBanner("A Fábrica de Cálculos não concluiu o cálculo. ${e.message}", StatusTone.DANGER, "xmark.octagon")
    if (model.runner.error?.status == 422) CalcErrorsBanner(model.runner.error)
}

/** Descrição, processo e pessoa. */
@Composable
internal fun RgpsLinksSection(model: RgpsEditorModel, calcType: RgpsReadingType?, calcKeys: List<String>, editable: Boolean) {
    FormSection("Dados do cálculo", modifier = Modifier.calcDisabled(!editable)) {
        FormMultilineField("Descrição", model.description, { model.description = it.take(400) }, Modifier.testTag("calculations.rgps.descricao"), minLines = 1)
        EntityPicker("Processo", SuggestType.MATTER, model.matter, { model.matter = it }, placeholder = "Vincular processo")
        EntityPicker("Pessoa", SuggestType.CONTACT, model.contact, { model.contact = it }, placeholder = "Vincular pessoa")
        if (calcType != null) {
            RgpsReadingButton(calcType, "Abrir arquivo .calc", arrayOf("application/json", "application/octet-stream", "*/*"), disabled = !editable || model.integration?.active != true) { r ->
                model.applyCalcFile(r, calcKeys)
            }
        }
    }
}

/** Demonstrativos em PDF, permalinks da Fábrica e mensagens. */
@Composable
internal fun RgpsOutputsSection(model: RgpsEditorModel, previewer: FilePreviewer) {
    val d = model.detail ?: return
    if (d.status != "COMPUTED") return
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var saving by remember { mutableStateOf<String?>(null) }

    fun saveToDocuments(pdf: RgpsPdf) {
        val service = model.service ?: return
        saving = pdf.part
        scope.launch {
            try {
                service.rgpsSavePdf(d.id, pdf.part)
                toasts.success("${pdf.label} salvo em Documentos${if (d.matter != null) ", no processo vinculado" else ""}.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                toasts.error(e)
            } finally {
                saving = null
            }
        }
    }

    FormSection(
        "Demonstrativos",
        footer = d.computedAt?.let { "Calculado pela Fábrica de Cálculos em ${BR.dateTime(it, SaoPaulo)}. Ferramenta de apoio: o resultado não é oficial." },
    ) {
        if (d.pdfs.isEmpty()) CalcNote("Este cálculo não gera demonstrativo em PDF.", style = Orvya.type.body)
        d.pdfs.forEach { pdf ->
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("calculations.rgps.pdf.${pdf.part}"), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("${pdf.label}${pdf.pages?.let { " · $it ${if (it == 1) "página" else "páginas"}" } ?: ""}", style = Orvya.type.body, color = Orvya.colors.ink)
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconLink("arrow.down.doc", "Baixar") {
                        scope.launch { previewer.open { model.service!!.rgpsPdf(d.id, pdf.part, pdf.name) } }
                    }
                    if (saving == pdf.part) ProgressSpinner() else IconLink("folder.badge.plus", "Salvar em Documentos", enabled = saving == null) { saveToDocuments(pdf) }
                }
            }
            RowDivider()
        }
        d.permalinks.keys.sorted().forEach { part ->
            val url = d.permalinks[part] ?: return@forEach
            val what = when (part) {
                "rmi" -> "a RMI"
                "tempo" -> "o tempo"
                else -> "os atrasados"
            }
            FormRow(onClick = { openUrl(context, url) }) {
                Icon(sfIcon("arrow.up.right.square"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text("Reabrir $what na Fábrica de Cálculos", style = Orvya.type.body, color = Orvya.colors.brandPrimary)
            }
        }
        d.messages.take(20).forEach { CalcNote(it) }
    }
}

@Composable
internal fun IconLink(icon: String, title: String, enabled: Boolean = true, onClick: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(sfIcon(icon), contentDescription = null, tint = if (enabled) Orvya.colors.brandPrimary else Orvya.colors.graphite, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(4.dp))
        TextLinkButton(title, enabled = enabled, style = Orvya.type.subheadline, onClick = onClick)
    }
}

/**
 * Moldura dos editores RGPS (o `RgpsEditorChrome` do iOS): título, "Cancelar" com alterações pendentes, "Mais ações"
 * (Duplicar, Excluir), barra fixa com Salvar rascunho e o cálculo, e o acompanhamento da fila a cada 3 s.
 */
@Composable
internal fun RgpsEditorScaffold(
    model: RgpsEditorModel,
    title: String,
    previewer: FilePreviewer,
    runLabel: String = "Salvar e calcular",
    onDuplicated: (String) -> Unit,
    testTag: String,
    content: @Composable BoxScope.() -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val readOnly = session.me?.isReadOnly == true
    val editable = model.editable(readOnly)
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmLeave by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf<String?>(null) }
    // A barra de baixo aparece com o formulário na tela e para quem pode alterar o cálculo.
    val showsActions = session.me?.flag("rgpsCalculations") == true && (model.id == null || model.detail != null) && editable

    LaunchedEffect(model.detail?.status, model.pollTick) {
        if (!model.isRunning) return@LaunchedEffect
        delay(3000)
        model.poll(toasts)
    }

    HideTabBar(true)
    // Com alterações pendentes (ou salvando), a folha não fecha arrastando para baixo nem tocando fora.
    PreventSheetDismiss(locked = (model.dirty && editable) || model.runner.isRunning)
    BackHandler(enabled = model.dirty && editable) { confirmLeave = true }
    OrvyaScreen(
        title = title,
        modifier = Modifier.testTag(testTag),
        navigationIcon = if (model.dirty && editable) NavIcon.Close("Cancelar") { confirmLeave = true } else NavIcon.Auto,
        actions = {
            if (model.id != null) {
                val items = buildList {
                    if (!readOnly) add(MenuItem("Duplicar", icon = "plus.square.on.square") {
                        scope.launch { model.duplicate(toasts)?.let(onDuplicated) }
                    })
                    if (editable) add(MenuItem("Excluir", icon = "trash", destructive = true, enabled = !model.isRunning) { confirmDelete = true })
                }
                TopBarMenuButton("ellipsis", "Mais ações", items)
            }
        },
        bottomBar = if (showsActions) {
            {
                PillButton(
                    "Salvar rascunho", Modifier.weight(1f).testTag("calculations.salvar"), kind = PillKind.SECONDARY,
                    enabled = editable && !model.isRunning && !model.runner.isRunning, loading = saving == "draft",
                ) {
                    saving = "draft"
                    scope.launch {
                        model.saveDraft(toasts)
                        saving = null
                    }
                }
                PillButton(runLabel, Modifier.weight(1f).testTag("calculations.calcular"), enabled = model.canRun(readOnly), loading = saving == "run") {
                    saving = "run"
                    scope.launch {
                        model.saveAndRun(toasts)
                        saving = null
                    }
                }
            }
        } else null,
    ) {
        androidx.compose.foundation.layout.Box(Modifier.fillMaxSize().calcDisabled(model.runner.isRunning)) { content() }
        FilePreviewOverlay(previewer)
    }

    ConfirmDeleteDialog(confirmDelete, { confirmDelete = false }, "Excluir cálculo?", "A entrada, o resultado e os demonstrativos salvos serão excluídos.") {
        confirmDelete = false
        scope.launch { if (model.remove(toasts)) dismiss() }
    }
    OrvyaDialog(
        confirmLeave, { confirmLeave = false }, "Sair sem salvar?", "As alterações feitas nesta tela não foram salvas.",
        listOf(
            DialogButton("Sair sem salvar", DialogRole.DESTRUCTIVE) {
                confirmLeave = false
                model.discard()
                dismiss()
            },
            DialogButton("Continuar editando", DialogRole.CANCEL) { confirmLeave = false },
        ),
    )
}
