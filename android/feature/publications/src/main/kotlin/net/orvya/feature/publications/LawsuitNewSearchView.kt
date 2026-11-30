package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.SuggestSearchList
import net.orvya.feature.publications.data.LawsuitMonitorQuota
import net.orvya.feature.publications.data.LawsuitSearchCNJ
import net.orvya.feature.publications.data.LawsuitSearchCreateInput
import net.orvya.feature.publications.data.LawsuitSearchCreateResult
import net.orvya.feature.publications.data.LawsuitSearchGroup
import net.orvya.feature.publications.data.LawsuitSearchKind
import net.orvya.feature.publications.data.LawsuitSearchLimits
import net.orvya.feature.publications.data.LawsuitSearchService
import net.orvya.feature.publications.data.PublicationUF
import net.orvya.feature.publications.data.SearchCatalog
import net.orvya.feature.publications.data.SearchModality
import net.orvya.feature.publications.data.SearchModalityField
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.can
import net.orvya.kit.userMessage

/**
 * Busca de processos automática: um formulário por tipo (número CNJ, OAB, tribunal ou fonte do catálogo) e as vagas de
 * monitoramento. Os três formulários guardam o que foi digitado ao trocar de tipo; a busca continua no servidor.
 */
@Composable
internal fun LawsuitNewSearchView(initialKind: LawsuitSearchKind = LawsuitSearchKind.CNJ, onCreated: ((LawsuitSearchGroup) -> Unit)? = null) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { LawsuitSearchService(session.client) }

    var kind by remember { mutableStateOf(initialKind) }
    var quota by remember { mutableStateOf<LawsuitMonitorQuota?>(null) }
    var quotaError by remember { mutableStateOf<Throwable?>(null) }
    var catalog by remember { mutableStateOf<SearchCatalog?>(null) }
    var catalogError by remember { mutableStateOf<Throwable?>(null) }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    // CNJ
    var cnjText by remember { mutableStateOf("") }
    // OAB
    var oab by remember { mutableStateOf("") }
    var oabUf by remember { mutableStateOf("") }
    var courts by remember { mutableStateOf<List<SuggestOption>>(emptyList()) }
    var pickingCourt by remember { mutableStateOf(false) }
    // Fonte
    var group by remember { mutableStateOf("") }
    var modalityId by remember { mutableStateOf("") }
    var parameters by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var savedParameters by remember { mutableStateOf<Map<String, Map<String, String>>>(emptyMap()) }

    val allowed = session.me?.feature("lawsuitSearch") != false
    val canCreate = session.me?.isReadOnly != true && session.member?.can(OfficeAction.RECORDS_CREATE) == true
    val cnjList = LawsuitSearchCNJ.split(cnjText)
    val invalidCnj = cnjList.count { !LawsuitSearchCNJ.isValid(it) }
    val groups = catalog?.sourceGroups ?: emptyList()
    val options: List<SearchModality> = groups.firstOrNull { it.value == group }?.items ?: emptyList()
    val selected: SearchModality? = options.firstOrNull { it.id == modalityId }
    val oabModality = catalog?.oabModality

    fun error(field: String): String? = localErrors[field] ?: runner.message(field)

    suspend fun loadQuota() {
        try {
            quota = service.quota()
            quotaError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (quota == null) quotaError = e
        }
    }

    suspend fun loadCatalog() {
        try {
            catalog = service.catalog()
            catalogError = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            catalogError = e
        }
    }

    LaunchedEffect(Unit) {
        if (!allowed || !canCreate) return@LaunchedEffect
        loadQuota()
        loadCatalog()
        // Vagas atualizadas a cada 30 s enquanto a tela está aberta.
        while (isActive) {
            delay(30_000)
            loadQuota()
        }
    }

    fun chooseModality(id: String, within: List<SearchModality> = options) {
        if (modalityId.isNotEmpty()) savedParameters = savedParameters + (modalityId to parameters)
        modalityId = id
        localErrors = emptyMap()
        parameters = savedParameters[id] ?: (within.firstOrNull { it.id == id }?.initialParameters ?: emptyMap())
    }

    fun chooseGroup(value: String) {
        group = value
        localErrors = localErrors - "group"
        val items = groups.firstOrNull { it.value == value }?.items ?: emptyList()
        val available = items.filter { it.available }
        chooseModality(if (available.size == 1) available[0].id else "", items)
    }

    val submitDisabled = when (kind) {
        LawsuitSearchKind.CNJ -> false
        LawsuitSearchKind.OAB -> oabModality?.let { !it.available } ?: false
        LawsuitSearchKind.SOURCE -> selected?.let { !it.available } ?: false
    }

    /** Conferência local (como o esquema do web); o resto vem da API. */
    fun buildInput(): LawsuitSearchCreateInput? {
        val e = mutableMapOf<String, String>()
        val input: LawsuitSearchCreateInput = when (kind) {
            LawsuitSearchKind.CNJ -> {
                val list = cnjList
                if (list.isEmpty()) {
                    e["cnjNumbers"] = "Informe ao menos um número CNJ"
                } else if (list.size > LawsuitSearchLimits.MAX_CNJ_PER_SEARCH) {
                    e["cnjNumbers"] = "Máximo de ${LawsuitSearchLimits.MAX_CNJ_PER_SEARCH} números por busca"
                } else {
                    val bad = list.filter { !LawsuitSearchCNJ.isValid(it) }
                    if (bad.isNotEmpty()) e["cnjNumbers"] = "Número CNJ inválido: " + bad.take(3).joinToString(", ") { BR.cnj(it) } + if (bad.size > 3) "…" else ""
                }
                LawsuitSearchCreateInput.Cnj(list)
            }
            LawsuitSearchKind.OAB -> {
                if (!LawsuitSearchCNJ.isValidOab(oab)) e["oabNumber"] = "Informe o número da OAB (ex.: 123456 ou 123456A)."
                if (oabUf.isEmpty()) e["oabUf"] = "Selecione a UF"
                LawsuitSearchCreateInput.Oab(oab, oabUf, courts.map { it.id })
            }
            LawsuitSearchKind.SOURCE -> {
                val m = selected
                if (group.isEmpty()) {
                    e["group"] = "Selecione o tribunal ou a fonte"
                } else if (m != null) {
                    for (f in m.fields) f.validationMessage(parameters[f.name])?.let { e["parameters.${f.name}"] = it }
                } else {
                    e["modalityId"] = "Selecione a instância e o sistema"
                }
                LawsuitSearchCreateInput.Modality(modalityId, parameters.mapValues { it.value.trim() })
            }
        }
        localErrors = e
        return if (e.isEmpty()) input else null
    }

    suspend fun submit() {
        val input = buildInput()
        if (input == null) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        var created: LawsuitSearchCreateResult? = null
        val ok = runner.run { key -> created = service.create(input, key) }
        val result = created
        if (!ok || result == null) {
            runner.error?.let { toasts.error(it) }
            return
        }
        toasts.success("${PubText.count(result.items.size, "busca iniciada", "buscas iniciadas")}. Acompanhe no Monitor de buscas.")
        result.credits?.let { quota = it }
        when (kind) {
            LawsuitSearchKind.CNJ -> cnjText = ""
            LawsuitSearchKind.OAB -> {
                oab = ""
                courts = emptyList()
            }
            LawsuitSearchKind.SOURCE -> parameters = selected?.initialParameters ?: emptyMap()
        }
        onCreated?.invoke(result.resultsGroup)
        dismiss()
    }

    @Composable
    fun Error(field: String) = FieldErrorText(error(field), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))

    val showForm = allowed && canCreate
    OrvyaScreen(
        title = "Buscar processos",
        // "Buscar processos" fixo embaixo (só com o formulário: sem acesso ou sem permissão, a tela não tem a ação).
        bottomBar = if (showForm) ({
            BottomAction("Buscar processos", enabled = !submitDisabled, loading = runner.isRunning, testTag = "lawsuit.nova.buscar") { scope.launch { submit() } }
        }) else null,
    ) {
        when {
            !allowed -> PubLockedView("Busca automática indisponível", "A busca automática de processos está desativada para o seu escritório.")
            !canCreate -> PubLockedView(
                "Sem permissão para iniciar buscas",
                if (session.me?.isReadOnly == true) "O escritório está em modo somente leitura." else "Você ainda pode acompanhar os resultados.",
            )
            else -> OrvyaForm(Modifier.testTag("lawsuit.nova.formulario"), enabled = !runner.isRunning) {
                FormSection {
                    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        SegmentedControl(
                            LawsuitSearchKind.entries.map { ChoiceOption(it, shortLabel(it)) },
                            kind,
                            { kind = it },
                            Modifier.testTag("lawsuit.nova.tipo"),
                        )
                        Text(kind.description, style = Orvya.type.footnote, color = Orvya.colors.graphite)
                    }
                    RowDivider()
                }
                when (kind) {
                    LawsuitSearchKind.CNJ -> FormSection(
                        "Número do processo CNJ",
                        footer = "Até ${LawsuitSearchLimits.MAX_CNJ_PER_SEARCH} números, um por linha ou separados por vírgula.",
                    ) {
                        OrvyaTextInput(
                            cnjText,
                            {
                                cnjText = it
                                localErrors = localErrors - "cnjNumbers"
                            },
                            "0000000-00.0000.0.00.0000, 0000000-00.0000.0.00.0000",
                            Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("lawsuit.nova.cnj"),
                            singleLine = false,
                            minLines = 3,
                            maxLines = 8,
                            keyboardType = KeyboardType.Ascii,
                            capitalization = KeyboardCapitalization.None,
                            autoCorrect = false,
                        )
                        RowDivider()
                        if (cnjList.isNotEmpty()) {
                            PubNoteRow(
                                "${cnjList.size} de ${LawsuitSearchLimits.MAX_CNJ_PER_SEARCH} números" +
                                    if (invalidCnj > 0) " · ${PubText.count(invalidCnj, "inválido", "inválidos")}" else "",
                                color = if (invalidCnj > 0) Orvya.colors.statusDanger else Orvya.colors.graphite,
                            )
                        }
                        Error("cnjNumbers")
                    }
                    LawsuitSearchKind.OAB -> {
                        val m = oabModality
                        if (m != null && m.isDisabled) {
                            FormSection { LawsuitNotice(m.availability?.message ?: "Esta forma de busca está desativada no momento.") }
                        }
                        FormSection("Inscrição OAB") {
                            FormTextField(
                                "123456 ou 123456A",
                                oab,
                                {
                                    oab = it.uppercase()
                                    localErrors = localErrors - "oabNumber"
                                },
                                Modifier.testTag("lawsuit.nova.oab"),
                                capitalization = KeyboardCapitalization.Characters,
                            )
                            Error("oabNumber")
                            FormPicker(
                                "Seccional (UF)",
                                listOf(ChoiceOption("", "Selecione")) + PublicationUF.all.map { ChoiceOption(it, it) },
                                oabUf,
                                {
                                    oabUf = it
                                    localErrors = localErrors - "oabUf"
                                },
                                Modifier.testTag("lawsuit.nova.uf"),
                            )
                            Error("oabUf")
                        }
                        FormSection("Tribunais", footer = if (courts.size > 1) "Uma busca por tribunal (até ${LawsuitSearchLimits.MAX_COURTS_PER_OAB_SEARCH})." else null) {
                            if (courts.isEmpty()) {
                                FormRow { Text("Todos os tribunais", style = Orvya.type.body, color = Orvya.colors.graphite) }
                            }
                            courts.forEach { c ->
                                // No iPhone, deslizar remove; aqui, o toque longo abre a ação.
                                ListRow(actions = listOf(MenuItem("Remover", icon = OrvyaIcon.delete, destructive = true) { courts = courts.filterNot { it.id == c.id } })) {
                                    Column(Modifier.weight(1f)) {
                                        Text(c.label, style = Orvya.type.body, color = Orvya.colors.ink)
                                        c.sublabel?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
                                    }
                                }
                                RowDivider()
                            }
                            // Campo cinza de adicionar, sem o texto azul de link.
                            AddFieldButton(
                                "Adicionar tribunal",
                                icon = "plus",
                                modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                                enabled = courts.size < LawsuitSearchLimits.MAX_COURTS_PER_OAB_SEARCH,
                            ) { pickingCourt = true }
                            Error("courtIds")
                        }
                    }
                    LawsuitSearchKind.SOURCE -> {
                        val cErr = catalogError
                        when {
                            cErr != null && catalog == null -> FormSection {
                                FormRow { Text("Não foi possível carregar as fontes de busca.", style = Orvya.type.subheadline, color = Orvya.colors.ink) }
                                PubNoteRow(cErr.userMessage)
                                FormButton("Tentar novamente") { scope.launch { loadCatalog() } }
                            }
                            catalog == null -> FormSection {
                                FormRow {
                                    ProgressSpinner()
                                    Spacer(Modifier.width(10.dp))
                                    Text("Carregando as fontes…", style = Orvya.type.body, color = Orvya.colors.graphite)
                                }
                            }
                            else -> {
                                FormSection {
                                    FormPicker(
                                        "Tribunal ou fonte",
                                        listOf(ChoiceOption("", "Selecione")) + groups.map { ChoiceOption(it.value, it.label) },
                                        group,
                                        { chooseGroup(it) },
                                        Modifier.testTag("lawsuit.nova.fonte"),
                                    )
                                    Error("group")
                                    FormPicker(
                                        "Instância e sistema",
                                        listOf(ChoiceOption("", if (group.isEmpty()) "Escolha antes o tribunal ou a fonte" else "Selecione")) +
                                            options.map { ChoiceOption(it.id, if (it.available) it.label else "${it.label} (desativada)") },
                                        modalityId,
                                        { chooseModality(it) },
                                        Modifier.testTag("lawsuit.nova.modalidade"),
                                        enabled = group.isNotEmpty(),
                                    )
                                    Error("modalityId")
                                }
                                if (selected != null) {
                                    if (selected.isDisabled) {
                                        FormSection { LawsuitNotice(selected.availability?.message ?: "Esta forma de busca está desativada no momento.") }
                                    }
                                    val warnings = selected.notices.filter { it.tone == "warning" }
                                    val infos = selected.notices.filter { it.tone != "warning" }
                                    if (warnings.isNotEmpty() || infos.isNotEmpty()) {
                                        FormSection {
                                            warnings.forEach { n -> LawsuitNotice(n.text) }
                                            if (infos.isNotEmpty()) {
                                                var open by remember(selected.id) { mutableStateOf(false) }
                                                PubDisclosure("Como esta fonte funciona", open, { open = !open }) {
                                                    infos.forEach { n -> Text(n.text, style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                                                }
                                            }
                                        }
                                    }
                                    FormSection("Dados da busca") {
                                        selected.fields.forEach { field ->
                                            ModalityFieldView(
                                                field,
                                                parameters[field.name] ?: "",
                                                { value ->
                                                    parameters = parameters + (field.name to if (field.uppercase == true) value.uppercase() else value)
                                                    localErrors = localErrors - "parameters.${field.name}"
                                                },
                                                error("parameters.${field.name}"),
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                QuotaSection(quota, quotaError) { scope.launch { loadQuota() } }
            }
        }
    }

    OrvyaSheet(visible = pickingCourt, onDismiss = { pickingCourt = false }) {
        SuggestSearchList(SuggestType.COURT, "Tribunal") { option ->
            if (courts.none { it.id == option.id }) courts = courts + option
            localErrors = localErrors - "courtIds"
            pickingCourt = false
        }
    }
}

private fun shortLabel(k: LawsuitSearchKind): String = when (k) {
    LawsuitSearchKind.CNJ -> "Número CNJ"
    LawsuitSearchKind.OAB -> "OAB"
    LawsuitSearchKind.SOURCE -> "Tribunal"
}

@Composable
private fun ModalityFieldView(field: SearchModalityField, value: String, onChange: (String) -> Unit, error: String?) {
    val label = field.label + if (field.required) " *" else ""
    if (field.type == "select") {
        val options = buildList {
            if (field.defaultValue == null) add(ChoiceOption("", "Selecione"))
            (field.options ?: emptyList()).forEach { add(ChoiceOption(it.value, it.label)) }
        }
        FormPicker(label, options, value, onChange, divider = field.hint == null && error == null)
    } else {
        Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(label, style = Orvya.type.footnote, color = Orvya.colors.graphite)
            OrvyaTextInput(
                value,
                onChange,
                if (field.type == "cnj") "0000000-00.0000.0.00.0000" else (field.placeholder ?: field.label),
                Modifier.fillMaxWidth(),
                keyboardType = if (field.type == "cnj" || field.inputMode == "numeric") KeyboardType.Ascii else KeyboardType.Text,
                capitalization = if (field.uppercase == true) KeyboardCapitalization.Characters else KeyboardCapitalization.None,
                autoCorrect = false,
            )
        }
    }
    val hint = field.hint
    if (hint != null || (field.type == "cnj" && field.acceptsMessage != null) || error != null) {
        Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (hint != null) Text(hint, style = Orvya.type.caption, color = Orvya.colors.graphite)
            if (field.type == "cnj") field.acceptsMessage?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
            FieldErrorText(error)
        }
    }
    if (field.type != "select" || field.hint != null || error != null) RowDivider()
}

@Composable
private fun QuotaSection(quota: LawsuitMonitorQuota?, quotaError: Throwable?, onRetry: () -> Unit) {
    FormSection("Vagas de monitoramento", modifier = Modifier.testTag("lawsuit.vagas")) {
        when {
            quota != null -> {
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        if (quota.remainingCount == 1) "1 vaga livre" else "${BR.integer(quota.remainingCount)} vagas livres",
                        style = Orvya.type.headline,
                        color = Orvya.colors.brandPrimary,
                    )
                    PubProgressBar(
                        quota.usage,
                        if (quota.remainingCount == 0) StatusTone.WARNING.color() else Orvya.colors.brandPrimary,
                        Modifier.testTag("lawsuit.vagas.uso"),
                    )
                    Text(
                        "${BR.integer(quota.activeCount)} de ${BR.integer(quota.limitCount)} processos monitorados" +
                            (if (quota.suspendedCount > 0) "; ${BR.integer(quota.suspendedCount)} suspensos" else "") +
                            ". Pesquisar não consome vagas.",
                        style = Orvya.type.footnote,
                        color = Orvya.colors.graphite,
                    )
                    if (quota.isDemo) {
                        Text("Ambiente de demonstração: os resultados são fictícios.", style = Orvya.type.footnote, color = Orvya.colors.graphite)
                    }
                }
                RowDivider()
            }
            quotaError != null -> {
                PubNoteRow(quotaError.userMessage, color = Orvya.colors.statusDanger)
                FormButton("Tentar novamente") { onRetry() }
            }
            else -> FormRow { ProgressSpinner() }
        }
    }
}
