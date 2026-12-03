package net.orvya.feature.platform

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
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
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.FilePreviewer
import net.orvya.core.files.openUrl
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalStackDepth
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.ScreenSearch
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.rememberLoader
import net.orvya.core.state.rememberPagedLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.dividedItems
import net.orvya.feature.platform.data.OdsignConnection
import net.orvya.feature.platform.data.OdsignEnvelope
import net.orvya.feature.platform.data.OdsignEnvelopeDetail
import net.orvya.feature.platform.data.OdsignListQuery
import net.orvya.feature.platform.data.OdsignService
import net.orvya.kit.BR
import net.orvya.kit.SaoPaulo

// ODSign › Assinaturas eletrônicas: lista de envelopes (pesquisa, ações de cada envelope e puxar para sincronizar).

/** Pedido para abrir o Configurar envelope (novo, cópia de outro envelope ou já com um contato). */
internal data class OdsignComposeSeed(
    val id: String = UUID.randomUUID().toString(),
    val copyFrom: String? = null,
    val contactId: String? = null,
)

/** Ação principal de um envelope conforme a situação. */
internal data class OdsignPrimaryAction(val label: String, val icon: String, val key: String)

/** Ações de envelope compartilhadas pela lista e pelos detalhes (as mesmas regras de `useEnvelopeActions` do web). */
@Stable
internal class OdsignActionCenter {
    var voiding by mutableStateOf<OdsignEnvelope?>(null)
    var voidAndDelete by mutableStateOf(false)
    var linking by mutableStateOf<OdsignEnvelopeDetail?>(null)
    var deleting by mutableStateOf<OdsignEnvelope?>(null)
    var compose by mutableStateOf<OdsignComposeSeed?>(null)
    var busy by mutableStateOf(false)
        private set

    /** Escrita: conta conectada e escritório fora do modo somente leitura. */
    fun writable(connected: Boolean, readOnly: Boolean): Boolean = connected && !readOnly

    fun canDelete(e: OdsignEnvelope, connected: Boolean, readOnly: Boolean): Boolean = e.isActive && !readOnly && (connected || !e.voidable)

    /** Rótulo do botão principal conforme a situação (Restaurar, Enviar, Reenviar, Baixar ou Copiar). */
    fun primary(e: OdsignEnvelope, connected: Boolean, readOnly: Boolean): OdsignPrimaryAction? {
        if (!e.isActive) return if (readOnly) null else OdsignPrimaryAction("Restaurar", OrvyaIcon.reopen, "restore")
        if (e.status == "created") return if (writable(connected, readOnly)) OdsignPrimaryAction("Enviar", "paperplane", "send") else null
        if (e.inProgress) return if (writable(connected, readOnly)) OdsignPrimaryAction("Reenviar", "paperplane", "resend") else null
        if (e.status == "completed") return if (connected) OdsignPrimaryAction("Baixar", "arrow.down.doc", "download") else null
        return if (readOnly) null else OdsignPrimaryAction("Copiar", OrvyaIcon.duplicate, "copy")
    }

    /** Executa a operação com o retorno visual; o aviso do servidor (`notice`) troca a mensagem de sucesso. */
    suspend fun run(toasts: ToastCenter, success: String, op: suspend () -> String?): Boolean {
        if (busy) return false
        busy = true
        try {
            val notice = op()
            toasts.success(notice ?: success)
            return true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
            return false
        } finally {
            busy = false
        }
    }

    suspend fun download(e: OdsignEnvelope, service: OdsignService, previewer: FilePreviewer, kind: String = "signed", suffix: String = "-assinado.pdf") {
        val name = "${e.subject}$suffix"
        previewer.open { service.download(e.id, kind, name) }
    }
}

