package net.orvya.feature.platform

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.FilePreviewer
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalChrome
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouteContent
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.NavLink
import net.orvya.core.nav.NavStack
import net.orvya.core.nav.NavStackHost
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.SheetStyle
import net.orvya.core.nav.StackLayer
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormNavRow
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.dividedItems
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sectionHeader
import net.orvya.core.ui.sfIcon
import net.orvya.feature.platform.data.PlatformHTML
import net.orvya.feature.platform.data.PortalAddress
import net.orvya.feature.platform.data.PortalDocument
import net.orvya.feature.platform.data.PortalEmail
import net.orvya.feature.platform.data.PortalInvoice
import net.orvya.feature.platform.data.PortalLabels
import net.orvya.feature.platform.data.PortalMatter
import net.orvya.feature.platform.data.PortalMatterDetail
import net.orvya.feature.platform.data.PortalMe
import net.orvya.feature.platform.data.PortalPhone
import net.orvya.feature.platform.data.PortalProfile
import net.orvya.feature.platform.data.PortalProfileUpdate
import net.orvya.feature.platform.data.PortalService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.nilIfBlank

// Portal do Cliente: o app inteiro da sessão PORTAL (Meus processos, Pagamentos, Novidades e Meu perfil), em abas.

internal enum class PortalTab(val title: String, val icon: String, val raw: String) {
    MATTERS("Meus processos", "folder", "matters"),
    PAYMENTS("Pagamentos", "creditcard", "payments"),
    NEWS("Novidades", "megaphone", "news"),
    PROFILE("Meu perfil", "person.crop.circle", "profile"),
}

/**
 * Raiz do Portal do Cliente para sessões `PORTAL`, com a barra de abas do escritório (padrão do Astrea): Meus processos,
 * Pagamentos, Novidades e Meu perfil, cada aba com a própria pilha e a folha da rota aberta por cima.
 */
@Composable
internal fun PortalRoot() {
    val session = LocalSession.current
    val router = LocalRouter.current
    val chrome = LocalChrome.current
    val routeContent = LocalRouteContent.current
    val header = rememberLoader(session.client) { PortalService(session.client).me() }
    val headerError = header.error as? ApiError

    when {
        session.me?.feature("customerPortal") == false ->
            PortalBlockedView("Portal indisponível", "O plano atual do escritório não inclui o portal do cliente.")
        headerError != null && (headerError.code == "FEATURE_DISABLED" || headerError.code == "TENANT_BLOCKED") ->
            PortalBlockedView("Portal indisponível", headerError.userMessage)
        else -> {
            var tab by rememberSaveable { mutableStateOf(PortalTab.MATTERS) }
            val stacks = remember { PortalTab.entries.associateWith { NavStack() } }
            var visited by remember { mutableStateOf(setOf(PortalTab.MATTERS)) }
            val me = header.value
            Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                Box(Modifier.weight(1f).fillMaxWidth().consumeWindowInsets(WindowInsets.navigationBars)) {
                    PortalTab.entries.forEach { t ->
                        if (t in visited || t == tab) {
                            key(t) {
                                val active = t == tab
                                StackLayer(visible = active, interactive = active, depth = 0) {
                                    NavStackHost(stacks.getValue(t)) { PortalTabRoot(t, me) }
                                }
                            }
                        }
                    }
                }
                if (!chrome.tabBarHidden) {
                    PortalTabBar(tab) { selected ->
                        // Tocar na aba atual volta à raiz dela.
                        if (selected == tab) stacks.getValue(selected).popToRoot()
                        tab = selected
                        visited = visited + selected
                    }
                }
            }
            // Rota aberta sobre as abas (links e avisos), com a própria pilha.
            OrvyaSheet(item = router.sheet, onDismiss = { router.closeSheet() }, style = SheetStyle.ROUTE) { sheet ->
                key(sheet) { NavStackHost(sheet.stack) { routeContent(sheet.route) } }
            }
        }
    }
}

