package net.orvya.core.files

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.ToastCenter
import net.orvya.core.theme.Orvya
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.MenuItem
import net.orvya.core.ui.OrvyaDropdown
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.SoftCard
import net.orvya.core.ui.sfIcon
import net.orvya.core.ui.testId
import net.orvya.kit.BR
import net.orvya.kit.DownloadedFile
import net.orvya.kit.MultipartForm

/** Arquivo escolhido para envio (multipart). */
data class PickedFile(val id: String = UUID.randomUUID().toString(), val name: String, val data: ByteArray, val mimeType: String) {
    val size: Int get() = data.size

    override fun equals(other: Any?) = other is PickedFile && other.id == id
    override fun hashCode() = id.hashCode()

    companion object {
        fun of(name: String, data: ByteArray, mimeType: String? = null) =
            PickedFile(name = name, data = data, mimeType = mimeType ?: MultipartForm.mimeType(name.substringAfterLast('.', "")))
    }
}

fun MultipartForm.addFiles(name: String, files: List<PickedFile>): MultipartForm = apply {
    files.forEach { addFile(name, it.data, it.name, it.mimeType) }
}

/** Arquivos baixados num diretório próprio da sessão (limpo ao sair da conta e ao trocar de escritório). */
object TemporaryFiles {
    fun directory(context: Context) = File(context.cacheDir, "orvya-downloads")

    fun write(context: Context, file: DownloadedFile): File {
        val dir = File(directory(context), UUID.randomUUID().toString()).apply { mkdirs() }
        val safe = file.fileName.replace("/", "-").ifEmpty { "arquivo" }
        return File(dir, safe).apply { writeBytes(file.data) }
    }

    fun purge(context: Context) {
        directory(context).deleteRecursively()
    }

    fun uri(context: Context, file: File): Uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
}

/** Lê um arquivo escolhido pelo seletor do sistema. */
fun readPickedFile(context: Context, uri: Uri, fallbackName: String = "arquivo"): PickedFile? {
    val resolver = context.contentResolver
    var name = fallbackName
    resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0)?.let { name = it }
    }
    val mime = resolver.getType(uri)
    if (!name.contains('.') && mime != null) {
        MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)?.let { name = "$name.$it" }
    }
    val data = resolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
    return PickedFile.of(name, data, mime)
}

/** Abre o arquivo no visualizador do aparelho (no iPhone, o Quick Look), com a opção de compartilhar se não houver app. */
fun openFile(context: Context, file: File, mimeType: String) {
    val uri = TemporaryFiles.uri(context, file)
    val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, mimeType).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    try {
        context.startActivity(view)
    } catch (_: ActivityNotFoundException) {
        shareFile(context, file, mimeType)
    }
}

