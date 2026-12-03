package net.orvya.feature.platform

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.copyToClipboard
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.TopBarMenuButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.platform.data.OdsignAuditEvent
import net.orvya.feature.platform.data.OdsignCatalog
import net.orvya.feature.platform.data.OdsignConnection
import net.orvya.feature.platform.data.OdsignEnvelopeDetail
import net.orvya.feature.platform.data.OdsignProof
import net.orvya.feature.platform.data.OdsignRecipient
import net.orvya.feature.platform.data.OdsignService
import net.orvya.feature.platform.data.linkValue
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank

// ODSign › Envelope: detalhes conferidos no ODSign a cada abertura (Destinatários, Detalhes, Histórico e Documentos).

@Composable
internal fun OdsignEnvelopeDetailView(id: String) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val dismiss = rememberDismiss()
    val service = remember(session.client) { OdsignService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val center = remember { OdsignActionCenter() }
    val previewer = rememberFilePreviewer()
    val loader = rememberLoader(id) { service.envelope(id) }
    val events = rememberLoader(id, autoLoad = false) { service.events(id) }
    var connection by remember { mutableStateOf<OdsignConnection?>(null) }
    var tab by remember { mutableStateOf(0) }
    var confirmDelete by remember { mutableStateOf(false) }
    val connected = connection?.connected == true

    LaunchedEffect(id) {
        connection = try {
            service.connection()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            null
        }
    }
    // O Histórico carrega na primeira vez que aparece; ao voltar à aba, a trilha é relida.
    LaunchedEffect(tab, connected) {
        if (tab == 2 && connected && events.state !is LoadState.Loading) events.load()
    }

    fun simple(success: String, op: suspend () -> OdsignEnvelopeDetail) {
        scope.launch {
            var updated: OdsignEnvelopeDetail? = null
            if (center.run(toasts, success) { updated = op(); null }) updated?.let { loader.set(it) }
        }
    }

    val detail = loader.value
    OrvyaScreen(
        title = "Envelope",
        actions = if (detail != null) {
            {
                val items = detailActions(
                    detail, center, connected, readOnly,
                    onRestore = { simple("Envelope restaurado.") { service.restore(id) } },
                    onSend = { simple("Envelope enviado para assinatura.") { service.send(id) } },
                    onResend = {
                        scope.launch {
                            var updated: OdsignEnvelopeDetail? = null
                            center.run(toasts, "Envelope reenviado aos destinatários.") {
                                val r = service.resend(id)
                                updated = r
                                r.notice
                            }
                            updated?.let { loader.set(it) }
                        }
                    },
                    onDownload = { scope.launch { center.download(detail.summary, service, previewer) } },
                    onArchive = {
                        scope.launch {
                            var updated: OdsignEnvelopeDetail? = null
                            center.run(toasts, "Documento assinado guardado nos documentos do Orvya.") {
                                updated = service.archive(id).envelope
                                null
                            }
                            updated?.let { loader.set(it) }
                        }
                    },
                    onDelete = { if (detail.summary.voidable) askDelete(center, detail.summary) else confirmDelete = true },
                )
                if (items.isNotEmpty()) TopBarMenuButton("ellipsis", "Mais ações", items, Modifier.testTag("odsign.acoes"))
            }
        } else null,
    ) {
        LoaderView(loader, refreshable = false) { d ->
            net.orvya.core.ui.RefreshBox(onRefresh = {
                loader.load()
                if (events.state !is LoadState.Idle) events.load()
            }) {
                OdsignDetailContent(
                    d, tab, { tab = it }, connected, readOnly, center,
                    events = events.state,
                    onRetryEvents = { events.load() },
                    onDownload = { kind, suffix -> scope.launch { center.download(d.summary, service, previewer, kind, suffix) } },
                    onAskDelete = { if (d.summary.voidable) askDelete(center, d.summary) else confirmDelete = true },
                )
            }
        }
        FilePreviewOverlay(previewer)
    }

    PlatformReasonSheet(
        item = center.voiding,
        onDismiss = { center.voiding = null },
        config = { v ->
            val remove = center.voidAndDelete
            ReasonConfig(
                title = if (remove) "Anular e excluir envelope" else "Anular envelope",
                message = if (remove) {
                    "“${v.subject}” está em curso: para sair do Orvya, ele é anulado antes no ODSign. A anulação não pode ser desfeita; o envelope vai para os Excluídos."
                } else {
                    "“${v.subject}” passa a Anulado e todos os links de assinatura deixam de funcionar. A anulação não pode ser desfeita: para enviar de novo, copie o envelope."
                },
                presets = OdsignCatalog.voidReasons,
                confirmLabel = if (remove) "Anular e excluir envelope" else "Anular envelope",
                destructive = true,
                maxLength = 200,
            )
        },
    ) { v, reason ->
        if (center.voidAndDelete) {
            val ok = center.run(toasts, "Envelope anulado e excluído do Orvya.") { service.delete(v.id, reason).notice }
            // A folha do motivo fecha ao receber `ok`; a tela do envelope fecha junto.
            if (ok) {
                center.voiding = null
                dismiss()
            }
            ok
        } else {
            var updated: OdsignEnvelopeDetail? = null
            val ok = center.run(toasts, "Envelope anulado. Os destinatários já avisados recebem a notificação com o motivo.") {
                updated = service.void(v.id, reason)
                null
            }
            updated?.let { loader.set(it) }
            ok
        }
    }

    var linkLocked by remember { mutableStateOf(false) }
    OrvyaSheet(item = center.linking, onDismiss = { center.linking = null }, dismissEnabled = !linkLocked) { d ->
        key(d.id) {
            OdsignLinkSheet(
                d,
                onSaved = { loader.set(it) },
                onLockChange = { linkLocked = it },
                onClose = {
                    linkLocked = false
                    center.linking = null
                },
            )
        }
    }

    OdsignComposeSheet(seed = center.compose, onDismiss = { center.compose = null }, onCreated = {})

    OrvyaDialog(
        visible = confirmDelete,
        onDismiss = { confirmDelete = false },
        title = "Excluir o envelope?",
        message = detail?.let {
            "“${it.summary.subject}” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar pelo Orvya na web. Na conta ODSign, o envelope continua como está."
        },
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE, "confirm.delete") {
                scope.launch {
                    // A lista do app não filtra mais por situação: o aviso não manda filtrar pelos Excluídos.
                    if (center.run(toasts, "Envelope excluído do Orvya.") { service.delete(id); null }) dismiss()
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

/** Ações do "…" do envelope, nas mesmas regras da lista. */
private fun detailActions(
    d: OdsignEnvelopeDetail,
    center: OdsignActionCenter,
    connected: Boolean,
    readOnly: Boolean,
    onRestore: () -> Unit,
    onSend: () -> Unit,
    onResend: () -> Unit,
    onDownload: () -> Unit,
    onArchive: () -> Unit,
    onDelete: () -> Unit,
): List<MenuItem> = buildList {
    val e = d.summary
    val writable = center.writable(connected, readOnly)
    if (!e.isActive) {
        if (!readOnly) add(MenuItem("Restaurar", icon = OrvyaIcon.reopen, onClick = onRestore))
    } else {
        if (writable && e.status == "created") add(MenuItem("Enviar", icon = "paperplane", testTag = "odsign.enviar", onClick = onSend))
        if (writable && e.inProgress) add(MenuItem("Reenviar", icon = "paperplane", testTag = "odsign.reenviar", onClick = onResend))
    }
    if (connected && e.status == "completed") add(MenuItem("Baixar documento", icon = "arrow.down.doc", onClick = onDownload))
    if (e.isActive) {
        if (writable && e.status == "completed" && e.signedDocumentId == null) {
            add(MenuItem("Salvar nos documentos do Orvya", icon = "archivebox", onClick = onArchive))
        }
        if (!readOnly) {
            add(MenuItem("Copiar", icon = OrvyaIcon.duplicate) { center.compose = OdsignComposeSeed(copyFrom = e.id) })
            add(MenuItem("Vincular contato ou processo", icon = "link") { center.linking = d })
        }
        if (writable && e.voidable) {
            add(MenuItem("Anular", icon = "nosign", destructive = true, testTag = "odsign.anular") {
                center.voidAndDelete = false
                center.voiding = e
            })
        }
        if (center.canDelete(e, connected, readOnly)) {
            add(MenuItem(if (e.voidable) "Anular e excluir" else "Excluir", icon = OrvyaIcon.delete, destructive = true, testTag = "odsign.excluir", onClick = onDelete))
        }
    }
}

@Composable
private fun OdsignDetailContent(
    d: OdsignEnvelopeDetail,
    tab: Int,
    onTab: (Int) -> Unit,
    connected: Boolean,
    readOnly: Boolean,
    center: OdsignActionCenter,
    events: LoadState<List<OdsignAuditEvent>>,
    onRetryEvents: suspend () -> Unit,
    onDownload: (String, String) -> Unit,
    onAskDelete: () -> Unit,
) {
    val e = d.summary
    val c = Orvya.colors
    OrvyaForm {
        FormSection {
            FormRow { Text(e.subject, style = Orvya.type.headline, color = c.ink, maxLines = 3, modifier = Modifier.weight(1f)) }
            FormRow {
                StatusBadge(e.label, tone = PlatformTone.envelope(e.status))
                if (e.deletedAt != null) {
                    Spacer(Modifier.width(8.dp))
                    StatusBadge("Excluído do Orvya", tone = StatusTone.NEUTRAL)
                }
            }
            InfoRow("De", d.sender?.name ?: e.senderName ?: "—")
            PlatformCopyRow("Identificador", e.odsignId, "Identificador copiado.", "odsign.copiarId")
            val expires = e.expiresAt
            if (e.inProgress && expires != null) InfoRow("Expira em", BR.date(expires, SaoPaulo))
            if (e.inProgress && e.waitingFor != null) FormNote("${e.waitingText} · ${e.progress}% concluído", style = Orvya.type.subheadline)
        }
        DetailBanners(d, connected, readOnly, center, onAskDelete)
        FormSection {
            Box(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                SegmentedControl(
                    listOf(ChoiceOption(0, "Destinatários (${d.recipients.size})"), ChoiceOption(1, "Detalhes"), ChoiceOption(2, "Histórico")),
                    tab,
                    onTab,
                    Modifier.testTag("odsign.abas"),
                )
            }
        }
        when (tab) {
            0 -> RecipientsSection(d)
            1 -> DetailsSection(d)
            else -> HistorySection(connected, events, onRetryEvents)
        }
        DocumentsSection(d, connected, onDownload)
    }
}

@Composable
private fun DetailBanners(d: OdsignEnvelopeDetail, connected: Boolean, readOnly: Boolean, center: OdsignActionCenter, onAskDelete: () -> Unit) {
    val e = d.summary
    val deletedAt = e.deletedAt
    if (deletedAt != null) {
        BannerSection(
            "Excluído em ${BR.dateTime(deletedAt, SaoPaulo)}${e.deletedBy?.name?.let { " por $it" } ?: ""}. Fica nos Excluídos até ser restaurado; na conta ODSign, continua como está.",
            StatusTone.NEUTRAL,
            "trash",
        )
    }
    if (d.stale) {
        BannerSection(
            "Mostrando a última versão sincronizada. ${d.staleReason ?: ""}${d.lastSyncedAt?.let { " Sincronizado em ${BR.dateTime(it, SaoPaulo)}." } ?: ""}",
            StatusTone.WARNING,
            "exclamationmark.icloud",
        ) {
            if (d.missing && center.canDelete(e, connected, readOnly)) {
                FormButton("Excluir do Orvya", destructive = true, onClick = onAskDelete)
            }
        }
    }
    when {
        e.status == "voided" -> BannerSection(
            "Envelope anulado. ${d.voidReason ?: "Os links de assinatura deixaram de funcionar."} Para enviar de novo, use Copiar.",
            StatusTone.NEUTRAL,
            "nosign",
        )
        e.status == "declined" -> {
            val declined = d.recipients.firstOrNull { it.status == "declined" }
            BannerSection(
                declined?.let { "${it.name} recusou${it.declineReason?.let { r -> ": $r" } ?: "."}" } ?: "Um destinatário recusou e o envelope foi encerrado.",
                StatusTone.DANGER,
                "xmark.octagon",
            )
        }
        e.status == "correct" -> BannerSection(
            "A correção foi aberta na conta ODSign, e ninguém assina até ela ser enviada por lá. Para desistir do envio, use Anular.",
            StatusTone.WARNING,
            "pencil.and.outline",
        )
        e.status == "created" && e.deletedAt == null -> BannerSection(
            "Rascunho no ODSign: ainda não saiu para ninguém. Use Enviar para mandá-lo aos destinatários.",
            StatusTone.INFO,
            "doc.badge.clock",
        )
    }
}

private data class RecipientStatus(val text: String, val tone: StatusTone)

private fun recipientStatus(r: OdsignRecipient): RecipientStatus {
    val tz = SaoPaulo
    return when (r.status) {
        "signed" -> RecipientStatus("${if (r.type == "viewer") "Visualizado" else "Assinado"} em ${BR.dateTime(r.signedAt, tz)}", StatusTone.SUCCESS)
        "completed" -> RecipientStatus("Cópia entregue${r.signedAt?.let { " em ${BR.dateTime(it, tz)}" } ?: ""}", StatusTone.SUCCESS)
        "declined" -> RecipientStatus("Recusou em ${BR.dateTime(r.declinedAt, tz)}", StatusTone.DANGER)
        "delivered" -> RecipientStatus("Visualizou em ${BR.dateTime(r.deliveredAt, tz)}", StatusTone.INFO)
        "sent" -> RecipientStatus(r.sentAt?.let { "Enviado em ${BR.dateTime(it, tz)}" } ?: "Enviado", StatusTone.NEUTRAL)
        else -> RecipientStatus(r.statusLabel ?: "Aguardando a vez", StatusTone.NEUTRAL)
    }
}

@Composable
private fun RecipientsSection(d: OdsignEnvelopeDetail) {
    val c = Orvya.colors
    FormSection("Destinatários") {
        d.recipients.forEach { r ->
            key(r.id) {
                val st = recipientStatus(r)
                FormRow {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(r.name, style = Orvya.type.headline, color = c.ink, modifier = Modifier.weight(1f, fill = false))
                            if (d.signingOrder) StatusBadge("Ordem ${r.routingOrder}")
                            if (r.current) StatusBadge("Atual", tone = StatusTone.INFO, filled = true)
                        }
                        if (r.type != "signer") Text(r.typeLabel ?: r.type, style = Orvya.type.caption, color = c.graphite)
                        val phone = r.phone
                        val email = r.email
                        if (phone != null && r.channel != "email") {
                            IconLine("message", "${OdsignCatalog.formatPhone(phone)} · ${OdsignCatalog.channelLabel(r.channel) ?: ""}")
                        } else if (email != null) {
                            IconLine("envelope", email)
                        }
                        (r.authLabel ?: OdsignCatalog.authLabel(r.authMethod))?.let { IconLine("checkmark.shield", it) }
                        val codes = listOfNotNull(
                            if (r.hasAccessCode) "Código de acesso para abrir" else null,
                            if (r.smsAuth) "código por SMS para abrir" else null,
                            if (r.whatsappAuth) "código pelo WhatsApp para abrir" else null,
                        )
                        if (codes.isNotEmpty()) Text(codes.joinToString(" · "), style = Orvya.type.caption, color = c.graphite)
                        r.signAsText?.let { Text("Papel: $it", style = Orvya.type.caption, color = c.graphite) }
                        r.taxId?.let { Text("CPF/CNPJ informado: $it", style = Orvya.type.caption, color = c.graphite) }
                        if (r.requireTaxId == true && r.taxId == null && r.status != "signed") {
                            Text("Vai informar o CPF ou o CNPJ antes de assinar", style = Orvya.type.caption, color = c.graphite)
                        }
                        r.declineReason?.let { Text("Motivo da recusa: $it", style = Orvya.type.caption, color = c.statusDanger) }
                        r.privateMessage?.let { Text("Mensagem privada: $it", style = Orvya.type.caption, color = c.graphite) }
                        if (r.attachmentRequests.isNotEmpty()) {
                            Text("Documentos pedidos: ${r.attachmentRequests.joinToString(", ") { it.name }}", style = Orvya.type.caption, color = c.graphite)
                        }
                        r.contact?.let { contact ->
                            RouteLink(AppRoute.Contact(contact.id), Modifier.heightIn(min = 36.dp), chevron = false) {
                                IconLine("person", contact.name ?: "Contato", style = Orvya.type.caption, color = c.brandPrimary)
                            }
                        }
                        StatusBadge(st.text, tone = st.tone)
                    }
                }
            }
        }
        val matter = d.summary.matter
        if (matter != null) {
            LinkRowItem(AppRoute.Matter(matter.id), "folder", matter.title)
        } else if (d.summary.matterRestricted) {
            FormRow { IconLine("folder", "Processo restrito", style = Orvya.type.body, color = c.graphite) }
        }
        d.signedDocument?.let { doc -> LinkRowItem(AppRoute.Document(doc.id), "doc.text", doc.description) }
    }
}

/** Linha que abre um registro pela rota (processo, documento), com a divisória. */
@Composable
private fun LinkRowItem(route: AppRoute, icon: String, title: String) {
    RouteLink(route) {
        Row(Modifier.weight(1f).heightIn(min = 48.dp).padding(start = OrvyaLayout.margin, top = 11.dp, bottom = 11.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(12.dp))
            Text(title, style = Orvya.type.body, color = Orvya.colors.brandPrimary)
        }
    }
    RowDivider()
}

@Composable
private fun DetailsSection(d: OdsignEnvelopeDetail) {
    val context = LocalContext.current
    val e = d.summary
    val tz = SaoPaulo
    FormSection("Detalhes") {
        InfoRow("Assunto", e.subject)
        InfoRow("Remetente", listOfNotNull(d.sender?.name, d.sender?.email).joinToString(" · ").nilIfBlank ?: "—")
        InfoRow("Origem", if (e.origin == "ORVYA") "Enviado pelo Orvya${e.createdBy?.name?.let { " por $it" } ?: ""}" else "Importado da conta ODSign")
        InfoRow("Criado em", d.createdAt?.let { BR.dateTime(it, tz) } ?: "—")
        InfoRow("Enviado em", d.sentAt?.let { BR.dateTime(it, tz) } ?: "—")
        InfoRow("Última alteração", BR.dateTime(e.updatedAt, tz))
        InfoRow("Concluído em", e.completedAt?.let { BR.dateTime(it, tz) })
        InfoRow("Anulado em", d.voidedAt?.let { BR.dateTime(it, tz) })
        InfoRow("Recusado em", d.declinedAt?.let { BR.dateTime(it, tz) })
        InfoRow("Expira em", e.expiresAt?.let { BR.dateTime(it, tz) })
        InfoRow("Ordem de assinatura", if (d.signingOrder) "Sim (na vez: ordem ${d.currentRoutingOrder})" else "Não")
        InfoRow(
            "Lembretes",
            if (d.remindersEnabled) "A partir de ${d.reminderDelayDays ?: "—"} dia(s), a cada ${d.reminderFrequencyDays ?: "—"} dia(s)" else "Desligados",
        )
        InfoRow("Validade", if (d.expirationEnabled) "${d.expireAfterDays ?: "—"} dias (aviso ${d.expireWarnDays ?: "—"} dia(s) antes)" else "Sem validade")
        InfoRow("Motivo da anulação", d.voidReason)
        d.message?.let { message ->
            FormRow {
                Column(Modifier.weight(1f)) {
                    Text("Mensagem", style = Orvya.type.body, color = Orvya.colors.graphite)
                    Text(message, style = Orvya.type.body, color = Orvya.colors.ink)
                }
            }
        }
        d.originalSha256?.let { InfoRow("SHA-256 do original", it) }
        d.finalSha256?.let { sha ->
            InfoRow("SHA-256 do documento assinado", sha)
            FormButton("Verificar a autenticidade") { openUrl(context, "https://app.odsign.com.br/verificar") }
        }
        if (e.status == "completed") {
            ProofRow("Carimbo do tempo", d.timestampProof)
            ProofRow("Selo ICP-Brasil", d.sealProof)
        }
    }
}

@Composable
private fun ProofRow(label: String, p: OdsignProof?) {
    val c = Orvya.colors
    FormRow {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(label, style = Orvya.type.body, color = c.graphite)
            if (p != null) {
                if (p.issued) {
                    StatusBadge(BR.dateTime(p.issuedAt, SaoPaulo), tone = StatusTone.SUCCESS)
                } else {
                    StatusBadge(if (p.status == "failed") "Falhou" else "Pendente", tone = if (p.status == "failed") StatusTone.DANGER else StatusTone.WARNING)
                }
                p.authority?.let { a -> Text("$a${p.issuerName?.let { " · $it" } ?: ""}", style = Orvya.type.caption, color = c.graphite) }
                p.serial?.let { Text("Série $it", style = Orvya.type.caption, color = c.graphite) }
                p.lastError?.let { Text(it, style = Orvya.type.caption, color = c.statusDanger) }
            } else {
                Text("Não emitido", style = Orvya.type.subheadline, color = c.ink)
            }
        }
    }
}