@Composable
private fun PortalTabRoot(tab: PortalTab, me: PortalMe?) {
    when (tab) {
        PortalTab.MATTERS -> PortalMattersView(office = me?.office?.name)
        PortalTab.PAYMENTS -> PortalPaymentsView()
        PortalTab.NEWS -> PortalNewsView()
        PortalTab.PROFILE -> PortalProfileView(me)
    }
}

/** Barra de abas do portal, igual à do escritório: branca, divisória de 3 dp por cima, a aba escolhida no azul da marca. */
@Composable
private fun PortalTabBar(selected: PortalTab, onSelect: (PortalTab) -> Unit) {
    val c = Orvya.colors
    Column(Modifier.fillMaxWidth().background(c.canvas).windowInsetsPadding(WindowInsets.navigationBars)) {
        OrvyaDivider()
        Row(Modifier.fillMaxWidth().height(56.dp)) {
            PortalTab.entries.forEach { tab ->
                val isSelected = tab == selected
                val tint = if (isSelected) c.brandPrimary else c.graphite
                Column(
                    Modifier.weight(1f).height(56.dp)
                        .semantics(mergeDescendants = true) { this.selected = isSelected; contentDescription = tab.title }
                        .testTag("tab.${tab.raw}")
                        .pressDim(role = Role.Tab) { onSelect(tab) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Icon(sfIcon(tab.icon), contentDescription = null, tint = tint, modifier = Modifier.size(26.dp))
                    Spacer(Modifier.height(3.dp))
                    Text(tab.title, style = Orvya.type.caption2.w(FontWeight.Medium), color = tint, maxLines = 1)
                }
            }
        }
    }
}

/** Portal bloqueado (função fora do plano, escritório suspenso): só sair. */
@Composable
private fun PortalBlockedView(title: String, message: String) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    OrvyaScreen(title = "Portal do Cliente") {
        StateMessageView(title, message, "lock") {
            PillButton(
                "Sair",
                kind = PillKind.SECONDARY,
                modifier = Modifier.widthIn(max = 260.dp).padding(top = 6.dp).testTag("portal.sair"),
            ) { scope.launch { session.logout() } }
        }
    }
}

// MARK: - Meus processos

private class PortalMattersData(val matters: List<PortalMatter>, val documents: List<PortalDocument>)

