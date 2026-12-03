package net.orvya.feature.account

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.LabeledRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.InvoiceFilter
import net.orvya.feature.account.data.PlanService
import net.orvya.feature.account.data.SubscriptionCancelResult
import net.orvya.feature.account.data.SubscriptionInvoice
import net.orvya.feature.account.data.SubscriptionOverview
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.OfficeAction
import net.orvya.kit.SaoPaulo
import net.orvya.kit.can
import net.orvya.kit.nilIfBlank

/**
 * Plano de uso (só `plan.manage`): situação da assinatura e do teste, limites e uso, e as faturas em consulta. Sem preços,
 * contratação, troca de plano, reativação ou pagamento no app (regra das lojas): esses passos ficam no Orvya pelo navegador,
 * sem link a partir do app.
 */
@Composable
internal fun PlanUsageScreen() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { PlanService(session.client) }
    val allowed = session.member?.can(OfficeAction.PLAN_MANAGE) == true
    var filter by remember { mutableStateOf(InvoiceFilter.ALL) }
    var search by remember { mutableStateOf("") }
    var showCancel by remember { mutableStateOf(false) }
    var confirmUndoChange by remember { mutableStateOf(false) }
    val runner = rememberActionRunner()
    val loader = rememberLoader(autoLoad = false) { service.overview() }
    val invoices = rememberLoader(autoLoad = false) { service.invoices() }

    suspend fun load() {
        loader.load()
        invoices.load()
    }
    LaunchedEffect(allowed) { if (allowed) load() }
    val status = loader.value?.subscription?.status
    LaunchedEffect(status) {
        // Como o web: enquanto aguarda o pagamento, a situação é consultada de novo a cada 10 s.
        while (loader.value?.subscription?.status == "PENDING_PAYMENT") {
            delay(10_000)
            load()
        }
    }

    if (!allowed) {
        OrvyaScreen(title = "Plano de uso") {
            EmptyStateView("Acesso restrito", "Somente administradores do escritório consultam o plano de uso.", icon = "lock")
        }
        return
    }
    OrvyaScreen(
        title = "Plano de uso",
        search = if (loader.value != null) ScreenSearch(search, { search = it }, "Buscar fatura") else null,
    ) {
        LoaderView(loader, refreshable = false) { o ->
            RefreshBox(onRefresh = { load() }) {
                PlanUsageList(o, invoices.value, invoices.error, filter, { filter = it }, search, runner.isRunning, { scope.launch { invoices.load() } },
                    onCancel = { showCancel = true }, onUndoChange = { confirmUndoChange = true })
            }
        }
    }
    OrvyaSheet(visible = showCancel, onDismiss = { showCancel = false }) {
        PlanCancelSheet { scope.launch { load() } }
    }
    OrvyaDialog(
        visible = confirmUndoChange,
        onDismiss = { confirmUndoChange = false },
        title = "Cancelar a mudança agendada?",
        message = "O plano e o ciclo atuais continuam na renovação.",
        buttons = listOf(
            DialogButton("Cancelar mudança", DialogRole.DESTRUCTIVE) {
                scope.launch {
                    val ok = runner.perform(toasts, "Mudança agendada cancelada.") { service.cancelScheduledChange() }
                    if (ok) load()
                }
            },
            DialogButton("Manter", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun PlanUsageList(
    o: SubscriptionOverview,
    invoices: List<SubscriptionInvoice>?,
    invoicesError: Throwable?,
    filter: InvoiceFilter,
    onFilter: (InvoiceFilter) -> Unit,
    search: String,
    running: Boolean,
    retryInvoices: () -> Unit,
    onCancel: () -> Unit,
    onUndoChange: () -> Unit,
) {
    val session = LocalSession.current
    val navigator = LocalNavigator.current
    val tz = session.me?.timeZone ?: SaoPaulo
    OrvyaForm(Modifier.testTag("account.lista")) {
        if (o.mode == "SIMULATED" || o.mode == "SANDBOX") {
            Box(Modifier.padding(horizontal = OrvyaLayout.margin).padding(top = 12.dp)) {
                BannerView(
                    if (o.mode == "SIMULATED") "Ambiente de demonstração: as faturas são simuladas." else "Ambiente sandbox: as faturas são de teste.",
                    tone = StatusTone.INFO,
                    icon = "testtube.2",
                )
            }
        }
        if (o.tenant.readOnly) {
            Box(Modifier.padding(horizontal = OrvyaLayout.margin).padding(top = 12.dp)) {
                BannerView("O escritório está em modo somente leitura. A regularização da assinatura é feita no Orvya pelo navegador.", tone = StatusTone.WARNING, icon = "lock")
            }
        }
        o.overdueInvoice?.let { overdue ->
            FormSection {
                FormRow(onClick = { navigator.push { InvoiceDetailScreen(overdue.id, overdue) } }) {
                    Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(
                        "Fatura vencida em ${BR.date(overdue.dueDate, SaoPaulo)}: ${overdue.title}.",
                        style = Orvya.type.subheadline,
                        color = Orvya.colors.statusDanger,
                        modifier = Modifier.weight(1f),
                    )
                    Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                }
            }
        }
        SubscriptionSection(o, tz, running, onCancel, onUndoChange)
        FormSection("Limites e uso") {
            UsageRow("Usuários", o.usage.users, o.limits.maxUsers)
            UsageRow("Processos monitorados", o.usage.monitoredLawsuits, o.limits.monitoredLawsuits)
            val suspended = o.usage.suspendedMonitorings
            if (suspended != null && suspended > 0) LabeledRow("Monitoramentos suspensos", BR.integer(suspended))
            UsageRow("Nomes de publicação", o.usage.publicationNames, o.limits.publicationNames)
        }
        FormSection("Faturas") {
            SegmentedControl(
                InvoiceFilter.entries.map { ChoiceOption(it, it.label) },
                filter,
                onFilter,
                Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp),
            )
            when {
                invoices != null -> {
                    val shown = filter.apply(invoices, search)
                    if (shown.isEmpty()) FormText(if (invoices.isEmpty()) "Nenhuma fatura." else "Nenhuma fatura encontrada.", color = Orvya.colors.graphite)
                    shown.forEach { i ->
                        FormRow(Modifier.testTag("plan.invoice.${i.id}"), onClick = { navigator.push { InvoiceDetailScreen(i.id, i) } }) {
                            Column(Modifier.weight(1f)) {
                                Text(i.title, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Text(
                                    "Vencimento ${BR.date(i.dueDate, SaoPaulo)}${i.paidAt?.let { " · pago em ${BR.date(it, tz)}" } ?: ""}",
                                    style = Orvya.type.caption,
                                    color = Orvya.colors.graphite,
                                )
                            }
                            Spacer(Modifier.width(8.dp))
                            StatusBadge(i.statusLabel, invoiceTone(i.status))
                            Spacer(Modifier.width(6.dp))
                            Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                        }
                    }
                }
                invoicesError != null -> InlineRetryRow(invoicesError) { retryInvoices() }
                else -> LoadingRow()
            }
        }
    }
}

@Composable
private fun SubscriptionSection(o: SubscriptionOverview, tz: ZoneId, running: Boolean, onCancel: () -> Unit, onUndoChange: () -> Unit) {
    val s = o.subscription
    if (s == null) {
        FormSection("Sua assinatura") {
            LabeledRow("Situação", if (o.tenant.status == "TRIAL") "Teste grátis" else o.tenant.status)
            o.tenant.trialDaysLeft?.let { LabeledRow("Dias restantes do teste", it.toString()) }
        }
        return
    }
    FormSection("Sua assinatura", footer = "Contratação, troca de plano e pagamento das faturas são feitos no Orvya pelo navegador.") {
        LabeledContentRow("Situação") { StatusBadge(s.statusLabel, subscriptionTone(s.status)) }
        LabeledRow("Plano", s.plan.name)
        LabeledRow("Ciclo", s.cycleLabel)
        if (s.isComplimentary) LabeledRow("Cobrança", "Assinatura de cortesia")
        val cancelAt = s.cancelAt
        when {
            s.status == "TRIAL" -> {
                LabeledRow("Fim do teste", o.tenant.trialEndsAt?.let { BR.date(it, tz) } ?: "A definir")
                o.tenant.trialDaysLeft?.let { LabeledRow("Dias restantes", it.toString()) }
            }
            cancelAt != null -> LabeledRow("Acesso até", BR.date(cancelAt, tz))
            s.status == "CANCELED" -> LabeledRow("Cancelada em", BR.date(s.canceledAt, tz))
            s.status == "PENDING_PAYMENT" -> LabeledRow("Próxima renovação", "Após pagamento")
            else -> LabeledRow("Próxima renovação", s.currentPeriodEnd?.let { BR.date(it, tz) } ?: "A definir")
        }
        val start = s.currentPeriodStart
        if (start != null && s.status != "PENDING_PAYMENT") {
            LabeledRow("Período", "${BR.date(start, tz)} a ${BR.date(s.currentPeriodEnd, tz)}")
        }
        if (s.status == "PENDING_PAYMENT") {
            FormText(
                if (o.openInvoice != null) "A contratação foi registrada. A primeira fatura precisa ser paga para ativar o plano."
                else "A primeira fatura está sendo preparada. A situação é atualizada automaticamente.",
                style = Orvya.type.footnote,
                color = Orvya.colors.graphite,
            )
        }
        if (s.cancelScheduled && cancelAt != null) {
            FormText("Cancelamento agendado: o acesso continua até ${BR.date(cancelAt, tz)}.", style = Orvya.type.footnote, color = Orvya.colors.statusWarning)
        }
        if (s.hasScheduledChange) {
            FormText(
                "Mudança agendada: ${s.pendingPlan?.name ?: s.plan.name} · ${SubscriptionOverview.cycleLabel(s.pendingCycle ?: s.cycle)} a partir de ${BR.date(s.pendingChangeAt, tz)}.",
                style = Orvya.type.footnote,
            )
            FormButton("Cancelar mudança agendada", Modifier.testTag("plan.undoChange"), enabled = !running) { onUndoChange() }
        }
        if (s.canCancel) {
            FormButton("Cancelar assinatura", Modifier.testTag("plan.cancel"), destructive = true) { onCancel() }
        }
    }
}

@Composable
private fun UsageRow(label: String, used: Int, max: Double?) {
    val ratio = SubscriptionOverview.ratio(used, max)
    LabeledRow(label, max?.let { "${BR.integer(used)} de ${BR.integer(it.toInt())}" } ?: BR.integer(used), divider = ratio == null)
    if (ratio != null) {
        Column(Modifier.fillMaxWidth()) {
            Box(
                Modifier.padding(start = OrvyaLayout.margin, end = OrvyaLayout.margin, bottom = 12.dp).fillMaxWidth().height(4.dp)
                    .clip(CircleShape).background(Orvya.colors.soft).semantics { contentDescription = label },
            ) {
                Box(Modifier.fillMaxWidth(ratio.toFloat()).height(4.dp).background(if (ratio >= 0.9) Orvya.colors.statusWarning else Orvya.colors.brandPrimary))
            }
            net.orvya.core.ui.RowDivider()
        }
    }
}

internal fun subscriptionTone(status: String): StatusTone = when (status) {
    "ACTIVE" -> StatusTone.SUCCESS
    "TRIAL" -> StatusTone.INFO
    "PENDING_PAYMENT", "PAST_DUE" -> StatusTone.WARNING
    "SUSPENDED", "CANCELED" -> StatusTone.DANGER
    else -> StatusTone.NEUTRAL
}

internal fun invoiceTone(status: String): StatusTone = when (status) {
    "CONFIRMED", "RECEIVED", "RECEIVED_IN_CASH" -> StatusTone.SUCCESS
    "PENDING", "AWAITING_RISK_ANALYSIS" -> StatusTone.WARNING
    "OVERDUE" -> StatusTone.DANGER
    else -> StatusTone.NEUTRAL
}

/** Motivo* e detalhes (até 1000). O cancelamento vale no fim do período. */
@Composable
private fun PlanCancelSheet(onDone: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var reason by remember { mutableStateOf("") }
    var detail by remember { mutableStateOf("") }
    OrvyaScreen(
        title = "Cancelar assinatura",
        navigationIcon = NavIcon.Close("Voltar") { if (!runner.isRunning) dismiss() },
        bottomBar = {
            BottomAction(
                "Cancelar assinatura",
                destructive = true,
                enabled = reason.isNotEmpty() && detail.length <= 1000,
                loading = runner.isRunning,
                testTag = "account.salvar",
            ) {
                scope.launch {
                    var result: SubscriptionCancelResult? = null
                    val ok = runner.run { result = PlanService(session.client).cancel(reason, detail) }
                    if (ok) {
                        val tz = session.me?.timeZone ?: SaoPaulo
                        toasts.success(result?.cancelAt?.let { "Cancelamento agendado. O acesso continua até ${BR.date(it, tz)}." } ?: "Assinatura cancelada.")
                        session.refresh()
                        onDone()
                        dismiss()
                    } else {
                        val e = runner.error
                        if (e != null && e.fieldMessages.isEmpty()) toasts.error(e.userMessage)
                    }
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection(footer = "O cancelamento vale no fim do período já pago. Até lá, o escritório continua com acesso.") {
                FormPicker(
                    "Motivo",
                    listOf(ChoiceOption("", "Selecione")) + SubscriptionOverview.cancelReasons.map { ChoiceOption(it, it) },
                    reason,
                    { reason = it },
                    Modifier.testTag("plan.cancel.reason"),
                )
                runner.message("reason")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                FormMultilineField("Detalhes", detail, { detail = it }, error = runner.message("detail"))
            }
        }
    }
}

/** Fatura do plano em consulta (sem valor nem link de pagamento). */
@Composable
internal fun InvoiceDetailScreen(id: String, initial: SubscriptionInvoice? = null) {
    val session = LocalSession.current
    val tz = session.me?.timeZone ?: SaoPaulo
    val allowed = session.member?.can(OfficeAction.PLAN_MANAGE) == true
    val loader = rememberLoader(id, autoLoad = false) { PlanService(session.client).invoice(id) }
    LaunchedEffect(id) {
        if (!allowed) return@LaunchedEffect
        if (initial != null && loader.value == null) loader.set(initial) else loader.load()
    }
    OrvyaScreen(title = "Fatura") {
        if (!allowed) {
            ErrorStateView(ApiError.Server(403, "FORBIDDEN", "Somente administradores do escritório consultam as faturas do plano."))
            return@OrvyaScreen
        }
        LoaderView(loader) { i ->
            OrvyaForm {
                FormSection {
                    LabeledRow("Descrição", i.title)
                    LabeledRow("Tipo", i.kindLabel)
                    LabeledRow("Vencimento", BR.date(i.dueDate, SaoPaulo))
                    LabeledContentRow("Situação") { StatusBadge(i.statusLabel, invoiceTone(i.status)) }
                    InfoRow("Forma", i.billingTypeLabel)
                    InfoRow("Pago em", i.paidAt?.let { BR.dateTime(it, tz) })
                    InfoRow("Cancelada em", i.canceledAt?.let { BR.dateTime(it, tz) })
                    InfoRow("Emissão", i.issuanceLabel)
                    InfoRow("Criada em", i.createdAt?.let { BR.dateTime(it, tz) })
                }
                i.failureReason.nilIfBlank?.let { reason -> FormSection("Observação") { FormText(reason) } }
                if (i.simulated == true) {
                    FormSection { FormText("Fatura simulada (ambiente de demonstração).", style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                }
                if (i.isOpen) {
                    FormSection { FormText("O pagamento das faturas do Orvya é feito pelo navegador, no Plano de uso.", style = Orvya.type.footnote, color = Orvya.colors.graphite) }
                }
            }
        }
    }
}