@Composable
private fun HistorySection(connected: Boolean, events: LoadState<List<OdsignAuditEvent>>, onRetry: suspend () -> Unit) {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    val c = Orvya.colors
    FormSection("Histórico") {
        if (!connected) {
            FormNote("Reconecte a conta ODSign para consultar a trilha de auditoria.")
        } else when (events) {
            LoadState.Idle, LoadState.Loading -> FormRow { Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { ProgressSpinner() } }
            is LoadState.Failed -> ErrorStateView(events.error, retry = onRetry)
            is LoadState.Loaded -> {
                if (events.value.isEmpty()) FormNote("Nenhum evento registrado")
                events.value.forEach { ev ->
                    key(ev.id) {
                        // Só copiar: o compartilhar do histórico saiu a pedido do dono do produto (30/11/2026).
                        ListRow(
                            actions = listOf(
                                MenuItem("Copiar evento", icon = OrvyaIcon.copy) {
                                    copyToClipboard(context, eventText(ev))
                                    toasts.success("Evento copiado.")
                                },
                            ),
                        ) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(ev.actionLabel ?: ev.action ?: "Evento", style = Orvya.type.headline, color = c.ink)
                                ev.description?.let { Text(it, style = Orvya.type.subheadline, color = c.ink) }
                                Text(
                                    listOf(
                                        BR.dateTime(ev.createdAt, SaoPaulo), ev.actorName, ev.actorEmail,
                                        ev.source?.let { OdsignCatalog.sourceLabel[it] ?: it }, ev.ip,
                                    ).mapNotNull { it.nilIfBlank }.joinToString(" · "),
                                    style = Orvya.type.caption,
                                    color = c.graphite,
                                )
                            }
                        }
                        RowDivider()
                    }
                }
            }
        }
    }
}