@Composable
private fun PortalMattersView(office: String?) {
    val session = LocalSession.current
    val service = remember(session.client) { PortalService(session.client) }
    val previewer = rememberFilePreviewer()
    var search by remember { mutableStateOf("") }
    val loader = rememberLoader(service) {
        coroutineScope {
            val matters = async { service.matters() }
            // Documentos fora de processo: a rota é da API 1.1.4; sem ela, a seção não aparece.
            val documents = try {
                service.documents()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                emptyList()
            }
            PortalMattersData(matters.await(), documents)
        }
    }
    OrvyaScreen(title = "Meus processos", search = ScreenSearch(search, { search = it }, "Buscar processo")) {
        LoaderView(loader) { data ->
            val matters = filterMatters(data.matters, search)
            LazyColumn(Modifier.fillMaxSize().testTag("platform.lista")) {
                if (office != null) {
                    item(key = "office") {
                        Text(
                            "Portal do Cliente · $office",
                            style = Orvya.type.subheadline,
                            color = Orvya.colors.graphite,
                            modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
                        )
                    }
                }
                when {
                    data.matters.isEmpty() -> item(key = "empty") {
                        Box(Modifier.fillParentMaxHeight(0.7f)) {
                            EmptyStateView("Nenhum processo disponível", "Aparecem aqui quando o escritório vinculá-los ao seu cadastro.", "briefcase")
                        }
                    }
                    // A pesquisa não achou nenhum processo: sem isso, a lista ficava em branco.
                    matters.isEmpty() -> item(key = "none") {
                        Box(Modifier.fillParentMaxHeight(0.7f)) {
                            EmptyStateView("Nenhum processo encontrado", "Tente outro nome, número ou juízo.", "magnifyingglass")
                        }
                    }
                    else -> dividedItems(matters, key = { it.id }) { m ->
                        NavLink(Modifier.testTag("portal.processo.${m.id}"), destination = { PortalMatterDetailView(m.id, m.title) }) {
                            PortalMatterRow(m, Modifier.weight(1f))
                        }
                    }
                }
                if (data.documents.isNotEmpty()) {
                    sectionHeader("Outros documentos")
                    dividedItems(data.documents, key = { "doc-${it.id}" }) { d -> PortalDocumentRow(d, previewer) }
                    item(key = "docs-footer") {
                        Text(
                            "Sem ligação com um processo.",
                            style = Orvya.type.footnote,
                            color = Orvya.colors.graphite,
                            modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
                        )
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}

private fun filterMatters(list: List<PortalMatter>, search: String): List<PortalMatter> {
    val term = search.trim().lowercase(BR.locale)
    if (term.isEmpty()) return list
    return list.filter {
        listOf(it.title, it.cnjFormatted ?: "", it.recordNumber ?: "", it.actionType ?: "", it.court).joinToString(" ").lowercase(BR.locale).contains(term)
    }
}

@Composable
private fun PortalMatterRow(matter: PortalMatter, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    val line = buildList {
        add("Ficha ${matter.recordNumber ?: "—"}")
        add(PortalLabels.matterType(matter.type))
        matter.cnjFormatted?.let { add(it) }
        matter.actionType?.let { add(it) }
        if (matter.court.isNotEmpty()) add(matter.court)
    }.joinToString(" · ")
    val base = matter.lastMovementAt?.let { "Último andamento em ${BR.date(it, SaoPaulo)}" } ?: "Sem movimentações registradas"
    val shared = matter.sharedMovements ?: 0
    val last = if (shared > 0) "$base · $shared ${if (shared == 1) "andamento compartilhado" else "andamentos compartilhados"}" else base
    Column(modifier.padding(start = OrvyaLayout.margin, top = 12.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(matter.title, style = Orvya.type.headline, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            StatusBadge(PortalLabels.matterStatus(matter.status), tone = if (matter.isActive) StatusTone.SUCCESS else StatusTone.NEUTRAL)
        }
        Text(line, style = Orvya.type.subheadline, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(last, style = Orvya.type.footnote, color = c.graphite)
    }
}

/** Documento compartilhado: baixa (visualizador do aparelho, com compartilhar) ou abre o link externo. */
@Composable
private fun PortalDocumentRow(document: PortalDocument, previewer: FilePreviewer) {
    val session = LocalSession.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val c = Orvya.colors
    ListRow(
        Modifier.testTag("portal.documento.${document.id}")
            .semantics { contentDescription = "${document.description}. ${if (document.isLink) "Abre o link no navegador" else "Baixa e abre o documento"}" },
        onClick = {
            val url = document.url
            if (document.isLink && url != null) {
                openUrl(context, url)
            } else {
                val service = PortalService(session.client)
                val name = document.fileName ?: "${document.description}.pdf"
                scope.launch { previewer.open { service.download(document.id, name) } }
            }
        },
    ) {
        Icon(sfIcon(if (document.isLink) "link" else "arrow.down.doc"), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(document.description, style = Orvya.type.body, color = c.ink)
            Text(BR.date(document.createdAt, SaoPaulo), style = Orvya.type.caption, color = c.graphite)
        }
    }
}

// MARK: - Processo

@Composable
private fun PortalMatterDetailView(id: String, title: String) {
    val session = LocalSession.current
    val context = LocalContext.current
    val service = remember(session.client) { PortalService(session.client) }
    val previewer = rememberFilePreviewer()
    val loader = rememberLoader(id) { service.matter(id) }
    val zone = session.me?.timeZone ?: SaoPaulo
    OrvyaScreen(title = loader.value?.title ?: title) {
        LoaderView(loader) { d ->
            OrvyaForm {
                FormSection("Andamentos") {
                    if (d.movements.isEmpty()) FormNote("Nenhum andamento compartilhado. O escritório compartilha aqui os andamentos relevantes.")
                    d.movements.forEach { mv -> key(mv.id) { PortalMovementRow(mv) } }
                }
                FormSection("Dados do processo") {
                    LabeledContentRow("Situação") {
                        StatusBadge(PortalLabels.matterStatus(d.status), tone = if (d.status == "ACTIVE") StatusTone.SUCCESS else StatusTone.NEUTRAL)
                    }
                    InfoRow("Ficha", d.recordNumber)
                    InfoRow("Tipo", PortalLabels.matterType(d.type))
                    InfoRow("Número", d.cnjFormatted)
                    InfoRow("Classe", d.actionType)
                    InfoRow("Juízo", d.court)
                    InfoRow("Distribuído em", d.distributedAt?.let { BR.date(it, ZoneOffset.UTC) })
                    InfoRow("Advogado responsável", d.responsibleName)
                }
                FormSection("Próximas audiências") {
                    if (d.hearings.isEmpty()) FormNote("Nenhuma audiência agendada")
                    d.hearings.forEach { h ->
                        key(h.id) {
                            FormRow {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Text(h.title, style = Orvya.type.headline, color = Orvya.colors.ink)
                                    Text(BR.dateTime(h.startAt, zone), style = Orvya.type.subheadline, color = Orvya.colors.graphite)
                                    if (h.place.isNotEmpty()) Text(h.place, style = Orvya.type.footnote, color = Orvya.colors.graphite)
                                    val meeting = h.meetingUrl
                                    if (meeting != null) {
                                        TextLinkButton("Acessar sala virtual", Modifier.testTag("portal.salaVirtual")) { openUrl(context, meeting) }
                                    }
                                }
                            }
                        }
                    }
                }
                FormSection("Documentos") {
                    if (d.documents.isEmpty()) FormNote("Nenhum documento compartilhado")
                    d.documents.forEach { doc ->
                        key(doc.id) {
                            PortalDocumentRow(doc, previewer)
                            net.orvya.core.ui.RowDivider()
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}

@Composable
private fun PortalMovementRow(movement: PortalMatterDetail.Movement) {
    var showText by remember { mutableStateOf(false) }
    val c = Orvya.colors
    FormRow {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(BR.dateTime(movement.occurredAt, SaoPaulo), style = Orvya.type.caption, color = c.graphite)
            val explanation = movement.explanation
            val html = movement.contentHtml
            if (explanation != null) {
                Text(explanation.text, style = Orvya.type.body, color = c.ink)
                Text("Explicação do escritório", style = Orvya.type.caption, color = c.graphite)
                if (html != null) {
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 6.dp).pressDim { showText = !showText },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Ver o texto do andamento", style = Orvya.type.subheadline, color = c.ink, modifier = Modifier.weight(1f))
                        Icon(
                            sfIcon(if (showText) "chevron.down" else "chevron.right"),
                            contentDescription = null,
                            tint = c.brandPrimary,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    if (showText) {
                        SelectionContainer { Text(PlatformHTML.plainText(html), style = Orvya.type.subheadline, color = c.ink) }
                    }
                }
            } else if (html != null) {
                SelectionContainer { Text(PlatformHTML.plainText(html), style = Orvya.type.body, color = c.ink) }
            }
        }
    }
}

// MARK: - Pagamentos

@Composable
private fun PortalPaymentsView() {
    val session = LocalSession.current
    val service = remember(session.client) { PortalService(session.client) }
    val loader = rememberLoader(service) { service.invoices() }
    var selected by remember { mutableStateOf<PortalInvoice?>(null) }
    OrvyaScreen(title = "Pagamentos") {
        LoaderView(loader) { invoices ->
            LazyColumn(Modifier.fillMaxSize().testTag("platform.lista")) {
                if (invoices.isEmpty()) {
                    item(key = "empty") { Box(Modifier.fillParentMaxSize()) { EmptyStateView("Nenhuma fatura por aqui", icon = "doc.text") } }
                }
                dividedItems(invoices, key = { it.id }) { inv ->
                    ListRow(
                        Modifier.testTag("portal.fatura.${inv.id}"),
                        onClick = if (inv.isPaid) null else ({ selected = inv }),
                    ) { PortalInvoiceRow(inv) }
                }
            }
        }
    }
    OrvyaSheet(item = selected, onDismiss = { selected = null }) { inv -> PortalPaymentSheet(inv) { selected = null } }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.PortalInvoiceRow(invoice: PortalInvoice) {
    val c = Orvya.colors
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("Fatura nº ${invoice.number?.toString() ?: "—"}", style = Orvya.type.headline, color = c.ink)
        Text("Emissão ${BR.date(invoice.issueDate)} · Vencimento ${BR.date(invoice.dueDate)}", style = Orvya.type.footnote, color = c.graphite)
        if (!invoice.isPaid) Text("Ver opções de pagamento", style = Orvya.type.footnote, color = c.brandPrimary)
    }
    Spacer(Modifier.width(8.dp))
    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(BR.money(invoice.netValue), style = Orvya.type.body.monospacedDigits(), color = c.ink)
        when {
            invoice.isPaid -> StatusBadge(invoice.paidAt?.let { "Paga em ${BR.date(it, SaoPaulo)}" } ?: "Paga", tone = StatusTone.SUCCESS)
            invoice.overdue == true -> StatusBadge("Vencida", tone = StatusTone.DANGER)
            else -> StatusBadge(PortalLabels.billStatus(invoice.status), tone = StatusTone.INFO)
        }
    }
}

/** Opções de pagamento da fatura do escritório: Pix copia e cola, linha digitável, boleto e fatura no provedor. */
@Composable
private fun PortalPaymentSheet(invoice: PortalInvoice, onClose: () -> Unit) {
    val context = LocalContext.current
    OrvyaScreen(
        title = "Fatura nº ${invoice.number?.toString() ?: "—"}",
        navigationIcon = NavIcon.Close("Fechar", onClose),
    ) {
        OrvyaForm {
            FormSection {
                InfoRow("Valor", BR.money(invoice.netValue))
                InfoRow("Vencimento", BR.date(invoice.dueDate))
                InfoRow("Situação", PortalLabels.billStatus(invoice.status))
            }
            when {
                invoice.isPaid -> FormSection { FormNote("Esta fatura já está paga.", color = Orvya.colors.ink) }
                !invoice.hasPaymentOptions -> FormSection { FormNote("Fale com o escritório para receber a cobrança.", color = Orvya.colors.ink) }
                else -> {
                    val pix = invoice.pixPayload
                    if (!pix.isNullOrEmpty()) {
                        FormSection { PlatformCopyRow("Pix copia e cola", pix, "Código Pix copiado.", "portal.copiarPix") }
                    }
                    val line = invoice.identificationField
                    if (!line.isNullOrEmpty()) {
                        FormSection { PlatformCopyRow("Linha digitável", line, "Linha digitável copiada.", "portal.copiarLinha") }
                    }
                    val boleto = invoice.boletoUrl
                    val charge = invoice.chargeUrl
                    if (boleto != null || charge != null) {
                        FormSection {
                            if (boleto != null) {
                                FormButton("Abrir boleto", Modifier.testTag("portal.abrirBoleto"), icon = "doc.richtext") { openUrl(context, boleto) }
                            }
                            if (charge != null) {
                                FormButton("Abrir fatura no provedor", icon = "safari") { openUrl(context, charge) }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Novidades

@Composable
private fun PortalNewsView() {
    val session = LocalSession.current
    val context = LocalContext.current
    val service = remember(session.client) { PortalService(session.client) }
    val loader = rememberLoader(service) { service.news() }
    OrvyaScreen(title = "Novidades") {
        LoaderView(loader) { items ->
            if (items.isEmpty()) {
                EmptyStateView("Nenhuma novidade no momento", icon = "megaphone")
            } else {
                LazyColumn(Modifier.fillMaxSize()) {
                    dividedItems(items, key = { it.id }) { n ->
                        Column(
                            Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Text(n.title, style = Orvya.type.headline, color = Orvya.colors.ink)
                            n.localDate?.let { Text(BR.date(it), style = Orvya.type.caption, color = Orvya.colors.graphite) }
                            n.body?.let { Text(it, style = Orvya.type.body, color = Orvya.colors.ink) }
                            n.link?.let { link -> TextLinkButton("Saiba mais") { openUrl(context, link) } }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Meu perfil

@Composable
private fun PortalProfileView(header: PortalMe?) {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { PortalService(session.client) }
    val loader = rememberLoader(service) { service.profile() }
    var editing by remember { mutableStateOf<PortalProfile?>(null) }
    var editLocked by remember { mutableStateOf(false) }
    var confirmLogout by remember { mutableStateOf(false) }
    val c = Orvya.colors
    OrvyaScreen(title = "Meu perfil") {
        LoaderView(loader) { p ->
            OrvyaForm {
                FormSection {
                    FormRow {
                        AvatarView(p.name, 44.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(p.name, style = Orvya.type.headline, color = c.ink)
                            Text("Acesso com ${session.me?.user?.email ?: ""}", style = Orvya.type.subheadline, color = c.graphite)
                        }
                    }
                    header?.office?.name?.let { InfoRow("Escritório", it) }
                }
                FormSection("Telefones") {
                    if (p.phones.isEmpty()) FormNote("Nenhum telefone")
                    p.phones.forEach { ph -> InfoRow(PortalLabels.phoneTypes.firstOrNull { it.first == ph.type }?.second ?: ph.type, ph.number) }
                }
                FormSection("E-mails") {
                    if (p.emails.isEmpty()) FormNote("Nenhum e-mail")
                    p.emails.forEach { e -> InfoRow(PortalLabels.emailTypes.firstOrNull { it.first == e.type }?.second ?: e.type, e.address) }
                }
                FormSection("Endereços") {
                    if (p.addresses.isEmpty()) FormNote("Nenhum endereço")
                    p.addresses.forEach { a ->
                        FormRow {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text("${a.street}, ${a.number}${a.complement.nilIfBlank?.let { " — $it" } ?: ""}", style = Orvya.type.body, color = c.ink)
                                Text("${a.district} · ${a.city}/${a.state} · ${a.zipCode}", style = Orvya.type.footnote, color = c.graphite)
                            }
                        }
                    }
                }
                FormSection {
                    FormButton("Editar meus dados", Modifier.testTag("portal.editarPerfil"), icon = OrvyaIcon.edit) { editing = p }
                    FormNavRow(
                        "Excluir minha conta",
                        Modifier.testTag("portal.deleteAccount"),
                        icon = "person.crop.circle.badge.xmark",
                        titleColor = c.statusDanger,
                    ) { navigator.push(AppRoute.Module("accountDeletion")) }
                    FormButton("Sair", Modifier.testTag("portal.sair"), destructive = true, icon = "rectangle.portrait.and.arrow.right") { confirmLogout = true }
                }
            }
        }
    }
    OrvyaSheet(
        item = editing,
        onDismiss = { editing = null },
        dismissEnabled = !editLocked,
    ) { profile ->
        key(profile) {
            PortalProfileForm(
                profile,
                onSaved = { loader.set(it) },
                onLockChange = { editLocked = it },
                onClose = {
                    editLocked = false
                    editing = null
                },
            )
        }
    }
    OrvyaDialog(
        visible = confirmLogout,
        onDismiss = { confirmLogout = false },
        title = "Sair do Portal do Cliente?",
        buttons = listOf(
            DialogButton("Sair", DialogRole.DESTRUCTIVE, "portal.sair.confirmar") { scope.launch { session.logout() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Telefones, e-mails e endereços do cadastro do cliente (PUT portal/profile), com os erros de campo do servidor. */
@Composable
private fun PortalProfileForm(
    profile: PortalProfile,
    onSaved: (PortalProfile) -> Unit,
    onLockChange: (Boolean) -> Unit,
    onClose: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val phones = remember { mutableStateListOf<PortalPhone>().apply { addAll(profile.phones) } }
    val emails = remember { mutableStateListOf<PortalEmail>().apply { addAll(profile.emails) } }
    val addresses = remember { mutableStateListOf<PortalAddress>().apply { addAll(profile.addresses) } }
    var confirmDiscard by remember { mutableStateOf(false) }
    val dirty = phones.toList() != profile.phones || emails.toList() != profile.emails || addresses.toList() != profile.addresses
    val running = runner.isRunning

    LaunchedEffect(dirty, running) { onLockChange(dirty || running) }
    // Voltar do sistema com alterações pede a confirmação (no iPhone, a folha não fecha arrastando).
    BackHandler(enabled = dirty && !running && navigator.depth == 0) { confirmDiscard = true }

    fun save() {
        scope.launch {
            val service = PortalService(session.client)
            val update = PortalProfileUpdate(phones.toList(), emails.toList(), addresses.toList())
            var saved: PortalProfile? = null
            val ok = runner.run { saved = service.updateProfile(update) }
            val result = saved
            if (ok && result != null) {
                onSaved(result)
                toasts.success("Seus dados foram atualizados.")
                onClose()
            } else if (runner.error?.fieldMessages?.isNotEmpty() == true) {
                toasts.error(ApiError.VALIDATION_MESSAGE)
            }
        }
    }

    val phoneOptions = PortalLabels.phoneTypes.map { ChoiceOption(it.first, it.second) }
    val emailOptions = PortalLabels.emailTypes.map { ChoiceOption(it.first, it.second) }
    val ufOptions = listOf(ChoiceOption("", "Selecione")) + PortalLabels.ufs.map { ChoiceOption(it, it) }

    OrvyaScreen(
        title = "Meus dados",
        navigationIcon = NavIcon.Close("Cancelar") {
            if (!running) {
                if (dirty) confirmDiscard = true else onClose()
            }
        },
        bottomBar = { BottomAction("Salvar", loading = running, testTag = "platform.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !running) {
            runner.generalMessage?.let { msg -> BannerSection(msg, StatusTone.DANGER, "exclamationmark.triangle") }
            FormSection("Telefones") {
                phones.forEachIndexed { i, ph ->
                    RemovableRow("Remover telefone", enabled = !running, onRemove = { if (i < phones.size) phones.removeAt(i) }) {
                        FormPicker("Tipo", phoneOptions, ph.type, { v -> if (i < phones.size) phones[i] = phones[i].copy(type = v) }, divider = false, enabled = !running)
                    }
                    FormTextField(
                        "Número",
                        ph.number,
                        { v -> if (i < phones.size) phones[i] = phones[i].copy(number = v) },
                        Modifier.testTag("portal.telefone.$i"),
                        keyboardType = KeyboardType.Phone,
                        enabled = !running,
                        error = runner.message("phones.$i.number"),
                    )
                }
                if (phones.size < PortalProfileUpdate.MAX_PHONES) {
                    // Campos cinza de adicionar (telefone, e-mail e endereço), sem o texto azul de link.
                    AddFieldButton("Adicionar telefone", modifier = MarginModifier.testTag("portal.adicionarTelefone"), enabled = !running) {
                        phones.add(PortalPhone(type = "MOBILE_PERSONAL"))
                    }
                }
            }
            FormSection("E-mails") {
                emails.forEachIndexed { i, e ->
                    RemovableRow("Remover e-mail", enabled = !running, onRemove = { if (i < emails.size) emails.removeAt(i) }) {
                        FormPicker("Tipo", emailOptions, e.type, { v -> if (i < emails.size) emails[i] = emails[i].copy(type = v) }, divider = false, enabled = !running)
                    }
                    FormTextField(
                        "E-mail",
                        e.address,
                        { v -> if (i < emails.size) emails[i] = emails[i].copy(address = v) },
                        keyboardType = KeyboardType.Email,
                        capitalization = KeyboardCapitalization.None,
                        enabled = !running,
                        error = runner.message("emails.$i.address"),
                    )
                }
                if (emails.size < PortalProfileUpdate.MAX_EMAILS) {
                    AddFieldButton("Adicionar e-mail", modifier = MarginModifier, enabled = !running) { emails.add(PortalEmail(type = "PERSONAL")) }
                }
            }
            addresses.forEachIndexed { i, a ->
                fun update(transform: (PortalAddress) -> PortalAddress) {
                    if (i < addresses.size) addresses[i] = transform(addresses[i])
                }
                FormSection(if (i == 0) "Endereços" else "Endereço ${i + 1}") {
                    FormPicker("Tipo", emailOptions, a.type, { v -> update { it.copy(type = v) } }, enabled = !running)
                    FormTextField("CEP", a.zipCode, { v -> update { it.copy(zipCode = v) } }, keyboardType = KeyboardType.Number, enabled = !running, error = runner.message("addresses.$i.zipCode"))
                    FormTextField("Rua", a.street, { v -> update { it.copy(street = v) } }, enabled = !running, error = runner.message("addresses.$i.street"))
                    FormTextField("Número", a.number, { v -> update { it.copy(number = v) } }, enabled = !running, error = runner.message("addresses.$i.number"))
                    FormTextField("Bairro", a.district, { v -> update { it.copy(district = v) } }, enabled = !running, error = runner.message("addresses.$i.district"))
                    FormTextField("Complemento", a.complement ?: "", { v -> update { it.copy(complement = v) } }, enabled = !running)
                    FormTextField("Cidade", a.city, { v -> update { it.copy(city = v) } }, enabled = !running, error = runner.message("addresses.$i.city"))
                    FormPicker("Estado", ufOptions, a.state, { v -> update { it.copy(state = v) } }, enabled = !running)
                    runner.message("addresses.$i.state")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                    FormTextField("País", a.country, { v -> update { it.copy(country = v) } }, enabled = !running, error = runner.message("addresses.$i.country"))
                    FormButton("Remover endereço", destructive = true, enabled = !running) { if (i < addresses.size) addresses.removeAt(i) }
                }
            }
            if (addresses.size < PortalProfileUpdate.MAX_ADDRESSES) {
                FormSection(if (addresses.isEmpty()) "Endereços" else null) {
                    AddFieldButton("Adicionar endereço", modifier = MarginModifier, enabled = !running) {
                        addresses.add(PortalAddress(type = "PERSONAL", complement = ""))
                    }
                }
            }
        }
    }
    OrvyaDialog(
        visible = confirmDiscard,
        onDismiss = { confirmDiscard = false },
        title = "Descartar as alterações?",
        buttons = listOf(
            DialogButton("Descartar", DialogRole.DESTRUCTIVE) { onClose() },
            DialogButton("Continuar editando", DialogRole.CANCEL),
        ),
    )
}

/**
 * Linha com o botão de remover à direita (no iPhone, deslizar a linha para apagar): o conteúdo ocupa o resto da largura.
 */
@Composable
internal fun RemovableRow(removeLabel: String, enabled: Boolean = true, onRemove: () -> Unit, content: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) { content() }
        ActionIconButton("minus.circle.fill", removeLabel, Modifier.padding(end = 4.dp), tint = Orvya.colors.statusDanger, enabled = enabled, onClick = onRemove)
    }
}
