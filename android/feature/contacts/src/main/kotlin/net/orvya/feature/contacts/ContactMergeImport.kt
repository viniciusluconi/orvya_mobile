package net.orvya.feature.contacts

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.files.PickedFile
import net.orvya.core.files.readPickedFile
import net.orvya.core.files.shareFile
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.w
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.EmptyStateView
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormMultilineField
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.LoadingStateView
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.Contact
import net.orvya.feature.contacts.data.ContactImportResult
import net.orvya.feature.contacts.data.ContactLabels
import net.orvya.feature.contacts.data.ContactsService
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.nilIfBlank

/**
 * Mesclar contatos (`ContactMergePage`): contato mantido e o valor de cada campo; telefones, e-mails, sites e endereços se
 * somam e os vínculos passam ao contato mantido.
 */
@Composable
internal fun ContactMergeView(ids: List<String>, onMerged: (String) -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val service = remember(session.client) { ContactsService(session.client) }
    val runner = rememberActionRunner()

    var contacts by remember { mutableStateOf<LoadState<List<Contact>>>(LoadState.Idle) }
    var keepId by remember { mutableStateOf("") }
    var choices by remember { mutableStateOf(mapOf<String, String>()) }
    var confirm by remember { mutableStateOf(false) }
    val list = (contacts as? LoadState.Loaded)?.value

    suspend fun load() {
        if (ids.size < 2 || ids.size > 10) return
        if (list == null) contacts = LoadState.Loading
        try {
            val loaded = coroutineScope {
                ids.map { id ->
                    async {
                        try {
                            service.get(id)
                        } catch (e: ApiError) {
                            if (e.isNotFound) null else throw e
                        }
                    }
                }.awaitAll().filterNotNull()
            }
            contacts = LoadState.Loaded(loaded)
            if (keepId.isEmpty() || loaded.none { it.id == keepId }) keepId = loaded.firstOrNull()?.id ?: ""
        } catch (e: ApiError.Cancelled) {
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            contacts = LoadState.Failed(e)
        }
    }
    LaunchedEffect(Unit) { load() }

    suspend fun merge() {
        val all = list ?: return
        val fieldChoices = ContactLabels.mergeFields.associate { (key, _) -> key to (choices[key] ?: keepId) }
        val keep = keepId
        val others = all.map { it.id }.filter { it != keep }
        var keptId: String? = null
        val ok = runner.run { keptId = service.merge(keep, others, fieldChoices).contact.id }
        val kept = keptId
        if (ok && kept != null) {
            toasts.success("Os contatos foram mesclados.")
            onMerged(kept)
        } else {
            runner.error?.let { toasts.error(it) }
        }
    }

    val canMerge = list != null && list.size >= 2 && keepId.isNotEmpty() && !session.contactsReadOnly
    OrvyaScreen(
        title = "Mesclar contatos",
        // Fixo embaixo, só com a comparação na tela; a confirmação vem antes de mesclar.
        bottomBar = if (list != null && list.size >= 2 && ids.size in 2..10) ({
            BottomAction("Mesclar contatos", enabled = canMerge, loading = runner.isRunning, testTag = "contacts.mesclar.confirmar") { confirm = true }
        }) else null,
    ) {
        when {
            ids.size < 2 -> EmptyStateView("Selecione ao menos 2 contatos", "Marque os duplicados na lista e use Mesclar contatos.", "person.2")
            ids.size > 10 -> EmptyStateView("Selecione no máximo 10 contatos", "Volte à lista e revise a seleção.", "person.2")
            else -> when (val s = contacts) {
                LoadState.Idle, LoadState.Loading -> LoadingStateView()
                is LoadState.Failed -> ErrorStateView(s.error) { load() }
                is LoadState.Loaded -> if (s.value.size < 2) {
                    EmptyStateView("Contatos não encontrados", "Algum dos contatos selecionados foi excluído.", "questionmark.folder")
                } else {
                    OrvyaForm(enabled = !runner.isRunning) {
                        FormSection(
                            "Contato mantido",
                            footer = "Processos, atendimentos, documentos, honorários e despesas passam para o contato mantido; os demais são excluídos.",
                        ) {
                            s.value.forEach { c -> ChoiceRow(keepId == c.id, c.name, c.kindLabel) { keepId = c.id } }
                        }
                        ContactLabels.mergeFields.filter { (key, _) -> s.value.any { it.mergeDisplay(key).isNotEmpty() } }.forEach { (key, label) ->
                            FormSection(label) {
                                s.value.forEach { c ->
                                    val value = c.mergeDisplay(key)
                                    ChoiceRow((choices[key] ?: keepId) == c.id, value.ifEmpty { "—" }, c.name) { choices = choices + (key to c.id) }
                                }
                            }
                        }
                        FormSection("Telefones e e-mails", footer = "Telefones, e-mails, sites e endereços de todos se somam no contato mantido.") {
                            s.value.forEach { c ->
                                FormRow {
                                    Column(Modifier.weight(1f)) {
                                        Text(c.name, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                                        Text(c.phones.joinToString(", ") { it.number }.nilIfBlank ?: "—", style = Orvya.type.caption, color = Orvya.colors.ink)
                                        Text(c.emails.joinToString(", ") { it.address }, style = Orvya.type.caption, color = Orvya.colors.graphite)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    val keepName = list?.firstOrNull { it.id == keepId }?.name ?: ""
    OrvyaDialog(
        visible = confirm,
        onDismiss = { confirm = false },
        title = "Mesclar contatos",
        message = "Os ${list?.size ?: 0} contatos serão mesclados em \"$keepName\". Esta ação não pode ser desfeita.",
        buttons = listOf(
            DialogButton("Mesclar", DialogRole.DESTRUCTIVE) { scope.launch { merge() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}

@Composable
private fun ChoiceRow(selected: Boolean, title: String, subtitle: String, onClick: () -> Unit) {
    FormRow(Modifier.semantics { this.selected = selected }, onClick = onClick) {
        Column(Modifier.weight(1f)) {
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Text(subtitle, style = Orvya.type.caption, color = Orvya.colors.graphite)
        }
        if (selected) {
            Spacer(Modifier.width(8.dp))
            Icon(sfIcon("checkmark"), contentDescription = null, tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
        }
    }
}

private fun importedText(n: Int) = "$n ${if (n == 1) "contato importado" else "contatos importados"}"
private fun linesText(n: Int) = "$n ${if (n == 1) "linha não importada" else "linhas não importadas"}"

/** Importar planilha de contatos (CSV, até 5.000 linhas): modelo, envio, linhas rejeitadas e reimportação. */
@Composable
internal fun ContactImportView(onClose: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val runner = rememberActionRunner()
    val service = remember(session.client) { ContactsService(session.client) }

    var file by remember { mutableStateOf<PickedFile?>(null) }
    var result by remember { mutableStateOf<ContactImportResult?>(null) }
    var createdTotal by remember { mutableStateOf(0) }
    var rejected by remember { mutableStateOf("") }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            val picked = withContext(Dispatchers.IO) { runCatching { readPickedFile(context, uri, "contatos.csv") }.getOrNull() }
            when {
                picked == null -> toasts.error("Não foi possível ler o arquivo.")
                picked.size > 5 * 1024 * 1024 -> toasts.error("A planilha passa de 5 MB.")
                else -> file = picked.copy(mimeType = "text/csv")
            }
        }
    }

    suspend fun send(data: ByteArray, name: String) {
        var received: ContactImportResult? = null
        val ok = runner.run { received = service.importCSV(data, name) }
        val r = received
        if (!ok || r == null) {
            runner.error?.let { toasts.error(it.fieldMessages["file"] ?: it.userMessage) }
            return
        }
        createdTotal += r.createdCount
        result = r
        rejected = r.rejectedCsv
        when {
            r.errors.isEmpty() -> if (r.createdCount > 0) toasts.success("${importedText(r.createdCount)}.") else toasts.info("Nenhum contato foi encontrado na planilha.")
            r.createdCount > 0 -> toasts.info("${importedText(r.createdCount)}. ${linesText(r.errors.size)}. Corrija as linhas rejeitadas e reimporte.")
            else -> toasts.error("Nenhum contato foi importado. ${linesText(r.errors.size)}. Corrija as linhas rejeitadas e reimporte.")
        }
    }

    fun share(data: ByteArray, name: String) {
        val f = ContactsLocalFile.write(context, data, name)
        if (f == null) toasts.error("Não foi possível gerar o arquivo.") else shareFile(context, f, "text/csv")
    }

    val current = result
    OrvyaScreen(
        title = "Importar contatos",
        navigationIcon = NavIcon.None,
        leading = {
            TopBarTextButton(if (current == null) "Cancelar" else "Concluir", enabled = !runner.isRunning) { onClose() }
        },
        // Ação principal fixa embaixo: "Importar contatos" antes do envio e "Reimportar linhas rejeitadas" enquanto houver
        // linhas a corrigir. Importado sem rejeitadas, a folha fica só com o "Concluir" do topo.
        bottomBar = when {
            current == null -> ({
                BottomAction(
                    "Importar contatos",
                    enabled = file != null && !session.contactsReadOnly,
                    loading = runner.isRunning,
                    testTag = "contacts.import.enviar",
                ) { file?.let { f -> scope.launch { send(f.data, f.name) } } }
            })
            current.errors.isNotEmpty() -> ({
                BottomAction(
                    "Reimportar linhas rejeitadas",
                    enabled = rejected.isNotBlank(),
                    loading = runner.isRunning,
                    testTag = "contacts.import.reenviar",
                ) { scope.launch { send(rejected.toByteArray(), "contatos-rejeitados.csv") } }
            })
            else -> null
        },
    ) {
        OrvyaForm(enabled = !runner.isRunning) {
            if (current != null) {
                FormSection {
                    FormRow(Modifier.testTag("contacts.import.created")) {
                        Text("${importedText(createdTotal)}.", style = Orvya.type.body, color = Orvya.colors.ink)
                    }
                }
                if (current.errors.isNotEmpty()) {
                    FormSection(linesText(current.errors.size)) {
                        current.errors.forEach { e ->
                            FormRow { Text("Linha ${e.line}: ${e.message}", style = Orvya.type.footnote, color = Orvya.colors.statusDanger) }
                        }
                    }
                    FormSection("Corrigir linhas rejeitadas (CSV)", footer = "Só estas linhas são reenviadas.") {
                        FormMultilineField("Linhas rejeitadas", rejected, { rejected = it }, minLines = 4)
                        if (rejected.isNotEmpty()) {
                            FormButton("Baixar linhas rejeitadas", icon = "square.and.arrow.down") {
                                share(rejected.toByteArray(), "contatos-rejeitados.csv")
                            }
                        }
                    }
                }
            } else {
                FormSection {
                    FormRow {
                        Text(
                            "Arquivo .csv no formato da planilha modelo, com até 5.000 contatos (nome, tipo, cliente, cpf_cnpj, email, telefone).",
                            style = Orvya.type.footnote,
                            color = Orvya.colors.ink,
                        )
                    }
                    FormButton("Baixar planilha modelo", Modifier.testTag("contacts.import.modelo"), icon = "tablecells") {
                        share(("﻿" + ContactImportResult.TEMPLATE_CSV).toByteArray(), "modelo-contatos.csv")
                    }
                }
                FormSection("Planilha") {
                    file?.let { f ->
                        FormRow {
                            Icon(sfIcon("doc.text"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(16.dp))
                            Text(f.name, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                            Text(BR.fileSize(f.size), style = Orvya.type.caption, color = Orvya.colors.graphite)
                        }
                    }
                    // Campo cinza de adicionar, como o "Escolher arquivos" dos documentos.
                    AddFieldButton(
                        if (file == null) "Escolher planilha" else "Trocar planilha",
                        icon = "folder",
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp).fillMaxWidth().testTag("contacts.import.escolher"),
                        enabled = !runner.isRunning,
                    ) {
                        runCatching { importer.launch(arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/csv", "text/*")) }
                            .onFailure { toasts.error("Seletor de arquivos indisponível.") }
                    }
                }
            }
        }
    }
}