private fun eventText(ev: OdsignAuditEvent): String =
    listOf(BR.dateTime(ev.createdAt, SaoPaulo), ev.actionLabel ?: ev.action, ev.description, ev.actorName, ev.actorEmail, ev.ip)
        .mapNotNull { it.nilIfBlank }.joinToString(" · ")

@Composable
private fun DocumentsSection(d: OdsignEnvelopeDetail, connected: Boolean, onDownload: (String, String) -> Unit) {
    val e = d.summary
    val c = Orvya.colors
    FormSection("Documentos") {
        if (e.status == "completed" && connected) {
            OdsignCatalog.downloads.filter { it.kind != "certificate" || d.hasCertificate || d.packageProof }.forEach { item ->
                FormRow(Modifier.testTag("odsign.baixar.${item.kind}"), onClick = { onDownload(item.kind, item.suffix) }) {
                    Column(Modifier.weight(1f)) {
                        IconLine("arrow.down.doc", item.label, style = Orvya.type.body, color = c.brandPrimary)
                        item.hint?.let { Text(it, style = Orvya.type.caption, color = c.graphite) }
                    }
                }
            }
        } else {
            d.documents.forEach { doc ->
                key(doc.id) {
                    FormRow {
                        IconLine("doc", doc.name, Modifier.weight(1f), style = Orvya.type.body)
                        val meta = listOfNotNull(doc.pages?.let { "$it pág." }, doc.size?.let { BR.fileSize(it) }).joinToString(" · ")
                        if (meta.isNotEmpty()) {
                            Spacer(Modifier.width(8.dp))
                            Text(meta, style = Orvya.type.caption, color = c.graphite)
                        }
                    }
                }
            }
            FormNote(
                if (e.status in listOf("declined", "voided", "expired")) "Este envelope não terá documento assinado."
                else "O documento assinado fica disponível quando todos concluírem.",
                style = Orvya.type.footnote,
            )
        }
    }
}