/** Assinaturas eletrônicas ODSign do escritório. */
@Composable
internal fun OdsignHome() {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OdsignService(session.client) }
    val readOnly = session.me?.isReadOnly == true
    val center = remember { OdsignActionCenter() }
    val previewer = rememberFilePreviewer()
    val connection = rememberLoader(service) { service.connection() }
    // Começa no padrão a cada abertura (todas as situações, alterados mais recentes); só a pesquisa a muda.
    var query by remember { mutableStateOf(OdsignListQuery()) }
    var search by remember { mutableStateOf("") }
    val loader = rememberPagedLoader<OdsignEnvelope>(autoLoad = false, key = { it.id }) { cursor -> service.envelopes(query, cursor) }

    LaunchedEffect(query) {
        if (connection.value?.hasMirror != false) loader.reload()
    }
    LaunchedEffect(search) {
        delay(350)
        val term = search.trim()
        if ((query.q ?: "") != term) query = query.copy(q = term.ifEmpty { null })
    }
    // Na volta do detalhe, a mesma lista é relida sem esvaziar (mantém a rolagem).
    val myDepth = LocalStackDepth.current
    val stackDepth = navigator.depth
    var covered by remember { mutableStateOf(false) }
    LaunchedEffect(stackDepth) {
        if (stackDepth > myDepth) {
            covered = true
        } else if (covered) {
            covered = false
            loader.reload()
        }
    }

    suspend fun reloadAll() {
        connection.load()
        loader.reload()
    }

    fun openDetail(id: String) = navigator.push { OdsignEnvelopeDetailView(id) }

    val c = connection.value
    val writable = c != null && center.writable(c.connected, readOnly)
    OrvyaScreen(
        title = "Assinaturas eletrônicas",
        search = if (c?.hasMirror == true) ScreenSearch(search, { search = it }, "Pesquisar envelopes") else null,
        // À direita, só o "Novo" (enviar para assinatura), em azul com o texto branco; sincronizar é puxar a lista.
        actions = if (c?.hasMirror == true) {
            {
                TopBarCapsuleButton("Novo", "Enviar para assinatura", Modifier.testTag("platform.novo"), enabled = writable) {
                    center.compose = OdsignComposeSeed()
                }
            }
        } else null,
    ) {
        LoaderView(connection, refreshable = false) { conn ->
            if (!conn.hasMirror) {
                OdsignNotConnectedView(conn)
            } else {
                OdsignEnvelopeList(
                    conn, loader, center, readOnly, filtered = query.q != null,
                    onRefresh = {
                        if (conn.connected) {
                            try {
                                service.sync()
                            } catch (e: CancellationException) {
                                throw e
                            } catch (_: Throwable) {
                            }
                        }
                        reloadAll()
                    },
                    onOpen = { openDetail(it) },
                    onAction = { key, e ->
                        scope.launch {
                            val id = e.id
                            when (key) {
                                "send" -> center.run(toasts, "Envelope enviado para assinatura.") { service.send(id); null }
                                "resend" -> center.run(toasts, "Envelope reenviado aos destinatários.") { service.resend(id).notice }
                                "restore" -> center.run(toasts, "Envelope restaurado.") { service.restore(id); null }
                                "archive" -> {
                                    if (center.run(toasts, "Documento assinado guardado nos documentos do Orvya.") { service.archive(id); null }) reloadAll()
                                    return@launch
                                }
                                "download" -> {
                                    center.download(e, service, previewer)
                                    return@launch
                                }
                                "copy" -> {
                                    center.compose = OdsignComposeSeed(copyFrom = id)
                                    return@launch
                                }
                                else -> return@launch
                            }
                            reloadAll()
                        }
                    },
                )
            }
        }
        FilePreviewOverlay(previewer)
    }

    OdsignComposeSheet(
        seed = center.compose,
        onDismiss = { center.compose = null },
        onCreated = { id ->
            scope.launch { reloadAll() }
            openDetail(id)
        },
    )

    PlatformReasonSheet(
        item = center.voiding,
        onDismiss = { center.voiding = null },
        config = { e ->
            val remove = center.voidAndDelete
            ReasonConfig(
                title = if (remove) "Anular e excluir envelope" else "Anular envelope",
                message = if (remove) {
                    "“${e.subject}” está em curso: para sair do Orvya, ele é anulado antes no ODSign. Os links de assinatura deixam de funcionar e quem já recebeu o convite é avisado, com o motivo."
                } else {
                    "“${e.subject}” passa a Anulado e todos os links de assinatura deixam de funcionar. A anulação não pode ser desfeita."
                },
                presets = net.orvya.feature.platform.data.OdsignCatalog.voidReasons,
                confirmLabel = if (remove) "Anular e excluir envelope" else "Anular envelope",
                destructive = true,
                maxLength = 200,
            )
        },
    ) { e, reason ->
        val id = e.id
        val ok = if (center.voidAndDelete) {
            center.run(toasts, "Envelope anulado e excluído do Orvya.") {
                val r = service.delete(id, reason)
                r.notice ?: (if (r.voided) null else "Envelope excluído do Orvya.")
            }
        } else {
            center.run(toasts, "Envelope anulado. Os destinatários já avisados recebem a notificação com o motivo.") {
                service.void(id, reason)
                null
            }
        }
        if (ok) reloadAll()
        ok
    }

    val deleting = center.deleting
    OrvyaDialog(
        visible = deleting != null,
        onDismiss = { center.deleting = null },
        title = when (deleting?.status) {
            "created" -> "Excluir o rascunho?"
            "completed" -> "Excluir o envelope concluído?"
            else -> "Excluir o envelope?"
        },
        message = deleting?.let { deleteMessage(it) },
        buttons = listOf(
            DialogButton("Excluir", DialogRole.DESTRUCTIVE, "confirm.delete") {
                val e = deleting ?: return@DialogButton
                center.deleting = null
                scope.launch {
                    // Sem o filtro de situação na lista do app, o aviso não manda mais filtrar pelos Excluídos.
                    if (center.run(toasts, "Envelope excluído do Orvya.") { service.delete(e.id); null }) reloadAll()
                }
            },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

private fun deleteMessage(e: OdsignEnvelope): String {
    val base = "“${e.subject}” sai da lista, do contato e do processo vinculados e vai para os Excluídos, de onde pode voltar pelo Orvya na web."
    return when (e.status) {
        "created" -> "$base Na conta ODSign, o rascunho continua em Rascunhos."
        "completed" -> "$base Na conta ODSign, o envelope e o documento assinado continuam guardados."
        else -> "$base Na conta ODSign, o envelope continua como está."
    }
}

@Composable
private fun OdsignEnvelopeList(
    c: OdsignConnection,
    loader: net.orvya.core.state.PagedLoader<OdsignEnvelope>,
    center: OdsignActionCenter,
    readOnly: Boolean,
    filtered: Boolean,
    onRefresh: suspend () -> Unit,
    onOpen: (String) -> Unit,
    onAction: (String, OdsignEnvelope) -> Unit,
) {
    val writable = center.writable(c.connected, readOnly)
    RefreshBox(onRefresh = onRefresh) {
        LazyColumn(Modifier.fillMaxSize().testTag("platform.lista")) {
            item(key = "banner") { OdsignConnectionBanner(c, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp)) }
            if (c.connected && c.lastSyncAt == null) {
                item(key = "importing") {
                    BannerView(
                        "Importando os envelopes da conta ODSign",
                        tone = StatusTone.INFO,
                        icon = "arrow.triangle.2.circlepath",
                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 6.dp),
                    )
                }
            }
            val error = loader.error
            when {
                !loader.loadedOnce && loader.isLoading -> item(key = "loading") {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
                }
                error != null && loader.items.isEmpty() -> item(key = "error") {
                    Box(Modifier.fillParentMaxHeight(0.7f)) { ErrorStateView(error) { loader.reload() } }
                }
                loader.items.isEmpty() && loader.loadedOnce -> item(key = "empty") {
                    Box(Modifier.fillParentMaxHeight(0.7f)) {
                        EmptyStateView(
                            if (filtered) "Nenhum envelope encontrado" else "Nenhum envelope ainda",
                            if (filtered) "Limpe a pesquisa para ver todos os envelopes." else null,
                            "signature",
                        )
                    }
                }
            }
            dividedItems(loader.items, key = { it.id }) { e ->
                ListRow(
                    Modifier.testTag("odsign.envelope.${e.id}"),
                    onClick = { onOpen(e.id) },
                    actions = envelopeMenu(e, c, center, readOnly, writable, onOpen, onAction),
                ) { OdsignEnvelopeRow(e, Modifier.weight(1f)) }
                LaunchedEffect(e.id) { loader.loadMoreIfNeeded(e) }
            }
            if (loader.isLoadingMore) {
                item(key = "more") { Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { ProgressSpinner() } }
            }
        }
    }
}