/** Compartilhar/salvar um arquivo pela folha do sistema. */
fun shareFile(context: Context, file: File, mimeType: String, title: String = "Compartilhar") {
    val uri = TemporaryFiles.uri(context, file)
    val send = Intent(Intent.ACTION_SEND).setType(mimeType).putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = ClipData.newRawUri(file.name, uri)
    context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Compartilhar texto (link, código) pela folha do sistema. */
fun shareText(context: Context, text: String, title: String = "Compartilhar") {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Abre um endereço no navegador do aparelho. */
fun openUrl(context: Context, url: String) {
    runCatching {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/** Copia um texto para a área de transferência. */
fun copyToClipboard(context: Context, text: String, label: String = "Orvya") {
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
    cm.setPrimaryClip(android.content.ClipData.newPlainText(label, text))
}

/**
 * Baixa um arquivo da API e abre a visualização do aparelho (o `FilePreviewer` do iOS), mostrando "Baixando…" enquanto
 * isso. Use `previewer.open { service.download(id) }` e coloque `FilePreviewOverlay(previewer)` na tela.
 */
@Stable
class FilePreviewer(private val context: Context, private val toasts: ToastCenter) {
    var downloading by mutableStateOf(false)
        private set

    suspend fun open(fetch: suspend () -> DownloadedFile) {
        if (downloading) return
        downloading = true
        try {
            val file = fetch()
            val local = withContext(Dispatchers.IO) { TemporaryFiles.write(context, file) }
            openFile(context, local, file.mimeType)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            downloading = false
        }
    }

    /** Baixa e entrega o arquivo à folha de compartilhar (salvar em Arquivos, enviar). */
    suspend fun share(fetch: suspend () -> DownloadedFile) {
        if (downloading) return
        downloading = true
        try {
            val file = fetch()
            val local = withContext(Dispatchers.IO) { TemporaryFiles.write(context, file) }
            shareFile(context, local, file.mimeType)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            toasts.error(e)
        } finally {
            downloading = false
        }
    }
}

@Composable
fun rememberFilePreviewer(): FilePreviewer {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    return remember { FilePreviewer(context.applicationContext, toasts) }
}

/** "Baixando…" sobre a tela enquanto o arquivo é baixado. */
@Composable
fun FilePreviewOverlay(previewer: FilePreviewer) {
    if (!previewer.downloading) return
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        SoftCard(Modifier.width(160.dp), padding = 20.dp) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ProgressSpinner()
                Spacer(Modifier.width(12.dp))
                Text("Baixando…", style = Orvya.type.subheadline, color = Orvya.colors.ink)
            }
        }
    }
}

/**
 * Botão "Anexar" com as origens do aparelho: Arquivos, Fotos e câmera (o `AttachmentPicker` do iOS). Desenhado como campo
 * de adicionar.
 */
@Composable
fun AttachmentPicker(
    files: List<PickedFile>,
    onFilesChange: (List<PickedFile>) -> Unit,
    modifier: Modifier = Modifier,
    maxFiles: Int = MultipartForm.MAX_FILES,
    mimeTypes: Array<String> = arrayOf("*/*"),
    label: String = "Anexar",
    allowsMultiple: Boolean = true,
) {
    val context = LocalContext.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    var menu by remember { mutableStateOf(false) }
    var cameraFile by remember { mutableStateOf<File?>(null) }

    fun add(new: List<PickedFile>) {
        val out = files.toMutableList()
        for (f in new) {
            if (out.size >= maxFiles) {
                toasts.error("Envie até $maxFiles arquivos por vez.")
                break
            }
            if (f.size > MultipartForm.MAX_FILE_BYTES) {
                toasts.error("${f.name} passa de 25 MB.")
                continue
            }
            out += f
        }
        onFilesChange(out)
    }

    fun read(uris: List<Uri>, prefix: String? = null) {
        scope.launch {
            val picked = withContext(Dispatchers.IO) {
                uris.mapIndexedNotNull { i, uri -> runCatching { readPickedFile(context, uri, prefix?.let { "$it-${i + 1}" } ?: "arquivo") }.getOrNull() }
            }
            add(picked)
        }
    }

    val documents = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris -> if (uris.isNotEmpty()) read(uris) }
    val single = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> if (uri != null) read(listOf(uri)) }
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(maxItems = maxOf(2, minOf(maxFiles, 20)))) { uris ->
        if (uris.isNotEmpty()) read(uris, "foto")
    }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        val f = cameraFile
        if (ok && f != null) add(listOf(PickedFile.of("foto-${System.currentTimeMillis() / 1000}.jpg", f.readBytes(), "image/jpeg")))
    }

    Box(modifier.fillMaxWidth()) {
        AddFieldButton(label, icon = "paperclip", modifier = Modifier.testId("attachment.add")) { menu = true }
        OrvyaDropdown(
            menu, { menu = false },
            listOf(
                MenuItem("Escolher arquivo", icon = "folder") { if (allowsMultiple) documents.launch(mimeTypes) else single.launch(mimeTypes) },
                MenuItem("Fotos", icon = "photo.on.rectangle") {
                    photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
                },
                MenuItem("Tirar foto", icon = "camera") {
                    val dir = File(context.cacheDir, "orvya-camera").apply { mkdirs() }
                    val f = File(dir, "foto-${UUID.randomUUID()}.jpg")
                    cameraFile = f
                    runCatching { camera.launch(TemporaryFiles.uri(context, f)) }.onFailure { toasts.error("Câmera indisponível.") }
                },
            ),
        )
    }
}

/** Lista dos arquivos escolhidos, com remover. */
@Composable
fun PickedFilesList(files: List<PickedFile>, onFilesChange: (List<PickedFile>) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth()) {
        files.forEach { f ->
            Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(sfIcon("doc"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(f.name, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
                    Text(BR.fileSize(f.size), style = Orvya.type.caption, color = Orvya.colors.graphite)
                }
                ActionIconButton("xmark.circle.fill", "Remover ${f.name}", tint = Orvya.colors.graphite) {
                    onFilesChange(files.filterNot { it.id == f.id })
                }
            }
        }
    }
}

/** Formato da borda arredondada usada nas miniaturas. */
val ThumbShape = RoundedCornerShape(8.dp)
