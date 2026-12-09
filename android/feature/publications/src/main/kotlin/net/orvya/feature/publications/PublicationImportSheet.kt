package net.orvya.feature.publications

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import net.orvya.core.files.readPickedFile
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.OrvyaTextInput
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.SegmentedControl
import net.orvya.feature.publications.data.PublicationImportLineError
import net.orvya.feature.publications.data.PublicationImportPayload
import net.orvya.feature.publications.data.PublicationsService
import net.orvya.kit.ApiError

private enum class ImportMode(val label: String) { FILE("Arquivo"), PASTE("Colar conteúdo") }

private const val IMPORT_EXAMPLE =
    "data;diario;conteudo;cnj\n20/10/2026;DJE-SP;\"Intimação: manifeste-se a parte no prazo de 15 dias.\";1000123-45.2026.8.26.0100"

@OptIn(ExperimentalSerializationApi::class)
private val prettyJson = Json {
    prettyPrint = true
    prettyPrintIndent = "  "
}

/** Lista JSON das linhas recusadas, para correção no campo ("Reimportar somente rejeitadas"). */
internal fun importPrettyJson(items: List<JsonElement>): String = prettyJson.encodeToString(JsonArray.serializer(), JsonArray(items))

/** Texto do arquivo em UTF-8 ou, se não for UTF-8 válido, em Latin-1 (como o iOS). */
private fun decodeText(bytes: ByteArray): String = try {
    Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)
        .decode(ByteBuffer.wrap(bytes)).toString()
} catch (e: CharacterCodingException) {
    String(bytes, Charsets.ISO_8859_1)
}

/**
 * Importação manual de publicações: arquivo `.csv`/`.json` ou conteúdo colado. As válidas são gravadas; as recusadas
 * voltam ao campo para correção ("Reimportar somente rejeitadas").
 */