/** Ações do envelope no toque longo (no iPhone, o menu de contexto e o deslizar da linha). */
private fun envelopeMenu(
    e: OdsignEnvelope,
    c: OdsignConnection,
    center: OdsignActionCenter,
    readOnly: Boolean,
    writable: Boolean,
    onOpen: (String) -> Unit,
    onAction: (String, OdsignEnvelope) -> Unit,
): List<MenuItem> = buildList {
    add(MenuItem("Abrir detalhes", icon = "doc.text.magnifyingglass") { onOpen(e.id) })
    if (e.isActive) {
        if (writable && e.status == "created") add(MenuItem("Enviar", icon = "paperplane") { onAction("send", e) })
        if (writable && e.inProgress) add(MenuItem("Reenviar", icon = "paperplane") { onAction("resend", e) })
    }
    if (c.connected && e.status == "completed") add(MenuItem("Baixar documento", icon = "arrow.down.doc") { onAction("download", e) })
    if (e.isActive) {
        if (writable && e.status == "completed" && e.signedDocumentId == null) {
            add(MenuItem("Salvar nos documentos do Orvya", icon = "archivebox") { onAction("archive", e) })
        }
        if (!readOnly) add(MenuItem("Copiar", icon = OrvyaIcon.duplicate) { onAction("copy", e) })
        if (writable && e.voidable) {
            add(MenuItem("Anular", icon = "nosign", destructive = true) {
                center.voidAndDelete = false
                center.voiding = e
            })
        }
        if (center.canDelete(e, c.connected, readOnly)) {
            add(MenuItem(if (e.voidable) "Anular e excluir" else "Excluir", icon = OrvyaIcon.delete, destructive = true) { askDelete(center, e) })
        }
    } else if (!readOnly) {
        add(MenuItem("Restaurar", icon = OrvyaIcon.reopen) { onAction("restore", e) })
    }
}

