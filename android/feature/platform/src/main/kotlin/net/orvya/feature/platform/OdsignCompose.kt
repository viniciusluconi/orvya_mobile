package net.orvya.feature.platform

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import net.orvya.core.files.AttachmentPicker
import net.orvya.core.files.PickedFile
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.NavLink
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSearchBar
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.EntityPicker
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FieldErrorText
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormLabeledTextField
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormStepper
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.FormToggle
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.ListRow
import net.orvya.core.ui.LoaderView
import net.orvya.core.ui.MenuButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SelectionMark
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.dividedItems
import net.orvya.feature.platform.data.OdsignCatalog
import net.orvya.feature.platform.data.OdsignConnection
import net.orvya.feature.platform.data.OdsignEnvelopeDraft
import net.orvya.feature.platform.data.OdsignFieldInput
import net.orvya.feature.platform.data.OdsignListQuery
import net.orvya.feature.platform.data.OdsignOrvyaDocument
import net.orvya.feature.platform.data.OdsignPlan
import net.orvya.feature.platform.data.OdsignRecipientInput
import net.orvya.feature.platform.data.OdsignService
import net.orvya.feature.platform.data.OdsignUpload
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.MultipartForm
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.nilIfBlank

// ODSign › Configurar envelope: documentos, destinatários, vínculos, mensagem e campos; envia ou salva rascunho.

internal data class OdsignAttachmentDraft(
    val id: String = UUID.randomUUID().toString(),
    val name: String = "",
    val help: String = "",
    val required: Boolean = true,
)

internal data class OdsignRecipientDraft(
    val id: String = UUID.randomUUID().toString(),
    val name: String = "",
    val email: String = "",
    val type: String = "signer",
    val routingOrder: Int? = null,
    val channel: String = "email",
    val phone: String = "",
    val authMethod: String = "signature",
    val requireTaxId: Boolean = true,
    val whatsappAuth: Boolean = false,
    val smsAuth: Boolean = false,
    val signAs: List<String> = emptyList(),
    val signAsLabel: String = "",
    val initials: Boolean = false,
    val attachments: List<OdsignAttachmentDraft> = emptyList(),
    val contactId: String? = null,
    val contactName: String? = null,
) {
    val signs: Boolean get() = OdsignCatalog.signs(type)
    val phoneNeeded: Boolean
        get() = OdsignCatalog.phoneNeeded(type, channel, if (signs) authMethod else null, whatsappAuth, smsAuth)
}

/** Campo posicionado; as medidas ficam em texto enquanto se digita (lidas como número no envio). */
internal data class OdsignFieldDraft(
    val id: String = UUID.randomUUID().toString(),
    val recipientIndex: Int = 0,
    val documentIndex: Int = 0,
    val type: String = "signature",
    val page: Int = 1,
    val x: String = "72",
    val y: String = "740",
    val width: String = "",
    val height: String = "",
    val required: Boolean = true,
)

private fun numberOf(text: String): Double? = text.trim().replace(",", ".").toDoubleOrNull()

internal sealed class OdsignComposeDoc {
    data class Upload(val file: PickedFile) : OdsignComposeDoc()
    data class Document(val doc: OdsignOrvyaDocument) : OdsignComposeDoc()
    data class Original(val envelopeId: String, val fileName: String) : OdsignComposeDoc()

    val id: String
        get() = when (this) {
            is Upload -> "u-${file.id}"
            is Document -> "d-${doc.id}"
            is Original -> "o-$envelopeId"
        }

    val name: String
        get() = when (this) {
            is Upload -> file.name
            is Document -> doc.name
            is Original -> fileName
        }

    val origin: String
        get() = when (this) {
            is Upload -> "Carregado agora · ${BR.fileSize(file.size)}"
            is Document -> "Documento do Orvya${doc.sizeBytes?.let { " · ${BR.fileSize(it)}" } ?: ""}"
            is Original -> "Documento original do envelope copiado"
        }
}

/** Regras do plano para os arquivos do envelope. */
private data class OdsignFileRules(val extensions: List<String>, val maxFiles: Int, val maxMb: Int) {
    val label: String get() = extensions.joinToString(", ") { it.uppercase(BR.locale) }
}

private fun rulesOf(plan: OdsignPlan?): OdsignFileRules {
    val ext = plan?.fileTypes?.takeIf { it.isNotEmpty() } ?: OdsignCatalog.fileExtensions
    return OdsignFileRules(ext, plan?.maxFiles ?: OdsignCatalog.MAX_FILES, plan?.maxFileMb ?: 25)
}

