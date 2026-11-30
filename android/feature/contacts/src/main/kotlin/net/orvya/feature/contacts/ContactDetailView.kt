package net.orvya.feature.contacts

import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.math.BigDecimal
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.FilePreviewer
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ConfirmDeleteDialog
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SectionHeader
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactDocumentRow
import net.orvya.feature.contacts.data.ContactLabels
import net.orvya.feature.contacts.data.ContactNotification
import net.orvya.feature.contacts.data.ContactSummary
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.feature.contacts.data.DocumentsService
import net.orvya.feature.contacts.data.asLocalDate
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.nilIfBlank

/** Abas do detalhe do contato. */
internal enum class ContactDetailTab(val raw: String, val label: String) {
    DATA("data", "Cadastro"),
    DOCUMENTS("documents", "Documentos"),
    CONSULTATIONS("consultations", "Atendimentos"),
    MATTERS("matters", "Processos"),
    EXPENSES("expenses", "Despesas"),
    HONORARIES("honoraries", "Honorários"),
    NOTIFICATIONS("notifications", "Notificações"),
}

private enum class ContactAddSheet { MATTER, CONSULTATION, DOCUMENT }

/**
 * Detalhe do contato (`/app/contacts/:id/:tab`): cadastro, documentos, atendimentos, processos, despesas, honorários e
 * notificações, com "Adicionar ao contato", editar e excluir. `initialTab`: a aba aberta na chegada (o "Notificações" da
 * lista abre direto nela).
 */
