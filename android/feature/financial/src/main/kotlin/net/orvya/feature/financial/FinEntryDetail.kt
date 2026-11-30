package net.orvya.feature.financial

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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.RouteLink
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.LabeledContentRow
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.sfIcon
import net.orvya.feature.financial.data.FinAttachment
import net.orvya.feature.financial.data.FinChargeResult
import net.orvya.feature.financial.data.FinEntry
import net.orvya.kit.BR

/** Linha "rótulo — valor" que abre um registro de outro grupo pela rota (processo, contato). */
@Composable
internal fun FinRouteRow(label: String, value: String, route: AppRoute, icon: String? = null) {
    RouteLink(route, Modifier.heightIn(min = 48.dp)) {
        Row(Modifier.padding(start = OrvyaLayout.margin, top = 11.dp, bottom = 11.dp).weight(1f), verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) {
                Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(12.dp))
            }
            Text(label, style = Orvya.type.body, color = Orvya.colors.ink)
            Spacer(Modifier.width(12.dp))
            Text(
                value, style = Orvya.type.body, color = Orvya.colors.brandPrimary, textAlign = TextAlign.End, maxLines = 2,
                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(end = OrvyaLayout.margin),
            )
        }
    }
    RowDivider()
}

/** Detalhe do lançamento (painel `?entry=` do web): dados, cobrança, anexos e ações. */
@Composable
internal fun FinEntryDetailScreen(entryId: String, lookups: FinLookups, onChange: () -> Unit = {}) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val access = rememberFinAccess()
    val dismiss = rememberDismiss()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    val loader = rememberLoader(entryId) { session.finService.entry(entryId) }
    var editing by remember { mutableStateOf(false) }
    var settling by remember { mutableStateOf(false) }
    var unsettling by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<FinEntry?>(null) }
    var showCharge by remember { mutableStateOf<FinChargeResult?>(null) }
    var uploading by remember { mutableStateOf(false) }
    var removingAttachment by remember { mutableStateOf<FinAttachment?>(null) }

    suspend fun settle(date: LocalDate, accountId: String?): Boolean = try {
        loader.set(session.finService.settleEntry(entryId, date, accountId))
        toasts.success("Baixa registrada.")
        onChange()
        lookups.reloadAccounts(session)
        true
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        toasts.error(e)
        false
    }

    suspend fun unsettle() {
        try {
            loader.set(session.finService.unsettleEntry(entryId))
            toasts.success("Baixa desfeita.")
            onChange()
            lookups.reloadAccounts(session)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        }
    }

    suspend fun remove(e: FinEntry, deleteScope: String) {
        try {
            session.finService.deleteEntry(e.id, deleteScope)
            toasts.success("O lançamento foi excluído.")
            onChange()
            lookups.reloadAccounts(session)
            dismiss()
        } catch (ex: CancellationException) {
            throw ex
        } catch (ex: Throwable) {
            toasts.error(ex)
        }
    }

    suspend fun upload(picked: List<net.orvya.core.files.PickedFile>) {
        uploading = true
        try {
            loader.set(session.finService.addEntryAttachments(entryId, picked.map { it.finUpload }))
            toasts.success("Arquivo(s) anexado(s).")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            uploading = false
        }
    }

    suspend fun removeAttachment(att: FinAttachment) {
        val id = att.id ?: return
        try {
            loader.set(session.finService.deleteEntryAttachment(entryId, id))
            toasts.success("Documento excluído.")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
            loader.load()
        }
    }

    val title = loader.value?.let { if (it.isIn) "Entrada" else "Saída" } ?: "Lançamento"
    OrvyaScreen(title = title) {
        LoaderView(loader, Modifier.testTag("financial.detalhe")) { e ->
            OrvyaForm {
                FormSection {
                    Text(
                        e.description, style = Orvya.type.headline, color = Orvya.colors.ink, maxLines = 3, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
                    )
                    RowDivider()
                    LabeledContentRow("Valor") {
                        Text(
                            BR.money(e.value), style = Orvya.type.title3.w(FontWeight.SemiBold).monospacedDigits(),
                            color = if (e.isIn) Orvya.colors.statusSuccess else Orvya.colors.statusDanger,
                        )
                    }
                    LabeledContentRow("Situação") { StatusBadge(e.statusLabel, FinTone.entry(e.status)) }
                    InfoRow("Vencimento", BR.date(e.dueDate))
                    e.settledAt?.let { InfoRow(if (e.isIn) "Recebida em" else "Paga em", BR.date(it)) }
                    InfoRow(if (e.isIn) "Recebida de" else "Paga para", e.counterpart?.name ?: "—")
                    InfoRow("Conta", e.account?.name ?: lookups.account(e.accountId)?.name)
                    InfoRow("Tipo", e.kindLabel)
                    InfoRow("Categoria", e.category?.name)
                    InfoRow("Centro de custo", e.costCenter?.name ?: "—")
                    InfoRow("Número do documento", e.documentNumber)
                    e.matter?.let { m -> FinRouteRow("Processo", m.title ?: "Processo", AppRoute.Matter(m.id)) }
                    e.bill?.let { InfoRow("Fatura", "Nº ${it.number}") }
                    if (e.recurrenceGroupId != null) InfoRow("Recorrência", "Mensal")
                }
                if (e.transfer) {
                    FormSection { FinBanner("Transferências são sempre realizadas. Para alterar a transferência, exclua-a e crie outra.", StatusTone.NEUTRAL, "info") }
                }
                if (e.billId != null) {
                    FormSection { FinBanner("Lançamento gerado por uma fatura. A baixa segue as regras da fatura vinculada.", StatusTone.NEUTRAL, "info") }
                }
                e.charge?.let { FinChargeInfoSection(it) }

                FormSection("Anexos do lançamento", footer = if (access.canWrite) "Os anexos são salvos na hora." else null) {
                    (e.attachments ?: emptyList()).forEach { att ->
                        ListRow(
                            onClick = { scope.launch { previewer.open { session.finService.downloadEntryAttachment(e.id, att.index, att.name) } } },
                            actions = if (access.canWrite && att.id != null) {
                                listOf(MenuItem("Excluir", icon = OrvyaIcon.delete, destructive = true) { removingAttachment = att })
                            } else {
                                emptyList()
                            },
                        ) {
                            Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(16.dp))
                            Text(att.name, style = Orvya.type.body, color = Orvya.colors.brandPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        }
                        RowDivider()
                    }
                    if (access.canWrite) {
                        if (uploading) {
                            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                ProgressSpinner()
                                Spacer(Modifier.width(10.dp))
                                Text("Enviando documentos…", style = Orvya.type.body, color = Orvya.colors.graphite)
                            }
                        } else {
                            Column(Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp)) {
                                AttachmentPicker(emptyList(), { picked -> if (picked.isNotEmpty()) scope.launch { upload(picked) } }, label = "Anexar documentos")
                            }
                        }
                    }
                }

                if (access.canWrite) {
                    FormSection {
                        if (!e.transfer) {
                            FormButton(
                                if (e.settled) "Desfazer baixa" else if (e.isIn) "Marcar como recebida" else "Marcar como paga",
                                Modifier.testTag("financial.baixar"),
                                icon = if (e.settled) OrvyaIcon.reopen else OrvyaIcon.complete,
                            ) { if (e.settled) unsettling = true else settling = true }
                            FormButton("Editar", Modifier.testTag("financial.editar"), icon = OrvyaIcon.edit) { editing = true }
                        }
                        // Habilitado também no lançamento de fatura: o toque explica que a exclusão é pela fatura.
                        FormButton("Excluir", Modifier.testTag("financial.excluir"), destructive = true, icon = OrvyaIcon.delete) {
                            if (e.billId != null) {
                                toasts.error("Este lançamento foi gerado por uma fatura. Cancele a fatura em Faturas.")
                            } else {
                                deleting = e
                            }
                        }
                    }
                }
            }
        }
        FilePreviewOverlay(previewer)
    }

    val current = loader.value
    OrvyaSheet(visible = editing && current != null, onDismiss = { editing = false }) {
        current?.let { e ->
            FinEntryFormScreen(e.direction, e, lookups) {
                scope.launch {
                    loader.load()
                    onChange()
                }
            }
        }
    }
    OrvyaSheet(visible = settling && current != null, onDismiss = { settling = false }) {
        current?.let { e ->
            FinSettleScreen(
                if (e.isIn) "Marcar como recebida" else "Marcar como paga",
                if (e.isIn) "Confirmar recebimento" else "Confirmar pagamento",
                e.accountId, lookups.activeAccounts,
            ) { date, accountId -> settle(date, accountId) }
        }
    }
    OrvyaSheet(item = showCharge, onDismiss = { showCharge = null }) { FinChargeResultScreen(it) }
    FinEntryDeleteDialog(deleting, onDismiss = { deleting = null }) { e, s -> scope.launch { remove(e, s) } }
    OrvyaDialog(
        visible = unsettling,
        onDismiss = { unsettling = false },
        title = "Desfazer baixa deste lançamento?",
        message = "O lançamento voltará a ficar em aberto. O saldo da conta será recalculado; esta ação não estorna um pagamento no provedor.",
        buttons = listOf(
            DialogButton("Desfazer baixa") { scope.launch { unsettle() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
    val att = removingAttachment
    OrvyaDialog(
        visible = att != null,
        onDismiss = { removingAttachment = null },
        title = "Excluir documento?",
        message = att?.let { "O arquivo \"${it.name}\" será excluído do lançamento." },
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE, "confirm.delete") { att?.let { a -> scope.launch { removeAttachment(a) } } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}