@Composable
internal fun OdsignComposeView(
    seed: OdsignComposeSeed,
    onLockChange: (Boolean) -> Unit,
    onClose: () -> Unit,
    onCreated: (String) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val navigator = LocalNavigator.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { OdsignService(session.client) }
    val connection = rememberLoader(service) { service.connection() }
    val docs = remember { mutableStateListOf<OdsignComposeDoc>() }
    val recipients = remember { mutableStateListOf(OdsignRecipientDraft()) }
    val fields = remember { mutableStateListOf<OdsignFieldDraft>() }
    var soleSigner by remember { mutableStateOf(false) }
    var signingOrder by remember { mutableStateOf(false) }
    var subject by remember { mutableStateOf("") }
    var subjectTouched by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var contact by remember { mutableStateOf<SuggestOption?>(null) }
    var matter by remember { mutableStateOf<SuggestOption?>(null) }
    var autoArchive by remember { mutableStateOf<Boolean?>(null) }
    var errors by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var submitting by remember { mutableStateOf<Boolean?>(null) }
    var prefilled by remember { mutableStateOf(false) }
    var prefillNote by remember { mutableStateOf<String?>(null) }
    var pickingDocuments by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var dirty by remember { mutableStateOf(false) }
    val readOnly = session.me?.isReadOnly == true
    val rules = rulesOf(connection.value?.plan)

    LaunchedEffect(dirty, submitting) { onLockChange(dirty || submitting != null) }
    // Voltar do sistema com alterações pede a confirmação (só na raiz da folha; no destinatário, volta uma tela).
    BackHandler(enabled = dirty && submitting == null && navigator.depth == 0) { confirmDiscard = true }
    LaunchedEffect(docs.toList()) {
        if (!subjectTouched) subject = docs.firstOrNull()?.let { "Assine: ${it.name}".take(100) } ?: ""
    }

    /** Pré-preenchimento: cópia de envelope (como no app do ODSign) ou contato. */
    suspend fun prefill() {
        if (prefilled) return
        prefilled = true
        val copy = seed.copyFrom
        val contactId = seed.contactId
        if (copy != null) {
            try {
                val e = service.envelope(copy)
                subject = e.summary.subject
                subjectTouched = true
                message = e.message ?: ""
                signingOrder = e.signingOrder
                recipients.clear()
                recipients.addAll(
                    e.recipients.map { r ->
                        OdsignRecipientDraft(
                            name = r.name, email = r.email ?: "", type = r.type, routingOrder = if (e.signingOrder) r.routingOrder else null,
                            channel = r.channel ?: "email", phone = r.phone?.let { "+" + it.filter { ch -> ch.isDigit() } } ?: "",
                            authMethod = if (OdsignCatalog.signs(r.type)) r.authMethod ?: "signature" else "",
                            requireTaxId = r.requireTaxId ?: true, whatsappAuth = r.whatsappAuth, smsAuth = r.smsAuth, signAs = r.signAs,
                            signAsLabel = r.signAsLabel ?: "", initials = r.initials,
                            attachments = r.attachmentRequests.map { OdsignAttachmentDraft(name = it.name, help = it.help ?: "", required = it.required) },
                            contactId = r.contact?.id, contactName = r.contact?.name,
                        )
                    },
                )
                if (recipients.isEmpty()) recipients.add(OdsignRecipientDraft())
                contact = e.summary.contact?.let { SuggestOption(it.id, it.name ?: "Contato") }
                matter = e.summary.matter?.let { SuggestOption(it.id, it.title) }
                if (e.summary.status == "completed") {
                    docs.clear()
                    docs.add(OdsignComposeDoc.Original(e.id, "${e.summary.subject}-original.pdf"))
                    prefillNote = "Cópia de “${e.summary.subject}”."
                } else {
                    prefillNote = "Cópia de “${e.summary.subject}”. O ODSign só libera os arquivos de envelopes concluídos: carregue os documentos de novo."
                }
                dirty = false
            } catch (ex: CancellationException) {
                throw ex
            } catch (ex: Throwable) {
                toasts.error(ex)
            }
        } else if (contactId != null) {
            try {
                val p = service.contactPrefill(contactId)
                contact = SuggestOption(p.id, p.name)
                recipients.clear()
                recipients.add(OdsignRecipientDraft(name = p.name, email = p.email ?: "", phone = p.phone ?: "", contactId = p.id, contactName = p.name))
            } catch (ex: CancellationException) {
                throw ex
            } catch (_: Throwable) {
            }
        }
    }

    LaunchedEffect(connection.state) {
        if (connection.value == null && connection.error == null) return@LaunchedEffect
        if (autoArchive == null) autoArchive = connection.value?.autoArchive ?: true
        prefill()
    }

    fun addUploads(files: List<PickedFile>) {
        val rejected = mutableListOf<String>()
        for (f in files) {
            val ext = f.name.substringAfterLast('.', "").lowercase()
            when {
                ext !in rules.extensions -> rejected += "${f.name}: envie ${rules.label}."
                f.size > rules.maxMb * 1024 * 1024 -> rejected += "${f.name}: passa de ${rules.maxMb} MB, o limite do ODSign por arquivo."
                docs.size >= rules.maxFiles -> rejected += "Um envelope aceita até ${rules.maxFiles} documentos."
                else -> docs.add(OdsignComposeDoc.Upload(f))
            }
        }
        dirty = true
        errors = errors - "documents"
        rejected.firstOrNull()?.let { toasts.error(it) }
    }

    fun addOrvyaDocuments(list: List<OdsignOrvyaDocument>) {
        val fresh = list.filter { d -> docs.none { it is OdsignComposeDoc.Document && it.doc.id == d.id } }
        if (fresh.isEmpty()) {
            toasts.info(if (list.size == 1) "Esse documento já está no envelope." else "Esses documentos já estão no envelope.")
            return
        }
        val room = rules.maxFiles - docs.size
        if (room <= 0) {
            toasts.error("Um envelope aceita até ${rules.maxFiles} documentos.")
            return
        }
        docs.addAll(fresh.take(room).map { OdsignComposeDoc.Document(it) })
        dirty = true
        errors = errors - "documents"
        toasts.success(if (fresh.size == 1) "Documento adicionado ao envelope." else "${minOf(fresh.size, room)} documentos adicionados ao envelope.")
    }

    fun toggleSole(on: Boolean) {
        soleSigner = on
        dirty = true
        val me = session.me ?: return
        if (!on) return
        signingOrder = false
        recipients.clear()
        recipients.add(OdsignRecipientDraft(name = me.user.name, email = me.user.email, authMethod = "signature"))
    }

    fun removeRecipient(i: Int) {
        if (recipients.size <= 1 || i !in recipients.indices) return
        recipients.removeAt(i)
        val kept = fields.filter { it.recipientIndex != i }.map { f -> if (f.recipientIndex > i) f.copy(recipientIndex = f.recipientIndex - 1) else f }
        fields.clear()
        fields.addAll(kept)
        dirty = true
    }

    /** As mesmas conferências da tela do web antes de chamar a API (o servidor confere de novo). */
    fun validate(): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        if (docs.isEmpty()) out["documents"] = "Adicione pelo menos um documento."
        val uploadBytes = docs.sumOf { (it as? OdsignComposeDoc.Upload)?.file?.size ?: 0 }
        if (uploadBytes > MultipartForm.MAX_TOTAL_BYTES) {
            out["documents"] = "Os arquivos carregados somam ${BR.fileSize(uploadBytes)}; o limite por envio é de ${BR.fileSize(MultipartForm.MAX_TOTAL_BYTES)}. Guarde os maiores em Documentos e escolha-os nos documentos do Orvya."
        }
        if (subject.isBlank()) out["subject"] = "Informe o assunto."
        recipients.forEachIndexed { i, r ->
            val p = "recipients.$i"
            if (r.name.isBlank()) out["$p.name"] = "Informe o nome."
            val email = r.email.trim()
            if (if (email.isEmpty()) r.channel == "email" else !OdsignCatalog.emailValid(email)) out["$p.email"] = "Informe um e-mail válido."
            val phone = if (r.phoneNeeded) r.phone.trim() else ""
            val tokenByPhone = r.authMethod == "sms" || r.authMethod == "whatsapp"
            if (phone.isNotEmpty() && !OdsignCatalog.phoneValid(phone)) out["$p.phone"] = "Informe um celular válido com DDD."
            else if (phone.isEmpty() && r.channel != "email") out["$p.phone"] = "Informe o celular com DDD."
            if (r.signs) {
                val hasSignatureField = fields.any { it.recipientIndex == i && it.type == "signature" }
                if (r.authMethod.isEmpty() && !hasSignatureField) out["$p.authMethod"] = "Escolha a forma de autenticação."
                if (r.authMethod == "email" && r.channel != "email") out["$p.authMethod"] = "O token por e-mail exige o e-mail como forma de envio."
                if (phone.isEmpty() && (tokenByPhone || r.whatsappAuth || r.smsAuth) && out["$p.phone"] == null) {
                    out["$p.phone"] = if (tokenByPhone) "Informe o celular que recebe o token." else "Informe o celular que recebe o código."
                }
                if ("other" in r.signAs && r.signAsLabel.isBlank()) out["$p.signAsLabel"] = "Informe o papel."
                r.attachments.forEachIndexed { j, a -> if (a.name.isBlank()) out["$p.attachmentRequests.$j.name"] = "Informe o nome do documento." }
                val names = r.attachments.map { it.name.trim().lowercase() }
                if (names.toSet().size != names.size) out["$p.attachmentRequests"] = "Cada documento pedido precisa de um nome diferente."
            }
            val order = r.routingOrder
            if (signingOrder && order != null && order !in 1..50) out["$p.routingOrder"] = "Use de 1 a 50."
        }
        fields.forEachIndexed { i, f ->
            if (f.documentIndex >= maxOf(1, docs.size)) out["fields.$i.documentIndex"] = "Documento inexistente."
            if (f.recipientIndex >= recipients.size) out["fields.$i.recipientIndex"] = "Destinatário inexistente."
        }
        return out
    }

    /** Rascunho recém-guardado pelo ODSign numa criação com pendências (o Orvya já gravou os vínculos dele). */
    suspend fun findDraft(subject: String): String? {
        val q = OdsignListQuery(folder = "drafts", q = subject, period = "1d", limit = 5)
        val page = try {
            service.envelopes(q)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            return null
        }
        val recent = Instant.now().minusSeconds(300)
        return page.items.firstOrNull { it.subject == subject && (it.updatedAt ?: Instant.MIN) > recent }?.id
    }

    fun submit(send: Boolean) {
        val found = validate()
        errors = found
        if (found.isNotEmpty()) {
            toasts.error(ApiError.VALIDATION_MESSAGE)
            return
        }
        submitting = send
        val uploads = mutableListOf<OdsignUpload>()
        val tokens = mutableListOf<String>()
        for (d in docs) {
            when (d) {
                is OdsignComposeDoc.Upload -> {
                    tokens += "upload:${uploads.size}"
                    uploads += OdsignUpload(d.file.name, d.file.data, d.file.mimeType)
                }
                is OdsignComposeDoc.Document -> tokens += "document:${d.doc.id}"
                is OdsignComposeDoc.Original -> tokens += "odsign:${d.envelopeId}"
            }
        }
        val draft = OdsignEnvelopeDraft(
            subject = subject.trim(),
            message = message.trim().nilIfBlank,
            signingOrder = signingOrder,
            send = send,
            documents = tokens,
            recipients = recipients.mapIndexed { i, r ->
                val signs = r.signs
                OdsignRecipientInput(
                    name = r.name.trim(),
                    email = r.email.trim().nilIfBlank,
                    type = r.type,
                    routingOrder = if (signingOrder) r.routingOrder ?: (i + 1) else null,
                    channel = r.channel,
                    phone = if (r.phoneNeeded) r.phone.trim().nilIfBlank else null,
                    authMethod = if (signs && r.authMethod.isNotEmpty()) r.authMethod else null,
                    requireTaxId = signs && (r.requireTaxId || "witness" in r.signAs),
                    whatsappAuth = signs && r.whatsappAuth,
                    smsAuth = signs && r.smsAuth,
                    signAs = if (signs) r.signAs else emptyList(),
                    signAsLabel = if (signs && "other" in r.signAs) r.signAsLabel.trim().nilIfBlank else null,
                    initials = signs && r.initials,
                    attachmentRequests = if (signs) r.attachments.map { OdsignRecipientInput.AttachmentRequest(it.name.trim(), it.help.nilIfBlank, it.required) } else emptyList(),
                    contactId = r.contactId,
                )
            },
            fields = fields.map { f ->
                val defaults = OdsignCatalog.fieldTypes.firstOrNull { it.value == f.type }
                OdsignFieldInput(
                    recipientIndex = f.recipientIndex, documentIndex = f.documentIndex, type = f.type, page = f.page,
                    x = numberOf(f.x) ?: 72.0, y = numberOf(f.y) ?: 740.0,
                    width = if (f.width.isBlank()) null else numberOf(f.width) ?: defaults?.width,
                    height = if (f.height.isBlank()) null else numberOf(f.height) ?: defaults?.height,
                    required = f.required,
                )
            },
            contactId = contact?.id,
            matterId = matter?.id,
            autoArchive = autoArchive,
        )
        scope.launch {
            try {
                val created = service.create(draft, uploads)
                toasts.success(if (send) "Envelope enviado para assinatura." else "Rascunho salvo no ODSign.")
                dirty = false
                submitting = null
                onClose()
                onCreated(created.id)
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError) {
                errors = e.fieldMessages
                val draftId = if (e.code == "ODSIGN_VALIDATION" && send) findDraft(draft.subject) else null
                submitting = null
                if (draftId != null) {
                    // O ODSign guardou o envelope como rascunho, com pendências: abre o rascunho em vez de duplicar.
                    toasts.info("O ODSign salvou o envelope como rascunho, com pendências. ${e.userMessage}")
                    dirty = false
                    onClose()
                    onCreated(draftId)
                } else {
                    toasts.error(e)
                }
            } catch (e: Throwable) {
                submitting = null
                toasts.error(e)
            }
        }
    }

    val conn = connection.value
    OrvyaScreen(
        title = "Configurar envelope",
        navigationIcon = NavIcon.Close("Cancelar") {
            if (submitting == null) {
                if (dirty) confirmDiscard = true else onClose()
            }
        },
        // As duas ações fixas embaixo, como no rodapé do web: salvar o rascunho (cinza) e enviar o envelope (azul).
        bottomBar = if (conn?.connected == true) {
            {
                PillButton(
                    "Salvar rascunho",
                    Modifier.weight(1f).testTag("odsign.salvarRascunho"),
                    kind = PillKind.SECONDARY,
                    enabled = (submitting == null || submitting == false) && !readOnly,
                    loading = submitting == false,
                ) { submit(false) }
                BottomAction(
                    "Enviar envelope",
                    enabled = (submitting == null || submitting == true) && !readOnly && conn.connected,
                    loading = submitting == true,
                    testTag = "platform.salvar",
                ) { submit(true) }
            }
        } else null,
    ) {
        LoaderView(connection, refreshable = false) { c ->
            if (!c.connected) {
                Column(Modifier.fillMaxSize()) {
                    OdsignConnectionBanner(c, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp))
                    if (c.status == null) OdsignNotConnectedView(c)
                }
            } else {
                ComposeForm(
                    c = c, rules = rules, docs = docs, recipients = recipients, fields = fields, errors = errors,
                    prefillNote = prefillNote, soleSigner = soleSigner, signingOrder = signingOrder, subject = subject, message = message,
                    contact = contact, matter = matter, autoArchive = autoArchive ?: true, service = service,
                    onToggleSole = { toggleSole(it) },
                    onSigningOrder = {
                        signingOrder = it
                        dirty = true
                    },
                    onSubject = {
                        subject = it.take(100)
                        subjectTouched = true
                        dirty = true
                    },
                    onMessage = {
                        message = it
                        dirty = true
                    },
                    onContact = {
                        contact = it
                        dirty = true
                    },
                    onMatter = {
                        matter = it
                        dirty = true
                    },
                    onAutoArchive = { autoArchive = it },
                    onUploads = { addUploads(it) },
                    onPickDocuments = { pickingDocuments = true },
                    onRemoveRecipient = { removeRecipient(it) },
                    onDirty = { dirty = true },
                )
            }
        }
    }

    OrvyaSheet(visible = pickingDocuments, onDismiss = { pickingDocuments = false }) {
        OdsignOrvyaDocumentsSheet(allowed = rules.extensions, onPick = { addOrvyaDocuments(it) }, onClose = { pickingDocuments = false })
    }
    OrvyaDialog(
        visible = confirmDiscard,
        onDismiss = { confirmDiscard = false },
        title = "Descartar o envelope?",
        buttons = listOf(
            DialogButton("Descartar", DialogRole.DESTRUCTIVE) { onClose() },
            DialogButton("Continuar editando", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun ComposeForm(
    c: OdsignConnection,
    rules: OdsignFileRules,
    docs: SnapshotStateList<OdsignComposeDoc>,
    recipients: SnapshotStateList<OdsignRecipientDraft>,
    fields: SnapshotStateList<OdsignFieldDraft>,
    errors: Map<String, String>,
    prefillNote: String?,
    soleSigner: Boolean,
    signingOrder: Boolean,
    subject: String,
    message: String,
    contact: SuggestOption?,
    matter: SuggestOption?,
    autoArchive: Boolean,
    service: OdsignService,
    onToggleSole: (Boolean) -> Unit,
    onSigningOrder: (Boolean) -> Unit,
    onSubject: (String) -> Unit,
    onMessage: (String) -> Unit,
    onContact: (SuggestOption?) -> Unit,
    onMatter: (SuggestOption?) -> Unit,
    onAutoArchive: (Boolean) -> Unit,
    onUploads: (List<PickedFile>) -> Unit,
    onPickDocuments: () -> Unit,
    onRemoveRecipient: (Int) -> Unit,
    onDirty: () -> Unit,
) {
    val colors = Orvya.colors
    var docMenu by remember { mutableStateOf<String?>(null) }
    var recipientMenu by remember { mutableStateOf<String?>(null) }
    val mimeTypes = remember(rules.extensions) { rules.extensions.map { MultipartForm.mimeType(it) }.distinct().toTypedArray() }

    OrvyaForm {
        if (errors.isNotEmpty()) BannerSection(errors["envelope"] ?: "Revise os campos indicados.", StatusTone.DANGER, "exclamationmark.triangle")
        prefillNote?.let { BannerSection(it, StatusTone.INFO, "doc.on.doc") }
        c.plan?.usage("envelopes")?.let { usage ->
            val limit = usage.limit
            if (limit != null && (usage.remaining ?: 0) <= 0) {
                BannerSection(
                    "O limite de $limit envelopes do mês do plano ${c.plan?.name ?: ""} do ODSign foi atingido. O ODSign recusa novos envios até o próximo mês ou até a conta mudar de plano; o rascunho continua disponível.",
                    StatusTone.WARNING,
                    "exclamationmark",
                )
            } else {
                FormSection {
                    FormNote(
                        "Plano ${c.plan?.name ?: ""} do ODSign: ${if (limit == null) "${usage.used} envelopes no mês, sem limite" else "${usage.used} de $limit envelopes no mês"}.",
                        style = Orvya.type.footnote,
                    )
                }
            }
        }

        FormSection(
            "Documentos",
            footer = "${rules.label} · até ${rules.maxMb} MB por arquivo e ${rules.maxFiles} documentos por envelope. Toque e segure para mudar a ordem.",
        ) {
            docs.forEachIndexed { i, d ->
                key(d.id) {
                    ListRow(
                        actions = buildList {
                            if (i > 0) add(MenuItem("Mover para cima", icon = "arrow.up") { if (i < docs.size) { docs.add(i - 1, docs.removeAt(i)); onDirty() } })
                            if (i < docs.size - 1) add(MenuItem("Mover para baixo", icon = "arrow.down") { if (i + 1 < docs.size) { docs.add(i + 1, docs.removeAt(i)); onDirty() } })
                            add(MenuItem("Remover", icon = OrvyaIcon.delete, destructive = true) { if (i < docs.size) { docs.removeAt(i); onDirty() } })
                        },
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(d.name, style = Orvya.type.body, color = colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(d.origin, style = Orvya.type.caption, color = colors.graphite)
                            FieldErrorText(errors["documents.$i"])
                        }
                    }
                    RowDivider()
                }
            }
            if (docs.size < rules.maxFiles) {
                Column(MarginModifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    AttachmentPicker(emptyList(), onUploads, maxFiles = rules.maxFiles - docs.size, mimeTypes = mimeTypes, label = "Carregar arquivos")
                    // Campo cinza de adicionar, como o "Carregar arquivos" acima (sem o texto azul de link).
                    AddFieldButton("Escolher dos documentos do Orvya", icon = "doc.text", modifier = Modifier.testTag("odsign.documentosOrvya"), onClick = onPickDocuments)
                }
            }
            errors["documents"]?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
        }

        FormSection(
            "Destinatários",
            footer = if (signingOrder) {
                "Cada ordem recebe o convite quando todos da anterior concluírem; destinatários com o mesmo número recebem juntos. Lembretes e validade seguem os padrões da conta no ODSign."
            } else {
                "Lembretes e validade seguem os padrões da conta no ODSign."
            },
        ) {
            FormToggle("Sou o único signatário", soleSigner, onToggleSole)
            FormToggle("Definir a ordem de assinatura", signingOrder, onSigningOrder, enabled = !soleSigner)
            recipients.forEachIndexed { i, r ->
                key(r.id) {
                    Box {
                        NavLink(
                            Modifier.testTag("odsign.destinatario.$i"),
                            onLongClick = if (recipients.size > 1) ({ recipientMenu = r.id }) else null,
                            destination = {
                                OdsignRecipientEditor(r.id, recipients, signingOrder, soleSigner, c.plan, errors, service, onDirty)
                            },
                        ) {
                            Column(Modifier.weight(1f).padding(start = OrvyaLayout.margin, top = 11.dp, bottom = 11.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(r.name.ifEmpty { "Destinatário ${i + 1}" }, style = Orvya.type.body, color = colors.ink)
                                val sub = listOfNotNull(
                                    if (signingOrder) "Ordem ${r.routingOrder ?: (i + 1)}" else null,
                                    OdsignCatalog.recipientTypes.firstOrNull { it.value == r.type }?.label,
                                    if (r.channel == "email") r.email.nilIfBlank else r.phone.nilIfBlank,
                                ).joinToString(" · ")
                                if (sub.isNotEmpty()) Text(sub, style = Orvya.type.caption, color = colors.graphite)
                                if (errors.keys.any { it.startsWith("recipients.$i.") }) {
                                    Text("Revise os dados deste destinatário.", style = Orvya.type.caption, color = colors.statusDanger)
                                }
                            }
                        }
                        Box(Modifier.align(Alignment.TopEnd).padding(end = OrvyaLayout.margin)) {
                            OrvyaDropdown(
                                recipientMenu == r.id,
                                { recipientMenu = null },
                                listOf(MenuItem("Remover", icon = OrvyaIcon.delete, destructive = true) { onRemoveRecipient(recipients.indexOfFirst { it.id == r.id }) }),
                            )
                        }
                    }
                    RowDivider()
                }
            }
            if (!soleSigner && recipients.size < OdsignCatalog.MAX_RECIPIENTS) {
                AddFieldButton("Adicionar destinatário", icon = "person.badge.plus", modifier = MarginModifier.testTag("odsign.adicionarDestinatario")) {
                    recipients.add(OdsignRecipientDraft(routingOrder = if (signingOrder) recipients.size + 1 else null))
                    onDirty()
                }
            }
        }

        FormSection("Vincular no Orvya") {
            EntityPicker("Contato", SuggestType.CONTACT, contact, onContact)
            errors["contactId"]?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            EntityPicker("Processo ou caso", SuggestType.MATTER, matter, onMatter)
            errors["matterId"]?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            FormToggle("Ao concluir, guardar o documento assinado no contato ou no processo", autoArchive, onAutoArchive)
        }

        FormSection(
            "Mensagem",
            footer = "O assunto vai no convite: inclua o número do contrato ou do processo. A mensagem aparece no convite e na tela de assinatura.",
        ) {
            FormTextField("Assunto", subject, onSubject, Modifier.testTag("odsign.assunto"), error = errors["subject"])
            FormMultilineField("Mensagem (opcional)", message, onMessage, error = errors["message"])
        }

        FormSection(
            "Campos no documento",
            footer = "Opcional. Sem campos, as assinaturas vão para o fim do documento. Posição em pontos PDF, a partir do canto superior esquerdo (A4: 595 × 842).",
        ) {
            fields.forEachIndexed { i, f ->
                key(f.id) {
                    OdsignFieldEditor(f, recipients, docs, onChange = { updated -> if (i < fields.size) fields[i] = updated; onDirty() })
                    FormButton("Remover campo", destructive = true) { if (i < fields.size) fields.removeAt(i) }
                }
            }
            AddFieldButton("Adicionar campo", modifier = MarginModifier) {
                fields.add(OdsignFieldDraft())
                onDirty()
            }
            errors.entries.firstOrNull { it.key.startsWith("fields") }?.let {
                FieldErrorText(it.value, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp))
            }
        }

        FormSection(footer = "O rascunho fica no ODSign e não sai para ninguém até você usar Enviar envelope.") {}
    }
}

/** Destinatário: nome, função, forma de envio, autenticação, papel, rubrica e documentos pedidos. */
@Composable
private fun OdsignRecipientEditor(
    id: String,
    recipients: SnapshotStateList<OdsignRecipientDraft>,
    signingOrder: Boolean,
    locked: Boolean,
    plan: OdsignPlan?,
    errors: Map<String, String>,
    service: OdsignService,
    onDirty: () -> Unit,
) {
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val index = recipients.indexOfFirst { it.id == id }
    val draft = recipients.getOrNull(index)
    val colors = Orvya.colors

    fun update(transform: (OdsignRecipientDraft) -> OdsignRecipientDraft) {
        val i = recipients.indexOfFirst { it.id == id }
        if (i < 0) return
        recipients[i] = transform(recipients[i])
        onDirty()
    }

    fun e(field: String): String? = errors["recipients.$index.$field"]

    fun availabilityLabel(kind: String, value: String, label: String, current: String): String {
        val a = plan?.availability(kind, value)
        if (a == null || a.available || value == current) return label
        return "$label (fora do plano${plan?.name?.let { " $it" } ?: ""})"
    }

    OrvyaScreen(title = "Destinatário ${index + 1}") {
        if (draft != null) OrvyaForm {
            FormSection(footer = "Preenche nome, e-mail e celular com os dados do contato e liga o envelope à aba Assinaturas dele.") {
                EntityPicker("Contato do Orvya", SuggestType.CONTACT, null, { option ->
                    if (option != null) {
                        scope.launch {
                            try {
                                val p = service.contactPrefill(option.id)
                                update { d ->
                                    d.copy(
                                        name = p.name,
                                        email = p.email ?: d.email,
                                        phone = p.phone ?: d.phone,
                                        contactId = p.id,
                                        contactName = p.name,
                                    )
                                }
                            } catch (ex: CancellationException) {
                                throw ex
                            } catch (ex: Throwable) {
                                toasts.error(ex)
                            }
                        }
                    }
                }, allowsClear = false, enabled = !locked)
                draft.contactName?.let { name ->
                    FormRow {
                        IconLine("person.crop.circle.badge.checkmark", name, Modifier.weight(1f))
                        TextLinkButton("Desvincular", style = Orvya.type.subheadline) { update { it.copy(contactId = null, contactName = null) } }
                    }
                }
            }
            FormSection {
                if (signingOrder) {
                    val order = draft.routingOrder ?: (index + 1)
                    FormStepper("Ordem: $order", order, { v -> update { it.copy(routingOrder = v) } }, 1..50)
                    e("routingOrder")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                }
                FormTextField(
                    "Nome", draft.name, { v -> update { it.copy(name = v) } },
                    Modifier.testTag("odsign.destinatario.nome"),
                    capitalization = KeyboardCapitalization.Words,
                    enabled = !locked,
                    error = e("name"),
                )
                FormPicker("Função no envelope", OdsignCatalog.recipientTypes.map { ChoiceOption(it.value, it.label) }, draft.type, { v -> update { it.copy(type = v) } })
                FormNote(OdsignCatalog.recipientTypes.firstOrNull { it.value == draft.type }?.hint ?: "", style = Orvya.type.caption)
            }
            FormSection("Forma de envio") {
                FormPicker(
                    "Enviar por",
                    OdsignCatalog.channels.map { ChoiceOption(it.value, availabilityLabel("channels", it.value, it.label, draft.channel)) },
                    draft.channel,
                    { v -> update { it.copy(channel = v) } },
                )
                FormTextField(
                    if (draft.channel == "email") "E-mail" else "E-mail (opcional com WhatsApp ou SMS)",
                    draft.email,
                    { v -> update { it.copy(email = v) } },
                    Modifier.testTag("odsign.destinatario.email"),
                    keyboardType = KeyboardType.Email,
                    capitalization = KeyboardCapitalization.None,
                    enabled = !locked,
                    error = e("email"),
                )
                if (draft.phoneNeeded) {
                    FormTextField("Celular com DDD", draft.phone, { v -> update { it.copy(phone = v) } }, keyboardType = KeyboardType.Phone)
                    FormNote("Com DDD; para outro país, comece com + e o código do país.", style = Orvya.type.caption)
                }
                e("phone")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
            }
            if (draft.signs) {
                FormSection("Autenticação") {
                    FormPicker(
                        "Forma de autenticação",
                        OdsignCatalog.authMethods.map { m ->
                            val emailOnly = m.value == "email" && draft.channel != "email"
                            ChoiceOption(m.value, if (emailOnly) "${m.label} (só com envio por e-mail)" else availabilityLabel("auth_methods", m.value, m.label, draft.authMethod))
                        },
                        draft.authMethod,
                        { v -> update { it.copy(authMethod = v) } },
                    )
                    FormNote(OdsignCatalog.authMethods.firstOrNull { it.value == draft.authMethod }?.hint ?: "", style = Orvya.type.caption)
                    e("authMethod")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                    FormToggle("Pedir o CPF ou o CNPJ antes de assinar", draft.requireTaxId, { v -> update { it.copy(requireTaxId = v) } })
                    FormToggle("Exigir código por SMS para abrir o documento", draft.smsAuth, { v -> update { it.copy(smsAuth = v) } })
                    FormToggle("Exigir código pelo WhatsApp para abrir o documento", draft.whatsappAuth, { v -> update { it.copy(whatsappAuth = v) } })
                }
                FormSection(
                    "Papel na assinatura",
                    footer = if ("witness" in draft.signAs) "Testemunha sempre informa o CPF antes de assinar."
                    else "Até 3 papéis. Aprovar, Homologar e Acusar recebimento ficam sozinhos.",
                ) {
                    for (slot in 0 until OdsignCatalog.MAX_SIGN_AS) {
                        if (slot == 0 || draft.signAs.size >= slot) {
                            val current = draft.signAs.getOrNull(slot) ?: ""
                            val options = listOf(ChoiceOption("", if (slot == 0) "Assinar" else "Tirar este papel")) +
                                OdsignCatalog.signAs
                                    .filter { (slot == 0 || !it.action) && (it.value == current || it.value !in draft.signAs) }
                                    .map { ChoiceOption(it.value, it.label) }
                            FormPicker(
                                if (slot == 0) "Papel" else "Papel ${slot + 1}",
                                options,
                                current,
                                { value -> update { it.copy(signAs = setSignAs(it.signAs, slot, value)) } },
                                enabled = !(slot > 0 && draft.signAs.any { it in OdsignCatalog.signAsActions }),
                            )
                        }
                    }
                    if ("other" in draft.signAs) {
                        FormTextField("Nome do papel", draft.signAsLabel, { v -> update { it.copy(signAsLabel = v.take(60)) } }, error = e("signAsLabel"))
                    }
                    e("signAs")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                    FormToggle("Rubricar todas as páginas", draft.initials, { v -> update { it.copy(initials = v) } })
                }
                FormSection(
                    "Documentos pedidos a quem assina",
                    footer = "A pessoa envia os documentos ao assinar (exige a funcionalidade no plano do ODSign).",
                ) {
                    draft.attachments.forEachIndexed { j, a ->
                        key(a.id) {
                            fun updateAttachment(transform: (OdsignAttachmentDraft) -> OdsignAttachmentDraft) = update { d ->
                                d.copy(attachments = d.attachments.map { if (it.id == a.id) transform(it) else it })
                            }
                            RemovableRow("Remover documento pedido", onRemove = { update { d -> d.copy(attachments = d.attachments.filterNot { it.id == a.id }) } }) {
                                FormTextField("Nome do documento", a.name, { v -> updateAttachment { it.copy(name = v.take(80)) } }, divider = false, error = e("attachmentRequests.$j.name"))
                            }
                            FormTextField("Instrução (opcional). Ex.: dos últimos 3 meses", a.help, { v -> updateAttachment { it.copy(help = v.take(200)) } }, divider = false)
                            FormToggle("Obrigatório", a.required, { v -> updateAttachment { it.copy(required = v) } })
                        }
                    }
                    if (draft.attachments.size < OdsignCatalog.MAX_ATTACHMENT_REQUESTS) {
                        val items = OdsignCatalog.attachmentSuggestions.filter { s -> draft.attachments.none { it.name == s } }.map { s ->
                            MenuItem(s) { update { it.copy(attachments = it.attachments + OdsignAttachmentDraft(name = s)) } }
                        } + MenuItem("Outro documento") { update { it.copy(attachments = it.attachments + OdsignAttachmentDraft()) } }
                        // Campo cinza de adicionar (o menu de sugestões abre ao tocar), sem o texto azul de link.
                        MenuButton(items, MarginModifier) { open -> AddFieldButton("Pedir documento", icon = "plus", onClick = open) }
                    }
                    e("attachmentRequests")?.let { FieldErrorText(it, Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 4.dp)) }
                }
            }
        }
    }
}

/** Papel escolhido numa posição: vazio tira o papel; Aprovar, Homologar e Acusar recebimento ficam sozinhos. */
internal fun setSignAs(list: List<String>, slot: Int, value: String): List<String> {
    val out = list.toMutableList()
    when {
        value.isEmpty() -> if (slot < out.size) out.removeAt(slot)
        value in OdsignCatalog.signAsActions -> return listOf(value)
        slot < out.size -> out[slot] = value
        else -> out.add(value)
    }
    return out.take(OdsignCatalog.MAX_SIGN_AS)
}

/** Campo posicionado: destinatário, documento, tipo, página, posição e tamanho. */
@Composable
private fun OdsignFieldEditor(
    field: OdsignFieldDraft,
    recipients: List<OdsignRecipientDraft>,
    docs: List<OdsignComposeDoc>,
    onChange: (OdsignFieldDraft) -> Unit,
) {
    val defaults = OdsignCatalog.fieldTypes.firstOrNull { it.value == field.type }
    FormPicker(
        "Destinatário",
        recipients.mapIndexed { i, r -> ChoiceOption(i, r.name.ifEmpty { "Destinatário ${i + 1}" }) },
        field.recipientIndex,
        { onChange(field.copy(recipientIndex = it)) },
    )
    FormPicker(
        "Documento",
        if (docs.isEmpty()) listOf(ChoiceOption(0, "Documento 1")) else docs.mapIndexed { i, d -> ChoiceOption(i, d.name) },
        field.documentIndex,
        { onChange(field.copy(documentIndex = it)) },
    )
    FormPicker(
        "Tipo",
        OdsignCatalog.fieldTypes.map { ChoiceOption(it.value, it.label) },
        field.type,
        { onChange(field.copy(type = it, width = "", height = "")) },
    )
    FormStepper("Página ${field.page}", field.page, { onChange(field.copy(page = it)) }, 1..9999)
    Row(Modifier.fillMaxWidth()) {
        Box(Modifier.weight(1f)) { FormLabeledTextField("X", field.x, { onChange(field.copy(x = it)) }, keyboardType = KeyboardType.Decimal) }
        Box(Modifier.weight(1f)) { FormLabeledTextField("Y", field.y, { onChange(field.copy(y = it)) }, keyboardType = KeyboardType.Decimal) }
    }
    Row(Modifier.fillMaxWidth()) {
        Box(Modifier.weight(1f)) {
            FormLabeledTextField("Largura", field.width, { onChange(field.copy(width = it)) }, placeholder = defaults?.width?.toInt()?.toString() ?: "", keyboardType = KeyboardType.Decimal)
        }
        Box(Modifier.weight(1f)) {
            FormLabeledTextField("Altura", field.height, { onChange(field.copy(height = it)) }, placeholder = defaults?.height?.toInt()?.toString() ?: "", keyboardType = KeyboardType.Decimal)
        }
    }
    FormToggle("Obrigatório", field.required, { onChange(field.copy(required = it)) })
}

/** Documentos do Orvya para incluir no envelope (arquivos e documentos padrão, que vão em PDF). */
@Composable
private fun OdsignOrvyaDocumentsSheet(allowed: List<String>, onPick: (List<OdsignOrvyaDocument>) -> Unit, onClose: () -> Unit) {
    val session = LocalSession.current
    var query by remember { mutableStateOf("") }
    var rows by remember { mutableStateOf<List<OdsignOrvyaDocument>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var picked by remember { mutableStateOf(setOf<String>()) }
    var attempt by remember { mutableIntStateOf(0) }
    val colors = Orvya.colors

    LaunchedEffect(query, attempt) {
        delay(250)
        loading = true
        try {
            rows = OdsignService(session.client).orvyaDocuments(query)
            error = null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        } finally {
            loading = false
        }
    }

    val label = when (picked.size) {
        0 -> "Adicionar documentos"
        1 -> "Adicionar 1 documento"
        else -> "Adicionar ${picked.size} documentos"
    }
    OrvyaScreen(
        title = "Documentos do Orvya",
        navigationIcon = NavIcon.Close("Fechar", onClose),
        // Vários documentos marcados de uma vez: a ação fixa embaixo diz quantos entram no envelope.
        bottomBar = {
            BottomAction(label, enabled = picked.isNotEmpty(), testTag = "odsign.documentosOrvya.adicionar") {
                onPick(rows.filter { it.id in picked })
                onClose()
            }
        },
    ) {
        Column(Modifier.fillMaxSize()) {
            OrvyaSearchBar(query, { query = it }, "Descrição ou nome do arquivo", autoFocus = false, onClose = { query = "" })
            Box(Modifier.weight(1f).fillMaxWidth()) {
                val err = error
                when {
                    err != null -> ErrorStateView(err) { attempt++ }
                    rows.isEmpty() && loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
                    rows.isEmpty() -> EmptyStateView(
                        "Nenhum documento com arquivo encontrado",
                        if (query.isEmpty()) null else "Tente outra descrição ou outro nome de arquivo.",
                        "doc",
                    )
                    else -> LazyColumn(Modifier.fillMaxSize()) {
                        dividedItems(rows, key = { it.id }) { d ->
                            val ok = d.fileExtension in allowed
                            val selected = d.id in picked
                            val extra = when {
                                ok -> ""
                                d.fileExtension in OdsignCatalog.fileExtensions -> " · formato fora do plano do ODSign"
                                else -> " · formato não aceito pelo ODSign"
                            }
                            ListRow(onClick = if (ok) ({ picked = if (selected) picked - d.id else picked + d.id }) else null) {
                                SelectionMark(selected)
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(d.description, style = Orvya.type.body, color = if (ok) colors.ink else colors.graphite)
                                    Text(
                                        "${d.name}${d.sizeBytes?.let { " · ${BR.fileSize(it)}" } ?: ""}$extra",
                                        style = Orvya.type.caption,
                                        color = colors.graphite,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