@Composable
internal fun ContactDetailScreen(id: String, initialTab: ContactDetailTab = ContactDetailTab.DATA) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val router = LocalRouter.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val service = remember(session.client) { ContactsService(session.client) }
    val readOnly = session.contactsReadOnly
    val zone = session.me?.timeZone ?: SaoPaulo

    var state by remember { mutableStateOf<LoadState<Contact>>(LoadState.Idle) }
    var summary by remember { mutableStateOf<ContactSummary?>(null) }
    var tab by remember { mutableStateOf(initialTab) }
    var reloadKey by remember { mutableIntStateOf(0) }
    var showEdit by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var addSheet by remember { mutableStateOf<ContactAddSheet?>(null) }
    val contact = (state as? LoadState.Loaded)?.value

    suspend fun loadSummary() {
        runCatching { service.summary(id) }.getOrNull()?.let { summary = it }
    }

    suspend fun load() {
        if (contact == null) state = LoadState.Loading
        try {
            state = LoadState.Loaded(service.get(id))
            loadSummary()
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (contact == null || (e as? ApiError)?.isNotFound == true) state = LoadState.Failed(e) else toasts.error(e)
        }
    }

    suspend fun delete() {
        try {
            service.delete(id)
            toasts.success("O contato foi excluído.")
            dismiss()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    LaunchedEffect(id) { load() }
    // Volta de um processo, atendimento ou documento: relê o resumo e a aba aberta.
    OnReturn {
        if (contact != null) {
            reloadKey++
            loadSummary()
        }
    }

    val visibleTabs = ContactDetailTab.entries.filter { t ->
        when (t) {
            ContactDetailTab.EXPENSES, ContactDetailTab.HONORARIES -> session.contactsCanSeeMoney && summary?.counts?.expenses != null
            else -> true
        }
    }

    fun count(t: ContactDetailTab): Int? {
        val s = summary?.counts ?: return null
        val n = when (t) {
            ContactDetailTab.DATA -> null
            ContactDetailTab.DOCUMENTS -> s.documents
            ContactDetailTab.CONSULTATIONS -> s.consultations
            ContactDetailTab.MATTERS -> s.matters
            ContactDetailTab.EXPENSES -> s.expenses
            ContactDetailTab.HONORARIES -> s.honoraries
            ContactDetailTab.NOTIFICATIONS -> s.notifications
        }
        return n?.takeIf { it > 0 }
    }

    OrvyaScreen(
        title = contact?.name ?: "Contato",
        actions = {
            val c = contact
            if (c != null && !readOnly) {
                TopBarMenuButton(
                    "plus", "Adicionar ao contato",
                    listOf(
                        MenuItem("Processo", icon = "briefcase") { addSheet = ContactAddSheet.MATTER },
                        MenuItem("Atendimento", icon = "bubble.left.and.text.bubble.right") { addSheet = ContactAddSheet.CONSULTATION },
                        MenuItem("Documento", icon = "doc.badge.plus") { addSheet = ContactAddSheet.DOCUMENT },
                    ),
                    Modifier.testTag("contacts.detail.adicionar"),
                )
            }
            if (c != null && !readOnly && (c.canEdit == true || c.canDelete == true)) {
                TopBarMenuButton(
                    "ellipsis", "Mais ações",
                    buildList {
                        if (c.canEdit == true) add(MenuItem("Editar contato", icon = OrvyaIcon.edit, testTag = "contacts.detail.editar") { showEdit = true })
                        if (c.canDelete == true) {
                            add(MenuItem("Excluir contato", icon = OrvyaIcon.delete, destructive = true, testTag = "contacts.detail.excluir") { confirmDelete = true })
                        }
                    },
                    Modifier.testTag("contacts.detail.mais"),
                )
            }
        },
    ) {
        when (val s = state) {
            LoadState.Idle, LoadState.Loading -> LoadingStateView()
            is LoadState.Failed -> ErrorStateView(s.error) { load() }
            is LoadState.Loaded -> RefreshBox({
                load()
                reloadKey++
            }) {
                val c = s.value
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).testTag("contacts.detail").padding(bottom = 24.dp)) {
                    Column(
                        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 16.dp).testTag("contacts.detail.header"),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                c.name, style = Orvya.type.title3.w(FontWeight.SemiBold), color = Orvya.colors.ink,
                                modifier = Modifier.weight(1f, fill = false),
                            )
                            Spacer(Modifier.width(8.dp))
                            StatusBadge(c.profileLabel, if (c.isClient) StatusTone.INFO else StatusTone.NEUTRAL)
                        }
                        Text(c.kindLabel, style = Orvya.type.subheadline, color = Orvya.colors.graphite)
                        c.createdAt?.let { created ->
                            Text(
                                "Criado em ${BR.date(created, zone)}${c.createdByName?.let { " por $it" } ?: ""}",
                                style = Orvya.type.footnote,
                                color = Orvya.colors.graphite,
                            )
                        }
                    }
                    TabsBar(visibleTabs, tab, ::count) { tab = it }
                    when (tab) {
                        ContactDetailTab.DATA -> ContactDataSections(c)
                        ContactDetailTab.DOCUMENTS -> ContactDocumentsTab(id, reloadKey, readOnly, previewer) { addSheet = ContactAddSheet.DOCUMENT }
                        ContactDetailTab.CONSULTATIONS -> ContactConsultationsTab(id, reloadKey, readOnly) { addSheet = ContactAddSheet.CONSULTATION }
                        ContactDetailTab.MATTERS -> ContactMattersTab(id, reloadKey, readOnly) { addSheet = ContactAddSheet.MATTER }
                        ContactDetailTab.EXPENSES -> ContactExpensesTab(id, reloadKey, summary?.expenses)
                        ContactDetailTab.HONORARIES -> ContactHonorariesTab(id, reloadKey, summary?.honoraries)
                        ContactDetailTab.NOTIFICATIONS -> ContactNotificationsTab(c, reloadKey, readOnly) { scope.launch { loadSummary() } }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    ContactFormSheet(visible = showEdit, onDismiss = { showEdit = false }, contactId = id) { scope.launch { load() } }
    contact?.let { c ->
        OrvyaSheet(visible = addSheet == ContactAddSheet.MATTER, onDismiss = { addSheet = null }) {
            ContactsMatterSheet(listOf(MatterClient(c.id, c.name))) { matterId ->
                reloadKey++
                scope.launch { loadSummary() }
                router.push(AppRoute.Matter(matterId))
            }
        }
        OrvyaSheet(visible = addSheet == ContactAddSheet.CONSULTATION, onDismiss = { addSheet = null }) {
            ConsultationFormSheet(clients = listOf(SuggestOption(id = c.id, label = c.name))) {
                reloadKey++
                scope.launch { loadSummary() }
            }
        }
        OrvyaSheet(visible = addSheet == ContactAddSheet.DOCUMENT, onDismiss = { addSheet = null }) {
            DocumentFormSheet(DocumentFormMode.Upload, DocumentsContext(person = SuggestOption(id = c.id, label = c.name))) {
                reloadKey++
                scope.launch { loadSummary() }
            }
        }
    }
    ConfirmDeleteDialog(
        visible = confirmDelete,
        onDismiss = { confirmDelete = false },
        title = "Excluir contato",
        message = contact?.let { "Confirma a exclusão do contato ${it.name}?" },
    ) { scope.launch { delete() } }
}

@Composable
private fun TabsBar(tabs: List<ContactDetailTab>, selected: ContactDetailTab, count: (ContactDetailTab) -> Int?, onSelect: (ContactDetailTab) -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        tabs.forEach { t ->
            val isOn = t == selected
            Row(
                Modifier.heightIn(min = 44.dp).semantics { this.selected = isOn }.testTag("contacts.tab.${t.raw}")
                    .pressDim { onSelect(t) },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    Modifier.background(if (isOn) c.buttonPrimary else c.soft, CircleShape).padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val style = Orvya.type.subheadline.w(if (isOn) FontWeight.SemiBold else FontWeight.Normal)
                    Text(t.label, style = style, color = if (isOn) Color.White else c.ink)
                    count(t)?.let { n ->
                        Spacer(Modifier.width(4.dp))
                        Text("$n", style = style, color = if (isOn) Color.White.copy(alpha = 0.85f) else c.graphite)
                    }
                }
            }
        }
    }
}