@Composable
internal fun PublicationImportSheet(onLockChange: (Boolean) -> Unit = {}, onClose: () -> Unit, onDone: () -> Unit) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var mode by remember { mutableStateOf(ImportMode.FILE) }
    var fileName by remember { mutableStateOf<String?>(null) }
    var fileText by remember { mutableStateOf<String?>(null) }
    var text by remember { mutableStateOf("") }
    var errors by remember { mutableStateOf<List<PublicationImportLineError>>(emptyList()) }
    var saved by remember { mutableStateOf(false) }
    var running by remember { mutableStateOf(false) }
    var showExample by remember { mutableStateOf(false) }

    LaunchedEffect(running) { onLockChange(running) }
    BackHandler(enabled = running) { }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val picked = withContext(Dispatchers.IO) { runCatching { readPickedFile(context, uri, "publicacoes") }.getOrNull() }
            if (picked != null) {
                fileText = decodeText(picked.data)
                fileName = picked.name
            } else {
                toasts.error("Não foi possível ler o arquivo.")
            }
        }
    }

    fun close() {
        if (saved) onDone()
        onClose()
    }

    suspend fun run() {
        val raw: String
        if (mode == ImportMode.FILE) {
            val f = fileText
            if (f == null) {
                toasts.error("Selecione um arquivo .csv ou .json.")
                return
            }
            raw = f
        } else {
            raw = text
        }
        val payload = try {
            PublicationImportPayload.parse(raw)
        } catch (e: PublicationImportPayload.ParseError) {
            toasts.error(if (e.kind == PublicationImportPayload.ParseError.Kind.INVALID_JSON) "JSON inválido." else "Informe o conteúdo a importar.")
            return
        }
        running = true
        try {
            val r = PublicationsService(session.client).importPublications(payload)
            val imported = PubText.count(r.imported, "publicação importada", "publicações importadas")
            val ignored = PubText.count(r.rejected, "linha ignorada", "linhas ignoradas")
            if (r.rejected == 0) {
                toasts.success("$imported.")
                running = false
                onDone()
                onClose()
                return
            }
            if (r.imported > 0) {
                toasts.error("$imported; $ignored. Corrija as linhas rejeitadas e reimporte.")
            } else {
                toasts.error("Nenhuma publicação foi importada; $ignored. Corrija as linhas rejeitadas e reimporte.")
            }
            errors = r.errors
            saved = saved || r.imported > 0
            mode = ImportMode.PASTE
            fileName = null
            fileText = null
            text = importPrettyJson(r.rejectedItems)
        } catch (e: ApiError) {
            val lines = PublicationImportPayload.lineErrors(e)
            if (lines.isNotEmpty()) {
                errors = lines
                toasts.error("Nenhuma publicação foi importada; ${PubText.count(lines.size, "linha", "linhas")} com erro. Corrija as linhas indicadas e importe de novo.")
            } else {
                toasts.error(e)
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            running = false
        }
    }

    OrvyaScreen(
        title = "Importar publicações",
        // O X das demais folhas, com o texto de antes como rótulo.
        navigationIcon = NavIcon.Close(if (errors.isEmpty()) "Cancelar" else "Fechar") { if (!running) close() },
        // Importar (ou reimportar as rejeitadas) fixo embaixo; sobe com o teclado ao colar o conteúdo.
        bottomBar = {
            BottomAction(if (saved) "Reimportar rejeitadas" else "Importar publicações", loading = running, testTag = "publications.importar.enviar") {
                scope.launch { run() }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 10.dp)) {
                    Text(
                        "CSV com as colunas data; diário; conteúdo; número CNJ ou JSON com a lista de publicações.",
                        style = Orvya.type.footnote,
                        color = Orvya.colors.graphite,
                    )
                    SegmentedControl(
                        ImportMode.entries.map { ChoiceOption(it, it.label) },
                        mode,
                        { mode = it },
                        Modifier.padding(top = 10.dp).testTag("publications.importar.forma"),
                    )
                }
                RowDivider()
            }
            if (mode == ImportMode.FILE) {
                FormSection {
                    // Campo cinza, como o "Anexar" (sem o texto azul de link); escolhido, mostra o nome do arquivo.
                    AddFieldButton(
                        fileName ?: "Escolher arquivo .csv ou .json",
                        icon = "doc",
                        modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("publications.importar.arquivo"),
                    ) {
                        picker.launch(arrayOf("text/csv", "text/comma-separated-values", "application/json", "text/plain", "text/*"))
                    }
                    if (fileName != null) {
                        FormButton("Remover arquivo", destructive = true) {
                            fileName = null
                            fileText = null
                        }
                    }
                }
            } else {
                FormSection("Conteúdo (CSV ou JSON)") {
                    OrvyaTextInput(
                        text,
                        { text = it },
                        IMPORT_EXAMPLE,
                        Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp).testTag("publications.importar.texto"),
                        style = Orvya.type.callout.copy(fontFamily = FontFamily.Monospace),
                        singleLine = false,
                        minLines = 6,
                        maxLines = 16,
                        capitalization = KeyboardCapitalization.None,
                        autoCorrect = false,
                    )
                    RowDivider()
                }
            }
            FormSection {
                PubDisclosure("Ver exemplo de CSV", showExample, { showExample = !showExample }) {
                    SelectionContainer {
                        Text(IMPORT_EXAMPLE, style = Orvya.type.caption.copy(fontFamily = FontFamily.Monospace), color = Orvya.colors.ink)
                    }
                }
            }
            if (errors.isNotEmpty()) {
                FormSection("Linhas não importadas", modifier = Modifier.testTag("publications.importar.erros")) {
                    PubNoteRow(
                        if (saved) "As demais já foram salvas. Corrija o conteúdo acima e reimporte."
                        else "Nenhuma publicação foi importada. Corrija as linhas indicadas e importe de novo.",
                        color = Orvya.colors.ink,
                    )
                    errors.forEach { e -> PubNoteRow("Linha ${e.line}: ${e.message}", color = Orvya.colors.statusDanger) }
                }
            }
        }
    }
}
