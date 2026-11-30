package net.orvya.feature.financial

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.financial.data.FinCarnetDetail
import net.orvya.feature.financial.data.FinChargeCustomer
import net.orvya.feature.financial.data.FinChargeDetail
import net.orvya.feature.financial.data.FinChargeFilters
import net.orvya.feature.financial.data.FinChargeHistory
import net.orvya.feature.financial.data.FinChargeItem
import net.orvya.feature.financial.data.FinChargeLabels
import net.orvya.feature.financial.data.FinChargeLinks
import net.orvya.feature.financial.data.FinChargeProvider
import net.orvya.feature.financial.data.FinChargeRow
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.parseLocalDate

/**
 * Cobrança a abrir: o id no provedor (procura nas contas credenciadas), `carnet:<id>` (Efí) ou, vindo da lista, a conta,
 * a linha e o provedor já conhecidos.
 */
internal class ChargeTarget(val rawId: String, val accountId: String?, val row: FinChargeRow? = null, val provider: FinChargeProvider? = null) {
    companion object {
        /** `<accountId>|<id da cobrança>` quando a conta já é conhecida; senão, o id da cobrança. */
        fun parse(id: String): ChargeTarget {
            val parts = id.split("|", limit = 2)
            return if (parts.size == 2) ChargeTarget(parts[1], parts[0]) else ChargeTarget(id, null)
        }
    }
}

/**
 * Detalhe de uma cobrança do escritório (Asaas: dados da linha; Efí: painel do provedor, carnê com parcelas, histórico,
 * itens e anotações), com link de pagamento em QR Code, copiar e as ações do provedor.
 */