/** "Adicionar documento", "Adicionar atendimento"... das abas: o campo cinza de adicionar, sem o texto azul de link. */
@Composable
private fun ContactsAddRow(label: String, testTag: String, onClick: () -> Unit) {
    AddFieldButton(label, "plus", Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag(testTag), onClick = onClick)
}

@Composable
private fun ContactsKpi(label: String, value: String, tone: StatusTone = StatusTone.NEUTRAL) {
    LabeledContentRow(label) {
        Text(value, style = Orvya.type.body.monospacedDigits(), color = if (tone == StatusTone.NEUTRAL) Orvya.colors.ink else tone.color())
    }
}

@Composable
private fun TabSection(title: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        if (title != null) SectionHeader(title) else Spacer(Modifier.size(8.dp))
        content()
        if (footer != null) {
            Text(
                footer, style = Orvya.type.footnote, color = Orvya.colors.graphite,
                modifier = Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, top = 8.dp),
            )
        }
    }
}

// MARK: - Cadastro

@Composable
private fun ContactDataSections(contact: Contact) {
    val context = LocalContext.current
    val c = contact
    val d = c.documents
    fun join(vararg parts: String?): String? = parts.mapNotNull { it.nilIfBlank }.joinToString(" · ").ifEmpty { null }
    fun dateText(iso: String?): String? = iso.asLocalDate()?.let { BR.date(it) }

    @Composable
    fun row(label: String, value: String?) = LabeledRow(label, value.nilIfBlank ?: "—")

    TabSection("Identificação") {
        if (c.isPerson) {
            row("Apelido", c.nickname)
            row(if (!d.cnpj.isNullOrEmpty() && d.cpf.isNullOrEmpty()) "CNPJ" else "CPF", d.mainDocumentLabel)
            row("RG", join(d.rg?.number, d.rg?.issuer, dateText(d.rg?.issuedAt)?.let { "emissão $it" }))
            row("Nascimento", c.birthDate?.let { BR.date(it) })
            row("Tratamento", ContactLabels.label(ContactLabels.treatments, c.treatment))
            row("Estado civil", ContactLabels.label(ContactLabels.maritalStatuses, c.maritalStatus))
        } else {
            row("Nome fantasia", c.nickname)
            row("CNPJ", d.mainDocumentLabel)
            row("Inscrição estadual", d.stateRegistration)
            row("Atividade econômica", c.economicActivity)
            row("Código", c.code)
            row("Origem", c.origin)
            row("Simples Nacional", if (c.simplesNacional) "Sim" else "Não")
        }
    }
    TabSection("Contato") {
        if (!c.isPerson) {
            row("Pessoa de contato", c.contactPerson)
            row("Cargo", c.contactRole)
        }
        if (c.phones.isEmpty()) row("Telefone", null)
        c.phones.forEach { p ->
            val digits = p.number.filter { it.isDigit() }
            LabeledRow("Telefone", p.label + (p.carrier?.let { " ($it)" } ?: ""), onClick = { openUrl(context, "tel:$digits") })
        }
        if (c.emails.isEmpty()) row("E-mail", null)
        c.emails.forEach { e ->
            LabeledContentRow("E-mail", onClick = { openUrl(context, "mailto:${e.address}") }) {
                Column(horizontalAlignment = Alignment.End) {
                    Text(e.address, style = Orvya.type.body, color = Orvya.colors.brandPrimary, textAlign = TextAlign.End)
                    ContactLabels.label(ContactLabels.emailTypes, e.type)?.let { Text(it, style = Orvya.type.caption, color = Orvya.colors.graphite) }
                }
            }
        }
        if (c.websites.isEmpty()) row("Site", null)
        c.websites.forEach { w ->
            LabeledRow("Site", w.url, valueColor = Orvya.colors.brandPrimary, onClick = { w.openableURL?.let { openUrl(context, it) } })
        }
        if (c.addresses.isEmpty()) row("Endereço", null)
        c.addresses.forEach { a ->
            LabeledRow("Endereço", a.label, onClick = {
                // No Android, o endereço abre no app de mapas do aparelho (no iPhone, o Mapas).
                openUrl(context, "geo:0,0?q=" + Uri.encode(a.label.replace(" · ", ", ")))
            })
        }
    }
    if (c.isPerson) {
        val complementary = listOf(
            "Nome do pai" to c.fatherName, "Nome da mãe" to c.motherName, "Nacionalidade" to c.nationality,
            "Naturalidade" to join(c.birthplaceCity, c.birthplaceCountry), "Origem" to c.origin, "Empresa" to c.company,
            "Profissão" to c.profession, "Atividade econômica" to c.economicActivity, "Código" to c.code,
            "Falecido" to (if (c.isDeceased) "Sim" + (c.deathDate?.let { " — óbito em ${BR.date(it)}" } ?: "") else null),
        ).filter { it.second.nilIfBlank != null }
        if (complementary.isNotEmpty()) {
            TabSection("Dados complementares") { complementary.forEach { (label, value) -> row(label, value) } }
        }
        val docs = listOf(
            "CTPS" to join(d.ctps?.number, d.ctps?.series?.let { "série $it" }, d.ctps?.uf, dateText(d.ctps?.issuedAt)?.let { "emissão $it" }),
            "Título de eleitor" to join(d.voter?.number, d.voter?.zone?.let { "zona $it" }, d.voter?.section?.let { "seção $it" }),
            "PIS" to d.pis,
            "CNH" to join(d.cnh?.number, d.cnh?.category?.let { "categoria $it" }, dateText(d.cnh?.expiresAt)?.let { "vence em $it" }),
            "Certidão reservista" to join(d.reservist?.number, d.reservist?.kind, d.reservist?.category),
            "Passaporte" to join(
                d.passport?.number, d.passport?.type, d.passport?.issuer, d.passport?.authority,
                dateText(d.passport?.expiresAt)?.let { "vence em $it" },
            ),
        ).filter { it.second.nilIfBlank != null }
        if (docs.isNotEmpty()) {
            TabSection("Outros documentos") { docs.forEach { (label, value) -> row(label, value) } }
        }
    }
    c.bankAccount?.takeIf { !it.isEmpty }?.let { b ->
        TabSection("Conta bancária") {
            b.typeLabel?.let { row("Tipo", it) }
            b.bank.nilIfBlank?.let { row("Banco", it) }
            b.agency.nilIfBlank?.let { row("Agência", it) }
            b.account.nilIfBlank?.let { row("Conta", it) }
            b.pix.nilIfBlank?.let { row("Chave PIX", it) }
        }
    }
    c.comments.nilIfBlank?.let { comments ->
        TabSection("Comentários") {
            FormRow {
                SelectionContainer { Text(comments, style = Orvya.type.body, color = Orvya.colors.ink) }
            }
        }
    }
    if (c.aiOptOut == true) {
        TabSection {
            FormRow {
                Icon(sfIcon("sparkles"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(12.dp))
                Text("O cliente pediu para não usar IA nos dados dele.", style = Orvya.type.body, color = Orvya.colors.graphite)
            }
        }
    }
}

// MARK: - Documentos

@Composable
private fun ContactDocumentsTab(contactId: String, reloadKey: Int, readOnly: Boolean, previewer: FilePreviewer, onAdd: () -> Unit) {
    val session = LocalSession.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val openRoute = rememberRouteOpener()
    val zone = session.me?.timeZone ?: SaoPaulo

    fun open(r: ContactDocumentRow) {
        val raw = r.url
        if (raw != null) {
            openUrl(context, if (raw.contains("://")) raw else "https://$raw")
            return
        }
        val svc = DocumentsService(session.client)
        scope.launch {
            previewer.open {
                if (r.kind == "STANDARD" && r.fileName == null) svc.export(r.id, "pdf", r.description) else svc.download(r.id, r.fileName ?: "arquivo")
            }
        }
    }

    TabSection {
        if (!readOnly) ContactsAddRow("Adicionar documento", "contacts.documents.add", onAdd)
        ContactsAsyncRows(reloadKey, { ContactsService(session.client).relatedDocuments(contactId) }) { rows ->
            if (rows.isEmpty()) SecondaryRow("Nenhum documento encontrado")
            rows.forEach { r ->
                ListRow(
                    onClick = { openRoute(AppRoute.Document(r.id)) },
                    actions = listOf(MenuItem(if (r.url != null) "Abrir link" else "Abrir documento", icon = "arrow.up.forward.app") { open(r) }),
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(r.description, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Caption(listOfNotNull(r.fileName ?: r.url, r.typeLabel).joinToString(" · "))
                        Caption(listOfNotNull(r.responsibleName, r.createdAt?.let { BR.date(it, zone) }).joinToString(" · "))
                    }
                }
                RowDivider()
            }
        }
    }
}

@Composable
private fun Caption(text: String, color: Color = Orvya.colors.graphite) {
    if (text.isEmpty()) return
    Text(text, style = Orvya.type.caption, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
}

// MARK: - Atendimentos e processos

@Composable
private fun ContactConsultationsTab(contactId: String, reloadKey: Int, readOnly: Boolean, onAdd: () -> Unit) {
    val session = LocalSession.current
    val zone = session.me?.timeZone ?: SaoPaulo
    TabSection {
        if (!readOnly) ContactsAddRow("Adicionar atendimento", "contacts.consultations.add", onAdd)
        ContactsAsyncRows(reloadKey, { ContactsService(session.client).relatedConsultations(contactId) }) { rows ->
            if (rows.isEmpty()) SecondaryRow("Nenhum atendimento encontrado")
            rows.forEach { r ->
                RouteLink(AppRoute.Consultation(r.id)) {
                    Column(Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.Top) {
                            Text(
                                r.subject, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(8.dp))
                            val active = r.status == "ACTIVE"
                            StatusBadge(if (active) "Ativo" else "Encerrado", if (active) StatusTone.SUCCESS else StatusTone.NEUTRAL)
                        }
                        Caption(listOfNotNull("Último registro: ${BR.date(r.lastNoteAt ?: r.createdAt, zone)}", r.responsibleName).joinToString(" · "))
                    }
                }
                RowDivider()
            }
        }
    }
}

@Composable
private fun ContactMattersTab(contactId: String, reloadKey: Int, readOnly: Boolean, onAdd: () -> Unit) {
    val session = LocalSession.current
    TabSection {
        if (!readOnly) ContactsAddRow("Adicionar processo", "contacts.matters.add", onAdd)
        ContactsAsyncRows(reloadKey, { ContactsService(session.client).relatedMatters(contactId) }) { rows ->
            if (rows.isEmpty()) SecondaryRow("Nenhum processo encontrado")
            rows.forEach { r ->
                RouteLink(AppRoute.Matter(r.id)) {
                    Column(Modifier.weight(1f).padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.Top) {
                            Text(
                                r.title, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(8.dp))
                            StatusBadge(r.statusLabel, if (r.status == "ACTIVE") StatusTone.SUCCESS else StatusTone.NEUTRAL)
                        }
                        r.cnjNumber?.let { Text(BR.cnj(it), style = Orvya.type.caption.monospacedDigits(), color = Orvya.colors.graphite) }
                        Caption(listOfNotNull(r.typeLabel, if (r.isClient) "Cliente" else "Envolvido", r.responsibleName).joinToString(" · "))
                    }
                }
                RowDivider()
            }
        }
    }
}