/** Vínculos do envelope no Orvya: contato, processo e o arquivamento automático do PDF assinado. */
@Composable
private fun OdsignLinkSheet(
    detail: OdsignEnvelopeDetail,
    onSaved: (OdsignEnvelopeDetail) -> Unit,
    onLockChange: (Boolean) -> Unit,
    onClose: () -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    var contact by remember { mutableStateOf(detail.summary.contact?.let { SuggestOption(it.id, it.name ?: "Contato") }) }
    var matter by remember { mutableStateOf(detail.summary.matter?.let { SuggestOption(it.id, it.title) }) }
    var autoArchive by remember { mutableStateOf(detail.autoArchive) }
    LaunchedEffect(runner.isRunning) { onLockChange(runner.isRunning) }

    fun save() {
        val service = OdsignService(session.client)
        val contactValue = linkValue(contact?.id)
        val matterValue = if (detail.summary.matterRestricted && matter == null) null else linkValue(matter?.id)
        val archive = autoArchive
        scope.launch {
            var updated: OdsignEnvelopeDetail? = null
            if (runner.run { updated = service.link(detail.id, contactValue, matterValue, archive) }) {
                updated?.let(onSaved)
                toasts.success("Vínculos do envelope atualizados.")
                onClose()
            }
        }
    }

    OrvyaScreen(
        title = "Vincular no Orvya",
        navigationIcon = NavIcon.Close("Cancelar") { if (!runner.isRunning) onClose() },
        bottomBar = { BottomAction("Salvar vínculos", loading = runner.isRunning, testTag = "platform.salvar") { save() } },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            FormSection(footer = if (detail.summary.matterRestricted) "O envelope está vinculado a um processo que você não pode ver; ele continua vinculado." else null) {
                EntityPicker("Contato", SuggestType.CONTACT, contact, { contact = it })
                EntityPicker("Processo ou caso", SuggestType.MATTER, matter, { matter = it })
            }
            FormSection {
                FormToggle("Ao concluir, guardar o documento assinado no contato ou no processo", autoArchive, { autoArchive = it })
            }
            detail.signedDocument?.let { doc -> BannerSection("Documento assinado já guardado: ${doc.description}", StatusTone.SUCCESS, "checkmark") }
            runner.error?.let { err -> FormSection { FieldErrorText(err.userMessage, Modifier.padding(horizontal = OrvyaLayout.margin)) } }
        }
    }
}