@Composable
internal fun ChargeDetailScreen(target: ChargeTarget, onChange: () -> Unit = {}) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val rawId = target.rawId
    var accountId by remember { mutableStateOf<String?>(null) }
    var provider by remember { mutableStateOf<FinChargeProvider?>(null) }
    var row by remember { mutableStateOf<FinChargeRow?>(null) }
    var detail by remember { mutableStateOf<FinChargeDetail?>(null) }
    var carnet by remember { mutableStateOf<FinCarnetDetail?>(null) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var editing by remember { mutableStateOf(false) }
    var invoicing by remember { mutableStateOf(false) }
    var linkingEntry by remember { mutableStateOf(false) }
    var linkingContact by remember { mutableStateOf(false) }
    var action by remember { mutableStateOf<FinChargeBulkAction?>(null) }
    var replicating by remember { mutableStateOf<FinChargeTemplate?>(null) }
    var confirmSettle by remember { mutableStateOf(false) }
    var confirmCancel by remember { mutableStateOf(false) }
    var confirmCancelCarnet by remember { mutableStateOf(false) }
    var noting by remember { mutableStateOf(false) }

    val efi = (provider?.provider ?: detail?.provider ?: carnet?.provider) == "EFI"
    val isCarnetView = carnet != null || rawId.startsWith("carnet:") || (row?.isCarnet ?: false)
    val carnetId = if (rawId.startsWith("carnet:")) rawId.removePrefix("carnet:") else row?.carnet?.id?.raw

    suspend fun findAsaasRow(account: String): FinChargeRow {
        val all = session.finCharges.listAll(account, FinChargeFilters())
        return all.firstOrNull { it.id == rawId } ?: throw ApiError.Server(404, "NOT_FOUND", "Cobrança não encontrada.")
    }

    /** Conta da cobrança: informada, ou a primeira conta credenciada em que a cobrança existe. */
    suspend fun resolveAccount(): String {
        accountId?.let { return it }
        target.accountId?.let { return it }
        val accounts = session.finService.accounts().filter { it.isChargeAccount }
        for (a in accounts) {
            try {
                if (a.chargeProvider == "EFI") {
                    if (rawId.startsWith("carnet:")) session.finCharges.carnet(rawId.removePrefix("carnet:"), a.id) else session.finCharges.detail(rawId, a.id)
                    return a.id
                } else {
                    row = findAsaasRow(a.id)
                    return a.id
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
            }
        }
        throw ApiError.Server(404, "NOT_FOUND", "Cobrança não encontrada nas contas credenciadas.")
    }

    suspend fun load() {
        try {
            val account = resolveAccount()
            accountId = account
            if (provider == null) provider = target.provider
            if (provider == null) {
                provider = try {
                    session.finCharges.provider(account)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Throwable) {
                    null
                }
            }
            if (row == null) row = target.row
            val isEfi = (provider?.provider ?: detail?.provider ?: carnet?.provider) == "EFI"
            val cid = if (rawId.startsWith("carnet:")) rawId.removePrefix("carnet:") else row?.carnet?.id?.raw
            val carnetView = carnet != null || rawId.startsWith("carnet:") || (row?.isCarnet ?: false)
            if (isEfi) {
                if (carnetView && cid != null) {
                    carnet = session.finCharges.carnet(cid, account)
                } else {
                    val d = session.finCharges.detail(rawId, account)
                    detail = d
                    row = d.charge
                }
            } else if (row == null) {
                row = findAsaasRow(account)
            }
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (row == null && carnet == null) error = e else toasts.error(e)
        }
    }
    LaunchedEffect(Unit) { if (row == null && carnet == null) load() }

    suspend fun refreshAfterAction() {
        onChange()
        if (efi) {
            load()
        } else {
            val id = accountId ?: return
            try {
                row = findAsaasRow(id)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
            }
        }
    }

    suspend fun settle() {
        val id = accountId ?: return
        val r = row ?: return
        try {
            session.finCharges.settle(r.id, id)
            toasts.success("Cobrança marcada como paga.")
            refreshAfterAction()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    suspend fun removeCharge() {
        val id = accountId ?: return
        val r = row ?: return
        try {
            session.finCharges.remove(r.id, id)
            toasts.success(if (efi) "Cobrança cancelada." else "Cobrança removida.")
            onChange()
            if (efi && detail?.carnet != null) load() else dismiss()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    suspend fun cancelCarnet() {
        val id = accountId ?: return
        val cid = carnetId ?: return
        try {
            session.finCharges.cancelCarnet(cid, id)
            toasts.success("Carnê cancelado.")
            onChange()
            load()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    fun printBoleto(ids: List<String>) {
        val id = accountId ?: return
        scope.launch { previewer.open { session.finCharges.boletos(id, ids) } }
    }

    val title = when {
        carnet != null -> "Carnê"
        row == null -> "Cobrança"
        detail?.carnet != null -> "Parcela de carnê"
        row?.billingType == "CREDIT_CARD" -> "Link de pagamento"
        efi -> "Boleto"
        else -> "Cobrança"
    }
    val cancelTitle = if (detail?.carnet != null) "Cancelar parcela?" else if (efi) "Cancelar cobrança?" else "Remover esta cobrança?"

    OrvyaScreen(title = title) {
        val c = carnet
        val r = row
        val err = error
        when {
            c != null -> RefreshBox(onRefresh = { load() }) {
                OrvyaForm(Modifier.testTag("financial.carne.detalhe")) {
                    val hasOpen = c.parcels.any { it.canceled != true && it.isOpen }
                    val link = c.links?.view ?: c.links?.pdf
                    FormSection {
                        Header(c.customer?.name ?: r?.customerName ?: "", BR.money(c.value)) { StatusBadge(c.statusLabel, FinTone.carnet(c.status)) }
                        InfoRow("Carnê", "Nº ${c.id.raw}")
                        InfoRow("Parcelas", "${c.paid} de ${c.parcelsCount} pagas")
                        InfoRow("Próximo vencimento", parseLocalDate(c.nextDueDate)?.let { BR.date(it) } ?: "—")
                    }
                    if (link != null && r != null) {
                        PaymentSection(link, r, c.links?.pdf)
                    } else if (link != null) {
                        FormSection("Pagamento") {
                            FinCopyRow("Link do carnê", link, "Link copiado.", "financial.carne.link")
                            FinLinkRow("Visualizar carnê", "safari", link)
                        }
                    }
                    if (access.canWrite) {
                        FormSection("Ações do carnê") {
                            FormButton("Replicar carnê", icon = OrvyaIcon.duplicate) {
                                replicating = FinChargeTemplate("CARNET", c.value, c.parcelsCount, c.items?.firstOrNull()?.name)
                            }
                            if (hasOpen) {
                                if (r != null) FormButton("Enviar por e-mail", icon = "envelope") { action = FinChargeBulkAction.EMAIL }
                                FormButton("Cancelar carnê", destructive = true, icon = "xmark") { confirmCancelCarnet = true }
                            }
                            if (r != null) FormButton("Adicionar anotação", icon = OrvyaIcon.addNote) { noting = true }
                            carnetId?.let { id -> FormButton("Baixar PDF", icon = "arrow.down.doc") { printBoleto(listOf("carnet:$id")) } }
                        }
                    }
                    c.customer?.let { CustomerSection(it, "Carnê", c.createdAt) }
                    FormSection("Parcelas") {
                        c.parcels.forEach { p ->
                            FinPushRow({
                                val id = accountId ?: return@FinPushRow
                                navigator.push {
                                    ChargeDetailScreen(ChargeTarget(p.id, id, p, provider)) {
                                        scope.launch {
                                            load()
                                            onChange()
                                        }
                                    }
                                }
                            }) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text("Parcela ${p.installmentNumber?.raw ?: "—"}", style = Orvya.type.body, color = Orvya.colors.ink)
                                    Text("Vencimento ${BR.date(p.due)} · Nº ${p.id}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                                }
                                Spacer(Modifier.width(8.dp))
                                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(BR.money(p.value), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
                                    StatusBadge(p.stateLabel, if (p.canceled == true) StatusTone.NEUTRAL else FinTone.chargeGroup(p.group))
                                }
                            }
                            RowDivider()
                        }
                    }
                    c.history?.let { HistorySection(it) }
                    c.items?.takeIf { it.isNotEmpty() }?.let { ItemsSection(it, c.value) }
                }
            }
            r != null -> RefreshBox(onRefresh = { load() }) {
                OrvyaForm(Modifier.testTag("financial.cobranca.detalhe")) {
                    val links = detail?.links ?: FinChargeLinks(r.invoiceUrl ?: r.links?.view, r.bankSlipUrl ?: r.links?.pdf)
                    val link = links.view ?: links.pdf ?: r.paymentLink
                    FormSection {
                        Header(r.customerName, BR.money(r.value)) { StatusBadge(r.stateLabel, FinTone.chargeGroup(r.group)) }
                        InfoRow("Nº", r.id)
                        detail?.carnet?.let { p ->
                            val n = p.parcel?.toString() ?: "—"
                            InfoRow("Parcela", p.parcels?.let { "$n de $it" } ?: n)
                        }
                        InfoRow("Vencimento", BR.date(r.due))
                        InfoRow("Emissão", r.created?.let { BR.date(it) })
                        r.paid?.let { InfoRow("Pagamento", BR.date(it)) }
                        InfoRow("Forma de pagamento", r.typeLabel)
                        InfoRow("Descrição", r.description)
                        r.netValue?.let { InfoRow("Valor líquido", BR.money(it)) }
                        r.fine?.value?.takeIf { it.double > 0 }?.let { f ->
                            InfoRow("Multa", if (r.fine?.type == "FIXED") BR.money(f.raw) else "${FinFormat.numberInput(f.double)}%")
                        }
                        r.interestPct?.takeIf { it > 0 }?.let { InfoRow("Juros ao mês", "${FinFormat.numberInput(it)}%") }
                        r.discount?.value?.takeIf { it.double > 0 }?.let { d ->
                            InfoRow("Desconto", if (r.discount?.type == "FIXED") BR.money(d.raw) else "${FinFormat.numberInput(d.double)}%")
                        }
                        val o = r.origin
                        if (o != null) InfoRow("Origem", if (o == "bill") "Gerada por fatura" else "Gerada por lançamento")
                        else if (r.source == "PROVIDER") InfoRow("Origem", "Emitida fora do Orvya")
                        r.invoice?.let { inv ->
                            InfoRow("Nota fiscal", (FinChargeLabels.invoiceStatuses[inv.status] ?: inv.status) + (inv.number?.let { " · nº ${it.raw}" } ?: ""))
                        }
                        val contactId = r.contactId
                        if (contactId != null) {
                            FinRouteRow("Abrir o contato", "", AppRoute.Contact(contactId), icon = "person")
                        } else if (provider?.contactLinks == true) {
                            FinNote("Sem contato vinculado")
                        }
                    }
                    if (link != null) PaymentSection(link, r, links.pdf)
                    detail?.customer?.let { CustomerSection(it, title, detail?.createdAt) }
                    // Ações
                    if (access.canWrite) {
                        FormSection("Ações") {
                            if (efi) {
                                if (r.isOpen) {
                                    FormButton("Marcar como paga", icon = OrvyaIcon.complete) { confirmSettle = true }
                                    FormButton("Alterar vencimento", icon = OrvyaIcon.reschedule) { action = FinChargeBulkAction.DUE_DATE }
                                    if (r.billingType != "CREDIT_CARD") FormButton("Enviar por e-mail", icon = "envelope") { action = FinChargeBulkAction.EMAIL }
                                }
                                FormButton("Adicionar anotação", icon = OrvyaIcon.addNote) { noting = true }
                                if (r.source == "PROVIDER" && r.installment == null && (r.isRemovable || r.group == "RECEIVED" || r.group == "CONFIRMED")) {
                                    FormButton("Vincular a lançamento", icon = "link") { linkingEntry = true }
                                }
                            } else {
                                if (r.isEditable) {
                                    FormButton("Editar cobrança", Modifier.testTag("financial.editar"), icon = OrvyaIcon.edit) { editing = true }
                                } else if (r.origin != null) {
                                    FinNote("Edite pelo lançamento ou fatura de origem.")
                                }
                                if (provider?.capabilities?.allowsInvoices ?: true) {
                                    FormButton(if (r.invoice != null) "Nota fiscal" else "Emitir nota fiscal", icon = "doc.text") { invoicing = true }
                                }
                            }
                            if (r.isPrintable) FormButton("Imprimir boleto", Modifier.testTag("financial.cobranca.boleto"), icon = "printer") { printBoleto(listOf(r.id)) }
                            if (provider?.contactLinks == true) {
                                FormButton(if (r.contactId != null) "Trocar o contato vinculado" else "Vincular ao cadastro de contatos", icon = "person.crop.circle.badge.plus") {
                                    linkingContact = true
                                }
                            }
                            if ((efi && r.isOpen) || (!efi && r.isRemovable)) {
                                FormButton(
                                    if (efi) (if (detail?.carnet != null) "Cancelar parcela" else "Cancelar cobrança") else "Remover cobrança",
                                    Modifier.testTag("financial.excluir"), destructive = true, icon = OrvyaIcon.delete,
                                ) { confirmCancel = true }
                            }
                        }
                    } else if (r.isPrintable) {
                        FormSection { FormButton("Imprimir boleto", icon = "printer") { printBoleto(listOf(r.id)) } }
                    }
                    detail?.history?.let { HistorySection(it) }
                    detail?.items?.takeIf { it.isNotEmpty() }?.let { ItemsSection(it, r.value) }
                }
            }
            err != null -> ErrorStateView(err) { load() }
            else -> LoadingStateView()
        }
        FilePreviewOverlay(previewer)
    }

    val acc = accountId
    val current = row
    OrvyaSheet(visible = editing && acc != null && current != null, onDismiss = { editing = false }) {
        if (acc != null && current != null) {
            FinChargeFormScreen(acc, provider, editing = current) { updated, _ ->
                row = updated
                onChange()
            }
        }
    }
    OrvyaSheet(item = replicating, onDismiss = { replicating = null }) { t ->
        if (acc != null) FinChargeFormScreen(acc, provider, template = t) { _, _ -> onChange() }
    }
    OrvyaSheet(visible = invoicing && acc != null && current != null, onDismiss = { invoicing = false }) {
        // Recarrega a cobrança depois de emitir: a tela seguia com "Emitir nota fiscal" e sem a situação da nota.
        if (acc != null && current != null) FinChargeInvoiceScreen(acc, current) { scope.launch { refreshAfterAction() } }
    }
    OrvyaSheet(visible = linkingEntry && acc != null && current != null, onDismiss = { linkingEntry = false }) {
        if (acc != null && current != null) FinLinkEntryScreen(acc, current) { scope.launch { refreshAfterAction() } }
    }
    OrvyaSheet(visible = linkingContact && acc != null && current != null, onDismiss = { linkingContact = false }) {
        if (acc != null && current != null) FinLinkContactScreen(acc, current) { scope.launch { refreshAfterAction() } }
    }
    OrvyaSheet(item = action, onDismiss = { action = null }) { a ->
        if (acc != null && current != null) {
            FinChargeActionScreen(acc, listOf(current), a, detail?.customer?.email ?: carnet?.customer?.email) { scope.launch { refreshAfterAction() } }
        }
    }
    OrvyaSheet(visible = noting && acc != null && current != null, onDismiss = { noting = false }) {
        if (acc != null && current != null) FinChargeActionScreen(acc, listOf(current), FinChargeBulkAction.NOTE) { scope.launch { refreshAfterAction() } }
    }
    OrvyaDialog(
        visible = confirmSettle, onDismiss = { confirmSettle = false }, title = "Marcar como paga?",
        message = "A Efí registra a baixa manual; nenhum valor é movimentado na conta Efí.",
        buttons = listOf(DialogButton("Marcar como paga") { scope.launch { settle() } }, DialogButton("Cancelar", DialogRole.CANCEL)),
    )
    OrvyaDialog(
        visible = confirmCancel, onDismiss = { confirmCancel = false }, title = cancelTitle,
        message = if (efi) "O boleto deixa de valer. Um boleto já impresso ainda pode ser pago."
        else "A cobrança será cancelada no provedor${if (row?.origin != null) " e o lançamento de origem deixará de ter boleto" else ""}.",
        buttons = listOf(
            DialogButton(cancelTitle.replace("?", ""), DialogRole.DESTRUCTIVE, "confirm.delete") { scope.launch { removeCharge() } },
            DialogButton("Voltar", DialogRole.CANCEL),
        ),
    )
    OrvyaDialog(
        visible = confirmCancelCarnet, onDismiss = { confirmCancelCarnet = false }, title = "Cancelar carnê?",
        message = "As parcelas em aberto deixam de valer. Parcelas pagas não mudam.",
        buttons = listOf(DialogButton("Cancelar carnê", DialogRole.DESTRUCTIVE) { scope.launch { cancelCarnet() } }, DialogButton("Voltar", DialogRole.CANCEL)),
    )
}

@Composable
private fun Header(name: String, value: String, badge: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp)
            .clearAndSetSemantics { contentDescription = "$name, $value" },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(name, style = Orvya.type.headline, color = Orvya.colors.ink)
        Text(value, style = Orvya.type.title2.w(FontWeight.SemiBold).monospacedDigits(), color = Orvya.colors.ink)
        badge()
    }
    RowDivider()
}

@Composable
private fun PaymentSection(link: String, r: FinChargeRow, pdf: String?) {
    val card = r.billingType == "CREDIT_CARD"
    FormSection("Pagamento") {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.Center) { FinQRCode(link, 180.dp) }
        RowDivider()
        FinCopyRow(if (card) "Link de pagamento" else "Link da cobrança", link, "Link copiado.", "financial.cobranca.link")
        FinLinkRow(if (card) "Abrir link de pagamento" else "Visualizar boleto", "safari", link)
        if (pdf != null && pdf != link) FinLinkRow("Baixar PDF", "arrow.down.doc", pdf)
    }
}

@Composable
private fun CustomerSection(c: FinChargeCustomer, type: String, createdAt: String?) {
    FormSection("Dados do cliente") {
        InfoRow("Nome", c.name)
        InfoRow(if ((c.document?.length ?: 0) == 14) "CNPJ" else "CPF", c.document?.let { BR.document(it) })
        InfoRow("Telefone", c.phone?.let { BR.phone(it) })
        InfoRow("E-mail", c.email)
        InfoRow("Endereço", c.address)
        InfoRow("Tipo", type)
        createdAt?.let { InfoRow("Emitido em", FinFormat.providerDateTime(it)) }
    }
}

@Composable
private fun HistorySection(h: List<FinChargeHistory>) {
    FormSection("Histórico") {
        if (h.isEmpty()) FinNote("Nenhum evento registrado")
        h.forEach { e ->
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(e.message, style = Orvya.type.body, color = Orvya.colors.ink)
                Text(FinFormat.providerDateTime(e.at), style = Orvya.type.caption, color = Orvya.colors.graphite)
            }
            RowDivider()
        }
    }
}

@Composable
private fun ItemsSection(items: List<FinChargeItem>, total: String) {
    FormSection("Itens de cobrança") {
        items.forEach { it ->
            FormRow {
                Column(Modifier.weight(1f)) {
                    Text(it.name, style = Orvya.type.body, color = Orvya.colors.ink)
                    Text("${it.amount.raw} × ${BR.money(it.value.double)}", style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
                Text(BR.money(it.value.decimal.multiply(it.amount.decimal)), style = Orvya.type.body.monospacedDigits(), color = Orvya.colors.ink)
            }
        }
        FinTotalRow("Valor total", total, bold = true)
    }
}