// MARK: - Despesas e honorários (plano billing + honoraries.access)

private fun isNegative(value: String?): Boolean = (value?.trim()?.toBigDecimalOrNull() ?: BigDecimal.ZERO) < BigDecimal.ZERO

@Composable
private fun ContactExpensesTab(contactId: String, reloadKey: Int, summary: ContactSummary.Expenses?) {
    val session = LocalSession.current
    var advances by remember { mutableStateOf(true) }
    TabSection("Resumo") {
        ContactsKpi("Total adiantado", BR.money(summary?.advanced))
        ContactsKpi("Total utilizado", BR.money(summary?.used))
        ContactsKpi("Saldo", BR.money(summary?.balance), if (isNegative(summary?.balance)) StatusTone.DANGER else StatusTone.SUCCESS)
    }
    TabSection(if (advances) "Adiantamentos" else "Despesas") {
        SegmentedControl(
            listOf(ChoiceOption(true, "Adiantamentos"), ChoiceOption(false, "Despesas")),
            advances, { advances = it },
            Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
        )
        ContactsAsyncRows(reloadKey, { ContactsService(session.client).relatedExpenses(contactId) }) { all ->
            val rows = all.filter { it.isAdvance == advances }
            if (rows.isEmpty()) SecondaryRow(if (advances) "Nenhum adiantamento encontrado" else "Nenhuma despesa encontrada")
            rows.forEach { r ->
                FormRow {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.Top) {
                            Text(
                                r.description, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(BR.money(r.value), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                        }
                        Caption(listOf(BR.date(r.date), r.matterTitle, r.billNumber?.let { "Fatura $it" }).mapNotNull { it.nilIfBlank }.joinToString(" · "))
                        Caption(
                            "Saldo do cliente: ${BR.money(r.clientBalance)}",
                            if (isNegative(r.clientBalance)) Orvya.colors.statusDanger else Orvya.colors.graphite,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ContactHonorariesTab(contactId: String, reloadKey: Int, summary: ContactSummary.Honoraries?) {
    val session = LocalSession.current
    fun tone(status: String) = when (status) {
        "TO_BILL", "TO_REIMBURSE" -> StatusTone.WARNING
        "BILLED" -> StatusTone.INFO
        "RECEIVED", "REIMBURSED" -> StatusTone.SUCCESS
        else -> StatusTone.NEUTRAL
    }
    TabSection("Resumo") {
        ContactsKpi("Total lançado (bruto)", BR.money(summary?.gross))
        ContactsKpi("Total faturado-recebido (líquido)", BR.money(summary?.billedReceived), StatusTone.SUCCESS)
        ContactsKpi("Total a faturar (líquido)", BR.money(summary?.toBill))
    }
    TabSection("Honorários") {
        ContactsAsyncRows(reloadKey, { ContactsService(session.client).relatedHonoraries(contactId) }) { rows ->
            if (rows.isEmpty()) SecondaryRow("Nenhum honorário encontrado")
            rows.forEach { r ->
                FormRow {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.Top) {
                            Text(
                                r.description, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                            )
                            Spacer(Modifier.width(8.dp))
                            StatusBadge(ContactLabels.billingStatuses[r.status] ?: r.status, tone(r.status))
                        }
                        Caption(listOfNotNull(r.dueDate?.let { "Vencimento ${BR.date(it)}" }, r.matterTitle, r.responsibleName).joinToString(" · "))
                        Row {
                            Text(
                                "Valor: ${r.value?.let { BR.money(it) } ?: "—"}", style = Orvya.type.caption.monospacedDigits(),
                                color = Orvya.colors.ink, modifier = Modifier.weight(1f),
                            )
                            Text("Recebido: ${r.receivedValue?.let { BR.money(it) } ?: "—"}", style = Orvya.type.caption.monospacedDigits(), color = Orvya.colors.ink)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Notificações por e-mail

@Composable
private fun ContactNotificationsTab(contact: Contact, reloadKey: Int, readOnly: Boolean, onChange: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val zone = session.me?.timeZone ?: SaoPaulo
    var localKey by remember { mutableIntStateOf(0) }
    var showAdd by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<ContactNotification?>(null) }

    suspend fun remove(n: ContactNotification) {
        removing = null
        try {
            ContactsService(session.client).removeNotification(contact.id, n.id)
            toasts.success("Notificação removida.")
            localKey++
            onChange()
        } catch (e: Throwable) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            toasts.error(e)
        }
    }

    TabSection(footer = "Andamentos dos processos, audiências agendadas e faturas emitidas são enviados por e-mail.") {
        if (!readOnly) ContactsAddRow("Adicionar notificação", "contacts.notifications.add") { showAdd = true }
        ContactsAsyncRows(reloadKey to localKey, { ContactsService(session.client).notifications(contact.id) }) { rows ->
            if (rows.isEmpty()) SecondaryRow("Nenhuma notificação cadastrada", detail = "Envie ao cliente, por e-mail, as novidades dos processos.")
            rows.forEach { n ->
                ListRow(
                    actions = if (readOnly) emptyList() else listOf(
                        MenuItem("Remover notificação", icon = OrvyaIcon.delete, destructive = true) { removing = n },
                    ),
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(n.typeLabel, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                        Text(n.email, style = Orvya.type.subheadline, color = Orvya.colors.ink)
                        Caption("Último envio: ${n.lastSentAt?.let { BR.dateTime(it, zone) } ?: "—"}")
                    }
                }
                RowDivider()
            }
        }
    }
    OrvyaSheet(visible = showAdd, onDismiss = { showAdd = false }) {
        ContactNotificationSheet(contact) {
            localKey++
            onChange()
        }
    }
    OrvyaDialog(
        visible = removing != null,
        onDismiss = { removing = null },
        title = "Remover notificação",
        message = removing?.let { "Deixar de enviar \"${it.typeLabel}\" para ${it.email}?" },
        buttons = listOf(
            DialogButton("Remover", DialogRole.DESTRUCTIVE) { removing?.let { n -> scope.launch { remove(n) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun ContactNotificationSheet(contact: Contact, onSaved: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var type by remember { mutableStateOf("MOVEMENTS") }
    var email by remember { mutableStateOf(contact.emails.firstOrNull()?.address ?: "") }

    suspend fun save() {
        val svc = ContactsService(session.client)
        if (runner.run { svc.addNotification(contact.id, type, email) }) {
            toasts.success("Notificação adicionada.")
            onSaved()
            dismiss()
        } else {
            runner.error?.let { toasts.error(it.fieldMessages.values.firstOrNull() ?: it.userMessage) }
        }
    }

    OrvyaScreen(
        title = "Adicionar notificação",
        // Fixo embaixo, sempre à mão (sobe com o teclado).
        bottomBar = {
            BottomAction(
                "Adicionar notificação", enabled = email.isNotBlank(), loading = runner.isRunning,
                testTag = "contacts.notifications.salvar",
            ) { scope.launch { save() } }
        },
    ) {
        OrvyaForm {
            FormPicker("Tipo", options(ContactLabels.notificationTypes), type, { type = it })
            FieldErrorText(runner.message("type"), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
            if (contact.emails.size > 1) {
                FormPicker("E-mail", contact.emails.map { ChoiceOption(it.address, it.address) }, email, { email = it })
            } else {
                FormTextField(
                    "email@exemplo.com.br", email, { email = it },
                    Modifier.testTag("contacts.notifications.email"), keyboardType = KeyboardType.Email,
                )
            }
            FieldErrorText(runner.message("email"), Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
        }
    }
}