/** Em curso, excluir anula antes (pede o motivo); nos demais, pede a confirmação. */
internal fun askDelete(center: OdsignActionCenter, e: OdsignEnvelope) {
    if (e.voidable) {
        center.voidAndDelete = true
        center.voiding = e
    } else {
        center.deleting = e
    }
}

/** Linha do envelope: assunto, destinatários, vínculos, o selo da situação e, nos em curso, quem falta. */
@Composable
internal fun OdsignEnvelopeRow(envelope: OdsignEnvelope, modifier: Modifier = Modifier) {
    val c = Orvya.colors
    Column(modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(envelope.subject, style = Orvya.type.headline, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            val date = envelope.deletedAt ?: envelope.updatedAt
            if (date != null) {
                Spacer(Modifier.width(8.dp))
                Text(BR.date(date, SaoPaulo), style = Orvya.type.caption, color = c.graphite)
            }
        }
        Text(
            if (envelope.recipientsText.isEmpty()) "Sem destinatários" else "Para: ${envelope.recipientsText}",
            style = Orvya.type.subheadline,
            color = c.graphite,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        // O selo da situação em todos os estados; nos pendentes, embaixo do selo fica quem falta.
        StatusBadge(envelope.label, tone = PlatformTone.envelope(envelope.status))
        if (envelope.inProgress) Text(envelope.waitingText, style = Orvya.type.caption, color = c.graphite)
        val links = listOfNotNull(
            envelope.contact?.name?.let { "Contato: $it" },
            envelope.matter?.let { "Processo: ${it.title}" },
            envelope.deletedBy?.name?.let { "Excluído por $it" },
        )
        if (links.isNotEmpty()) {
            Text(links.joinToString(" · "), style = Orvya.type.caption, color = c.graphite, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** Aviso da conexão parada (reconectar, conta parada, desfeita no ODSign). */
@Composable
internal fun OdsignConnectionBanner(connection: OdsignConnection, modifier: Modifier = Modifier) {
    val status = connection.status ?: return
    if (status == "ACTIVE") return
    if (status == "ACCOUNT_INACTIVE") {
        BannerView(
            "A conta está parada no ODSign. ${connection.reason ?: ""} " +
                if (connection.canManage) "Envios e downloads voltam sozinhos quando a conta for reativada no ODSign." else "Fale com um administrador do escritório.",
            tone = StatusTone.WARNING,
            icon = "pause",
            modifier = modifier,
        )
    } else {
        BannerView(
            (if (status == "REVOKED") "A conexão foi desfeita no ODSign. " else "A conexão com o ODSign está parada. ") +
                if (connection.canManage) "Reconecte pelo Orvya na web, em Configurações do ODSign. Os envelopes e os vínculos continuam aqui."
                else "Peça a um administrador do escritório para reconectar o ODSign.",
            tone = StatusTone.DANGER,
            icon = "exclamationmark.triangle",
            modifier = modifier,
        )
    }
}

/** Sem conta conectada: o administrador conecta pela web (a volta do OAuth exige o cookie da sessão do navegador). */
@Composable
internal fun OdsignNotConnectedView(connection: OdsignConnection) {
    val session = LocalSession.current
    val context = LocalContext.current
    StateMessageView(
        "Conecte a conta ODSign do escritório",
        if (connection.canManage) {
            "Envie documentos para assinatura pelo Orvya, acompanhe cada destinatário e guarde o documento assinado no contato e no processo. A conexão da conta ODSign é feita no Orvya pelo navegador."
        } else {
            "Peça a um administrador do escritório para conectar a conta ODSign."
        },
        "signature",
        Modifier.testTag("odsign.naoConectado"),
    ) {
        if (connection.canManage) {
            PillButton(
                "Conectar pelo navegador",
                Modifier.widthIn(max = 280.dp).padding(top = 4.dp).testTag("odsign.conectarWeb"),
                enabled = connection.oauthAvailable,
            ) { openUrl(context, PlatformWeb.url(session.client, "/app/odsign/settings")) }
            if (!connection.oauthAvailable) {
                Text(
                    "A conexão com o ODSign não está disponível no momento. Fale com o suporte do Orvya.",
                    style = Orvya.type.footnote,
                    color = Orvya.colors.graphite,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(top = 8.dp),
                )
            }
        }
    }
}

/** Folha do Configurar envelope: o fechar arrastando fica travado enquanto houver alterações ou envio. */
@Composable
internal fun OdsignComposeSheet(seed: OdsignComposeSeed?, onDismiss: () -> Unit, onCreated: (String) -> Unit) {
    var locked by remember { mutableStateOf(false) }
    OrvyaSheet(item = seed, onDismiss = onDismiss, dismissEnabled = !locked) { s ->
        key(s.id) {
            OdsignComposeView(
                s,
                onLockChange = { locked = it },
                onClose = {
                    locked = false
                    onDismiss()
                },
                onCreated = onCreated,
            )
        }
    }
}
