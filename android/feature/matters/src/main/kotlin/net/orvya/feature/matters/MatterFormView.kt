package net.orvya.feature.matters

import androidx.compose.foundation.layout.Box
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
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.MenuIconButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.OrvyaSwitch
import net.orvya.core.ui.SegmentedControl
import net.orvya.feature.matters.data.MatterCNJ
import net.orvya.feature.matters.data.MatterDetail
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterInput
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MatterPartyInput
import net.orvya.feature.matters.data.MatterPoles
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.feature.matters.data.MattersService
import net.orvya.kit.ApiError
import net.orvya.kit.LookupService
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank

/** Contexto do cadastro: tipo, cliente do contato, atendimento a transformar ou número CNJ já conhecido. */
internal data class MatterFormPrefill(
    val type: String = "LAWSUIT",
    val clientId: String? = null,
    val fromConsultationId: String? = null,
    val cnj: String? = null,
)

internal sealed class MatterFormMode {
    data class Create(val prefill: MatterFormPrefill) : MatterFormMode()
    data class Edit(val matter: MatterDetail, val group: MatterEditGroup) : MatterFormMode()
}

/** Cadastro completo (`/app/matters/new`) e edição por grupo (gaveta do detalhe), com o PUT sempre completo e `If-Match`. */
@Composable
internal fun MatterFormView(mode: MatterFormMode, onSaved: (MatterDetail) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()

    val editMatter = (mode as? MatterFormMode.Edit)?.matter
    val group: MatterEditGroup? = (mode as? MatterFormMode.Edit)?.group
    val isEditing = group != null

    var input by remember {
        mutableStateOf(
            when (mode) {
                is MatterFormMode.Create -> MatterInput(type = mode.prefill.type, parties = MatterPoles.withEmptyPoles(emptyList()), fromConsultationId = mode.prefill.fromConsultationId)
                is MatterFormMode.Edit -> MatterInput.from(mode.matter).let { it.copy(parties = MatterPoles.withEmptyPoles(it.parties)) }
            },
        )
    }
    var current by remember { mutableStateOf(editMatter) }
    var court by remember { mutableStateOf(editMatter?.court?.let { SuggestOption(id = it.id, label = it.code, sublabel = it.name) }) }
    var team by remember { mutableStateOf(editMatter?.team?.let { SuggestOption(id = it.id, label = it.name) }) }
    var responsible by remember {
        mutableStateOf(
            editMatter?.let { m ->
                m.responsibleTeam?.let { t -> SuggestOption(id = t.id, label = t.name, sublabel = "Equipe", kind = "TEAM") }
                    ?: m.responsibleId?.let { r -> SuggestOption(id = r, label = m.responsibleName ?: "Responsável", kind = "USER") }
            },
        )
    }
    var actionType by remember { mutableStateOf(editMatter?.actionType?.let { SuggestOption(id = it, label = it) }) }
    var cnjText by remember {
        mutableStateOf(
            when (mode) {
                is MatterFormMode.Create -> mode.prefill.cnj?.let { if (MatterCNJ.isValid(it)) MatterCNJ.mask(it) else "" } ?: ""
                is MatterFormMode.Edit -> mode.matter.cnjNumber?.let { MatterCNJ.mask(it) } ?: ""
            },
        )
    }
    var claimText by remember { mutableStateOf(matterMoneyText(editMatter?.claimValue)) }
    var convictionText by remember { mutableStateOf(matterMoneyText(editMatter?.convictionValue)) }
    var urlText by remember { mutableStateOf(editMatter?.tribunalUrl ?: "") }
    var divisionText by remember { mutableStateOf(editMatter?.courtText ?: "") }
    var localErrors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var lookingUp by remember { mutableStateOf(false) }
    var askCase by remember { mutableStateOf(false) }

    val isCase = input.type == "CASE"
    fun shows(g: MatterEditGroup) = group == null || group == g
    val title = if (group != null) "Editar ${group.title(isCase).lowercase()}" else "Adicionar processo"

    fun err(path: String): String? = localErrors[path] ?: runner.fieldMessage(path)

    fun party(key: String) = input.parties.firstOrNull { it.key == key }
    fun update(key: String, change: (MatterPartyInput) -> MatterPartyInput) {
        input = input.copy(parties = input.parties.map { if (it.key == key) change(it) else it })
    }

    /** Índice da linha no corpo enviado (linhas vazias ficam fora), para casar os erros do servidor. */
    fun serverIndex(key: String): Int = input.parties.filter { !it.isBlank }.indexOfFirst { it.key == key }

    fun addParty(pole: String) {
        // Nova linha com a qualificação já usada no polo (vários autores, vários réus).
        val model = input.parties.firstOrNull { it.pole == pole && it.hasRole }
        input = input.copy(
            parties = input.parties + MatterPartyInput(
                roleId = model?.roleId, roleName = model?.roleName, roleLabel = model?.roleLabel, roleOppositeId = model?.roleOppositeId, pole = pole,
            ),
        )
    }

    fun contactOption(p: MatterPartyInput): SuggestOption? {
        p.contactId?.let { return SuggestOption(id = it, label = p.displayName) }
        p.contactName.nilIfBlank?.let { return SuggestOption(id = "new:$it", label = it) }
        return null
    }

    fun roleOption(p: MatterPartyInput): SuggestOption? {
        p.roleId?.let { return SuggestOption(id = it, label = p.displayRole) }
        p.roleName.nilIfBlank?.let { return SuggestOption(id = "new:$it", label = it) }
        return null
    }

    fun setContact(key: String, option: SuggestOption?) = update(key) { p ->
        when {
            option == null -> p.copy(contactId = null, contactName = null, contactLabel = null)
            option.id.startsWith("new:") -> p.copy(contactId = null, contactName = option.label, contactLabel = option.label)
            else -> p.copy(contactId = option.id, contactName = null, contactLabel = option.label)
        }
    }

    /** As linhas do polo oposto ainda sem qualificação recebem a oposta (Autor → Réu). */
    suspend fun fillOpposite(key: String, role: SuggestOption) {
        val pole = party(key)?.pole ?: return
        if (pole == "THIRD") return
        val target = MatterPoles.oppositeRole(role.label)
        if (target == null && role.oppositeId == null) return
        val pool = runCatching { LookupService(session.client).suggest(SuggestType.STAKEHOLDER_ROLE, target ?: "", 50) }.getOrDefault(emptyList())
        val opposite = role.oppositeId?.let { oid -> pool.firstOrNull { it.id == oid } } ?: target?.let { t -> pool.firstOrNull { it.label == t } } ?: return
        input = input.copy(
            parties = input.parties.map { p ->
                if (p.pole != pole && p.pole != "THIRD" && !p.hasRole) p.copy(roleId = opposite.id, roleLabel = opposite.label, roleOppositeId = opposite.oppositeId) else p
            },
        )
    }

    fun setRole(key: String, option: SuggestOption?) {
        update(key) { p ->
            when {
                option == null -> p.copy(roleId = null, roleName = null, roleLabel = null, roleOppositeId = null)
                option.id.startsWith("new:") -> p.copy(roleId = null, roleName = option.label, roleLabel = option.label, roleOppositeId = null)
                else -> p.copy(roleId = option.id, roleName = null, roleLabel = option.label, roleOppositeId = option.oppositeId)
            }
        }
        if (option != null && !option.id.startsWith("new:")) scope.launch { fillOpposite(key, option) }
    }

    // Pré-preenchimento (responsável, atendimento a transformar, cliente do contato).
    LaunchedEffect(Unit) {
        val p = (mode as? MatterFormMode.Create)?.prefill ?: return@LaunchedEffect
        val me = session.me ?: return@LaunchedEffect
        if (responsible == null) responsible = SuggestOption(id = me.user.id, label = me.user.name, kind = "USER")
        val linked = MattersLinkedService(session.client)
        val consultation = p.fromConsultationId
        if (consultation != null) {
            try {
                val pre = linked.convertConsultation(consultation, input.type)
                pre.responsibleId?.let { r -> responsible = SuggestOption(id = r, label = if (r == me.user.id) me.user.name else "Responsável", kind = "USER") }
                input = input.copy(
                    notes = pre.notes,
                    fromConsultationId = consultation,
                    parties = MatterPoles.withEmptyPoles(
                        pre.clients.mapIndexed { i, c -> MatterPartyInput(contactId = c.id, contactLabel = c.name, pole = "ACTIVE", isClient = true, isMainClient = i == 0) },
                    ),
                )
            } catch (e: ApiError.Cancelled) {
            } catch (e: ApiError) {
                toasts.error(e)
            }
        } else if (p.clientId != null) {
            runCatching { linked.contact(p.clientId) }.getOrNull()?.let { contact ->
                input = input.copy(
                    parties = MatterPoles.withEmptyPoles(listOf(MatterPartyInput(contactId = contact.id, contactLabel = contact.name, pole = "ACTIVE", isClient = true, isMainClient = true))),
                )
            }
        }
    }

    fun lookup() {
        val digits = MatterCNJ.digits(cnjText)
        if (!MatterCNJ.isValid(digits)) {
            localErrors = localErrors + ("cnjNumber" to "Informe um número CNJ válido para buscar os dados.")
            return
        }
        localErrors = localErrors - "cnjNumber"
        lookingUp = true
        scope.launch {
            try {
                val r = MattersService(session.client).lookup(digits, court?.id)
                var b = input
                r.instance?.let { b = b.copy(instance = it) }
                r.courtDivision?.let { if (divisionText.isEmpty()) divisionText = it }
                r.actionType?.let { if (actionType == null) actionType = SuggestOption(id = it, label = it) }
                r.subject?.let { if (b.subject.nilIfBlank == null) b = b.copy(subject = it) }
                r.claimValue?.let { if (claimText.isEmpty()) claimText = matterMoneyText(it) }
                r.distributedAt?.let { if (b.distributedAt == null) b = b.copy(distributedAt = it) }
                r.court?.let { c -> if (court == null) court = SuggestOption(id = c.id, label = c.code, sublabel = c.name) }
                if (r.parties.isNotEmpty()) b = b.copy(parties = r.mergedParties(b.parties))
                input = b
                toasts.success("Os dados encontrados foram preenchidos. Revise os campos antes de salvar.")
            } catch (e: ApiError.Cancelled) {
            } catch (e: ApiError) {
                val message = e.fieldMessages["cnjNumber"] ?: e.fieldMessages["courtId"]
                if (message != null) localErrors = localErrors + ("cnjNumber" to message) else toasts.error(e.userMessage)
            } finally {
                lookingUp = false
            }
        }
    }

    /** Campos do formulário no corpo do processo. */
    fun edited(): MatterInput {
        val isTeam = responsible?.kind == "TEAM"
        return input.copy(
            cnjNumber = MatterCNJ.digits(cnjText).nilIfBlank,
            courtId = court?.id,
            courtDivision = divisionText.nilIfBlank,
            actionType = actionType?.label,
            tribunalUrl = urlText.nilIfBlank,
            claimValue = matterMoneyApi(claimText),
            convictionValue = matterMoneyApi(convictionText),
            responsibleId = if (isTeam) null else responsible?.id,
            responsibleTeamId = if (isTeam) responsible?.id else null,
            teamId = team?.id,
        )
    }

    fun validate(b: MatterInput): Map<String, String> {
        val errs = mutableMapOf<String, String>()
        if (shows(MatterEditGroup.PARTIES)) {
            val rows = b.parties.filter { !it.isBlank }
            var clients = 0
            rows.forEachIndexed { i, p ->
                if (p.isClient) {
                    clients += 1
                    if (!p.hasContact) errs["parties[$i].contactId"] = "Informe o cliente"
                    if (!p.hasRole) errs["parties[$i].roleId"] = "Informe a qualificação"
                } else if (!p.hasContact && p.hasRole) {
                    errs["parties[$i].contactId"] = "Informe o nome do envolvido"
                }
            }
            if (clients == 0) errs["parties"] = "Informe ao menos um cliente"
        }
        if (shows(MatterEditGroup.ACCESS)) {
            if (b.responsibleId == null && b.responsibleTeamId == null) errs["responsibleId"] = "Selecione o responsável"
            if (b.visibility == "TEAM" && b.teamId == null) errs["teamId"] = "Selecione a equipe"
        }
        if (shows(MatterEditGroup.PROCESS) && b.type == "LAWSUIT") {
            b.cnjNumber?.let { if (!MatterCNJ.isValid(it)) errs["cnjNumber"] = "Número CNJ inválido" }
            b.tribunalUrl?.let { url ->
                val lower = url.lowercase()
                if (!(lower.startsWith("http://") || lower.startsWith("https://")) || url.contains(" ")) errs["tribunalUrl"] = "Link inválido"
            }
        }
        return errs
    }

    fun save() {
        val e = edited()
        localErrors = validate(e)
        if (localErrors.isNotEmpty()) return
        val svc = MattersService(session.client)
        scope.launch {
            var saved: MatterDetail? = null
            var conflict = false
            val ok = runner.run {
                when (mode) {
                    is MatterFormMode.Create -> saved = svc.create(e)
                    is MatterFormMode.Edit -> {
                        val base = current ?: return@run
                        try {
                            saved = svc.update(base.id, mode.group.merge(base, e), base.version)
                        } catch (err: ApiError) {
                            if (err.code == "VERSION_CONFLICT") conflict = true
                            throw err
                        }
                    }
                }
            }
            val base = current
            if (conflict && base != null) {
                // Relê o processo: a próxima gravação mescla sobre a versão atual, sem perder o que foi digitado.
                runCatching { svc.get(base.id) }.getOrNull()?.let { current = it }
                runner.error = null
                toasts.error(MATTER_VERSION_CONFLICT_MESSAGE)
                return@launch
            }
            val result = saved
            if (!ok || result == null) return@launch
            toasts.success(if (isEditing) "As alterações foram salvas." else "O processo foi adicionado.")
            onSaved(result)
            dismiss()
        }
    }

    OrvyaScreen(
        title = title,
        bottomBar = {
            // Fixo embaixo, sempre à mão; bloqueado enquanto a busca no tribunal preenche os campos.
            BottomAction(if (isEditing) "Salvar" else "Adicionar processo", enabled = !lookingUp, loading = runner.isRunning, testTag = "matters.salvar") { save() }
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            MatterFormError(runner)
            if (localErrors.isNotEmpty() || runner.error?.fieldMessages?.isNotEmpty() == true) {
                MatterNote(ApiError.VALIDATION_MESSAGE, Orvya.colors.statusDanger)
            }

            if (shows(MatterEditGroup.PROCESS)) {
                FormSection(if (!isEditing) "Dados do processo" else null) {
                    FormRow {
                        SegmentedControl(
                            MatterLabels.types.map { ChoiceOption(it.first, it.second) },
                            input.type,
                            { value -> if (isEditing && value == "CASE" && input.type != "CASE") askCase = true else input = input.copy(type = value) },
                            Modifier.weight(1f).testTag("matters.form.tipo"),
                        )
                    }
                    if (!isCase) {
                        MatterCnjField(cnjText, { cnjText = it }, Modifier.testTag("matters.form.cnj"))
                        MatterFieldError(err("cnjNumber"))
                        if (!isEditing && session.me?.feature("lawsuitSearch") == true && !session.matterReadOnly) {
                            FormButton(
                                if (lookingUp) "Buscando…" else "Buscar dados no tribunal",
                                Modifier.testTag("matters.form.buscar"),
                                icon = "magnifyingglass",
                                enabled = !lookingUp && cnjText.isNotEmpty(),
                                loading = lookingUp,
                            ) { lookup() }
                        }
                        FormPicker(
                            "Instância",
                            MatterLabels.instances.map { ChoiceOption(it.first, it.second) },
                            input.instance ?: "FIRST",
                            { input = input.copy(instance = it) },
                        )
                        MatterOptionalDateField("Distribuído em", input.distributedAt, { input = input.copy(distributedAt = it) }, session.matterToday())
                        MatterSuggestField("Tribunal", SuggestType.COURT, court, { court = it }, placeholder = "Selecione o tribunal")
                        MatterFieldError(err("courtId"))
                        FormMultilineField(
                            "Juízo (ex.: 5ª Vara Cível de Cascavel/PR)", divisionText, { divisionText = it },
                            Modifier.testTag("matters.form.juizo"), minLines = 1,
                        )
                        MatterSuggestField("Classe", SuggestType.ACTION_TYPE, actionType, { actionType = it }, creatable = true, placeholder = "Classe processual")
                        FormTextField(
                            "Link no tribunal (https://)", urlText, { urlText = it },
                            keyboardType = KeyboardType.Uri, capitalization = KeyboardCapitalization.None,
                        )
                        MatterFieldError(err("tribunalUrl"))
                        if (group == null) {
                            MatterMoneyField("Valor da causa", claimText, { claimText = it }, testTag = "matters.form.valorCausa")
                            MatterFieldError(err("claimValue"))
                            MatterMoneyField("Valor da condenação", convictionText, { convictionText = it })
                            MatterFieldError(err("convictionValue"))
                        }
                    }
                }
            }

            if (group == MatterEditGroup.VALUES && !isCase) {
                FormSection {
                    MatterMoneyField("Valor da causa", claimText, { claimText = it }, testTag = "matters.form.valorCausa")
                    MatterFieldError(err("claimValue"))
                    MatterMoneyField("Valor da condenação", convictionText, { convictionText = it })
                    MatterFieldError(err("convictionValue"))
                }
            }

            if (shows(MatterEditGroup.PARTIES)) {
                err("parties")?.let { message -> FormSection { MatterFieldError(message) } }
                listOf("ACTIVE", "PASSIVE", "THIRD").forEach { pole ->
                    val rows = input.parties.filter { it.pole == pole }
                    if (pole != "THIRD" || rows.isNotEmpty()) {
                        FormSection(
                            header = MatterLabels.poles.firstOrNull { it.first == pole }?.second ?: pole,
                            footer = if (pole == "PASSIVE" && (group == null || group == MatterEditGroup.PARTIES)) {
                                "O título do processo é formado pelas partes: ${input.generatedTitle}."
                            } else null,
                        ) {
                            rows.forEach { p ->
                                val index = serverIndex(p.key)
                                MatterPartyEditor(
                                    contact = contactOption(p),
                                    onContact = { setContact(p.key, it) },
                                    role = roleOption(p),
                                    onRole = { setRole(p.key, it) },
                                    isClient = p.isClient,
                                    onClient = { on -> update(p.key) { it.copy(isClient = on, isMainClient = if (on) it.isMainClient else false) } },
                                    pole = pole,
                                    contactError = err("parties[$index].contactId"),
                                    roleError = err("parties[$index].roleId"),
                                    canRemove = pole == "THIRD" || rows.size > 1,
                                    onMove = { update(p.key) { it.copy(pole = if (pole == "ACTIVE") "PASSIVE" else "ACTIVE") } },
                                    onRemove = { input = input.copy(parties = input.parties.filterNot { it.key == p.key }) },
                                )
                            }
                            if (pole != "THIRD") {
                                Box(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                                    AddFieldButton(
                                        if (pole == "ACTIVE") "Adicionar ao polo ativo" else "Adicionar ao polo passivo",
                                        icon = "plus",
                                        modifier = Modifier.testTag("matters.form.parte.${pole.lowercase()}"),
                                    ) { addParty(pole) }
                                }
                            }
                        }
                    }
                }
            }

            if (shows(MatterEditGroup.NOTES)) {
                FormSection(if (group == null) (if (isCase) "Descrição e observações" else "Assunto e observações") else null) {
                    FormMultilineField(
                        if (isCase) "Descreva o processo extrajudicial" else "Assunto do processo", input.subject ?: "", { input = input.copy(subject = it) },
                        Modifier.testTag("matters.form.assunto"), minLines = 2,
                    )
                    FormMultilineField("Observações", input.notes ?: "", { input = input.copy(notes = it) }, Modifier.testTag("matters.form.observacoes"), minLines = 2)
                }
            }

            if (shows(MatterEditGroup.ACCESS)) {
                FormSection(if (group == null) "Responsável e acesso" else null) {
                    MatterSuggestField("Responsável", SuggestType.RESPONSIBLE, responsible, { responsible = it }, placeholder = "Usuário ou equipe", testTag = "matters.form.responsavel")
                    MatterFieldError(err("responsibleId"))
                    FormPicker("Acesso", MatterLabels.visibilities.map { ChoiceOption(it.first, it.second) }, input.visibility, { input = input.copy(visibility = it) })
                    if (input.visibility == "TEAM") {
                        MatterSuggestField("Equipe", SuggestType.TEAM, team, { team = it }, placeholder = "Selecione a equipe")
                        MatterFieldError(err("teamId"))
                    }
                    FormToggle("Processo em segredo de justiça", input.judicialSecrecy, { input = input.copy(judicialSecrecy = it) })
                    if (input.judicialSecrecy && net.orvya.core.captain.CaptainAccess.visible) {
                        MatterNote("O Captain não lê processos em segredo de justiça.")
                    }
                }
            }
        }
    }

    OrvyaDialog(
        visible = askCase,
        onDismiss = { askCase = false },
        title = "Alterar para extrajudicial?",
        message = "Ao salvar, o número CNJ, o link no tribunal, a distribuição e os valores judiciais serão removidos. As partes, atividades e documentos serão mantidos.",
        buttons = listOf(
            DialogButton("Alterar tipo") { input = input.copy(type = "CASE") },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Linha de parte: contato (ou nome novo), qualificação (ou nova), cliente, mover de polo e remover. */
@Composable
private fun MatterPartyEditor(
    contact: SuggestOption?,
    onContact: (SuggestOption?) -> Unit,
    role: SuggestOption?,
    onRole: (SuggestOption?) -> Unit,
    isClient: Boolean,
    onClient: (Boolean) -> Unit,
    pole: String,
    contactError: String?,
    roleError: String?,
    canRemove: Boolean,
    onMove: () -> Unit,
    onRemove: () -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        MatterSuggestField("Parte", SuggestType.CONTACT, contact, onContact, creatable = true, placeholder = "Nome da parte", testTag = "matters.form.parte.nome")
        MatterFieldError(contactError)
        MatterSuggestField(
            "Qualificação", SuggestType.STAKEHOLDER_ROLE, role, onRole, creatable = true, placeholder = "Qualificação",
            testTag = "matters.form.parte.qualificacao",
        )
        MatterFieldError(roleError)
        val items = buildList {
            add(
                MenuItem(
                    if (pole == "ACTIVE") "Mover para o polo passivo" else "Mover para o polo ativo",
                    icon = "arrow.left.arrow.right",
                    onClick = onMove,
                ),
            )
            if (canRemove) add(MenuItem("Remover parte", icon = OrvyaIcon.delete, destructive = true, onClick = onRemove))
        }
        FormRow(verticalPadding = 4.dp, onClick = { onClient(!isClient) }) {
            Text("Cliente", style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
            OrvyaSwitch(isClient, { onClient(it) }, Modifier.testTag("matters.form.parte.cliente"))
            Spacer(Modifier.width(4.dp))
            MenuIconButton(OrvyaIcon.more, "Mais ações da parte", items)
        }
    }
}
