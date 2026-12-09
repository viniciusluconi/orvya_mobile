package net.orvya.feature.account

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.util.LruCache
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.io.ByteArrayInputStream
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.orvya.core.nav.BottomAction
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.session.ToastCenter
import net.orvya.core.state.ActionRunner
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.AvatarView
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.FormTextField
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.TextLinkButton
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.data.AccountProfileService
import net.orvya.kit.ApiError
import net.orvya.kit.DownloadedFile
import net.orvya.kit.OrvyaJson
import net.orvya.kit.get
import net.orvya.kit.stringValue
import net.orvya.kit.userMessage

// Peças compartilhadas pelas telas do grupo Conta (perfil, configurações, plano, suporte, pesquisa e exclusão).

/** Executa a ação; no sucesso mostra o toast (só depois da confirmação do servidor), na falha mostra o erro. */
internal suspend fun ActionRunner.perform(toasts: ToastCenter, success: String?, action: suspend (idempotencyKey: String) -> Unit): Boolean {
    val ok = run(action)
    if (ok) {
        if (success != null) toasts.success(success)
    } else {
        val e = error
        if (e != null && e !is ApiError.Cancelled) toasts.error(e.userMessage)
    }
    return ok
}

/** Linha de status com a bolinha colorida (situação do chat, das integrações e do plano). */
@Composable
internal fun AccountStatusLine(text: String, tone: StatusTone = StatusTone.NEUTRAL) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.semantics(mergeDescendants = true) {}) {
        Box(Modifier.size(8.dp).background(tone.color(), CircleShape))
        Spacer(Modifier.width(6.dp))
        Text(text, style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 1)
    }
}

// MARK: - Imagens da API (foto do perfil e logotipo)

/** Cache em memória das imagens baixadas da API. `photoVersion` muda quando a foto do perfil é trocada ou removida. */
internal object AccountImages {
    private val cache = LruCache<String, ImageBitmap>(12)
    var photoVersion by mutableIntStateOf(0)
        private set

    fun get(key: String): ImageBitmap? = cache.get(key)
    fun put(key: String, image: ImageBitmap) { cache.put(key, image) }

    /** A foto do perfil mudou: todas as fotos (Menu e Conta) baixam a nova. */
    fun photoChanged() { photoVersion += 1 }

    /** Decodifica reduzindo imagens grandes (no máximo ~1024 px no lado maior). */
    fun decode(data: ByteArray, maxSide: Int = 1024): ImageBitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
        val bitmap = BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
        return bitmap.asImageBitmap()
    }
}

/** Imagem baixada da API pelo `ApiClient` (com cache em memória pela chave); `null` enquanto carrega ou sem imagem. */
@Composable
internal fun rememberApiImage(key: String?, fetch: suspend () -> DownloadedFile): ImageBitmap? {
    var image by remember(key) { mutableStateOf(key?.let { AccountImages.get(it) }) }
    LaunchedEffect(key) {
        if (key == null || image != null) return@LaunchedEffect
        try {
            val file = fetch()
            val decoded = withContext(Dispatchers.Default) { AccountImages.decode(file.data) }
            if (decoded != null) {
                AccountImages.put(key, decoded)
                image = decoded
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            image = null
        }
    }
    return image
}

/** Foto do perfil vinda da API (quando `hasPhoto`) ou as iniciais. */
@Composable
internal fun AccountAvatarImage(name: String, hasPhoto: Boolean, size: Dp, modifier: Modifier = Modifier) {
    val session = LocalSession.current
    if (!hasPhoto) {
        AvatarView(name, size, modifier)
        return
    }
    val key = "photo:${session.me?.user?.id}:${AccountImages.photoVersion}"
    val image = rememberApiImage(key) { AccountProfileService(session.client).photo() }
    if (image == null) {
        AvatarView(name, size, modifier)
    } else {
        androidx.compose.foundation.Image(
            image,
            contentDescription = null,
            contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            modifier = modifier.size(size).clip(CircleShape),
        )
    }
}

/**
 * Imagem escolhida no seletor de fotos, convertida para JPEG (na orientação certa) e reduzida até caber no limite do
 * servidor. `null` quando não é uma imagem ou não cabe.
 */
internal suspend fun jpegFromUri(context: Context, uri: Uri, maxBytes: Int, maxSide: Int = 1600): ByteArray? = withContext(Dispatchers.IO) {
    val bytes = runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull() ?: return@withContext null
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return@withContext null
    var sample = 1
    while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
    var bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
        ?: return@withContext null
    val rotation = runCatching {
        when (ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
    }.getOrDefault(0f)
    if (rotation != 0f) {
        bitmap = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, Matrix().apply { postRotate(rotation) }, true)
    }
    var side = maxSide.toFloat()
    while (side >= 200f) {
        val scale = minOf(1f, side / maxOf(bitmap.width, bitmap.height))
        val w = maxOf(1, (bitmap.width * scale).toInt())
        val h = maxOf(1, (bitmap.height * scale).toInt())
        val scaled = if (scale < 1f) Bitmap.createScaledBitmap(bitmap, w, h, true) else bitmap
        // Fundo branco: o JPEG não tem transparência, e o PNG transparente (logotipo) ficava com o fundo preto.
        val resized = if (!scaled.hasAlpha()) scaled else Bitmap.createBitmap(scaled.width, scaled.height, Bitmap.Config.ARGB_8888).also {
            val canvas = android.graphics.Canvas(it)
            canvas.drawColor(android.graphics.Color.WHITE)
            canvas.drawBitmap(scaled, 0f, 0f, null)
        }
        for (quality in listOf(85, 70, 55)) {
            val out = java.io.ByteArrayOutputStream()
            resized.compress(Bitmap.CompressFormat.JPEG, quality, out)
            if (out.size() <= maxBytes) return@withContext out.toByteArray()
        }
        side *= 0.7f
    }
    null
}

// MARK: - Linhas de formulário

/** Texto simples numa linha de formulário (explicações dentro das seções). */
@Composable
internal fun FormText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Orvya.colors.ink,
    style: androidx.compose.ui.text.TextStyle = Orvya.type.body,
    divider: Boolean = true,
) {
    FormRow(modifier, divider = divider) {
        Text(text, style = style, color = color, modifier = Modifier.weight(1f))
    }
}

/** Opção de uma escolha em lista (o `Picker` com `.pickerStyle(.inline)` do iOS): o marcado leva o ✓ azul à direita. */
@Composable
internal fun RadioRow(title: String, selected: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    FormRow(
        modifier.semantics { this.selected = selected },
        onClick = onClick,
        enabled = enabled,
    ) {
        Text(title, style = Orvya.type.body, color = if (enabled) Orvya.colors.ink else Orvya.colors.graphite, modifier = Modifier.weight(1f))
        if (selected) {
            Spacer(Modifier.width(12.dp))
            Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary, modifier = Modifier.size(20.dp))
        }
    }
}

/** Indicador numa linha (carregando dentro de uma seção). */
@Composable
internal fun LoadingRow() {
    FormRow { Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { ProgressSpinner() } }
}

/** Erro em linha, dentro da seção, com "Tentar novamente". */
@Composable
internal fun InlineRetryRow(error: Throwable, retry: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    FormRow {
        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusWarning, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(error.userMessage, style = Orvya.type.footnote, color = Orvya.colors.graphite, modifier = Modifier.weight(1f))
        TextLinkButton("Tentar novamente", style = Orvya.type.subheadline) { scope.launch { retry() } }
    }
}

/** Pílula de escolha (as abas de tipo da Pesquisa): a escolhida em azul. */
@Composable
internal fun CapsuleChip(title: String, selected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val tint = if (selected) Orvya.colors.brandPrimary else Orvya.colors.graphite
    Box(
        modifier.heightIn(min = 32.dp).clip(CircleShape).background(tint.copy(alpha = 0.14f))
            .semantics { this.selected = selected }
            .pressDim(role = Role.Tab, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, style = Orvya.type.subheadline.w(FontWeight.Medium), color = tint, maxLines = 1)
    }
}

/** Faixa que rola de lado, de borda a borda, com o primeiro item na margem. */
@Composable
internal fun ChipRow(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Row(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(PaddingValues(horizontal = OrvyaLayout.margin, vertical = 4.dp)),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) { content() }
}

/** Versão do app no rodapé da conta ("Orvya para Android 1.0.5 (1)"). */
internal fun appVersionText(context: Context): String {
    val info = runCatching { context.packageManager.getPackageInfo(context.packageName, 0) }.getOrNull()
    val version = info?.versionName ?: ""
    val build = info?.let { if (android.os.Build.VERSION.SDK_INT >= 28) it.longVersionCode.toString() else @Suppress("DEPRECATION") it.versionCode.toString() } ?: ""
    return "Orvya para Android $version ($build)"
}

/** Abre o aplicativo de e-mail com o endereço preenchido. */
internal fun openEmail(context: Context, address: String) {
    runCatching {
        context.startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:$address")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

// MARK: - Confirmação digitada

/** Confirmação que pede para digitar um texto (zona de perigo: "LIMPAR" ou o nome do escritório). Abre em folha. */
@Composable
internal fun AccountTypeToConfirmSheet(
    title: String,
    message: String,
    warning: String?,
    expected: String,
    confirmLabel: String,
    onDone: () -> Unit,
    onConfirm: suspend () -> Unit,
) {
    var typed by remember { mutableStateOf("") }
    var running by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    OrvyaScreen(
        title = title,
        bottomBar = {
            // A ação destrutiva fixa embaixo, em vermelho; só libera com o texto de confirmação digitado.
            BottomAction(
                confirmLabel,
                destructive = true,
                enabled = typed.trim() == expected,
                loading = running,
                testTag = "account.confirmDanger",
            ) {
                scope.launch {
                    running = true
                    onConfirm()
                    running = false
                    onDone()
                }
            }
        },
    ) {
        OrvyaForm {
            FormSection {
                FormText(message)
                if (warning != null) {
                    FormRow {
                        Icon(sfIcon("exclamationmark.triangle"), contentDescription = null, tint = Orvya.colors.statusDanger, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(12.dp))
                        Text(warning, style = Orvya.type.body, color = Orvya.colors.statusDanger, modifier = Modifier.weight(1f))
                    }
                }
            }
            FormSection("Digite $expected para confirmar") {
                FormTextField(
                    expected, typed, { typed = it },
                    modifier = Modifier.testTag("account.confirmText"),
                    capitalization = KeyboardCapitalization.None,
                )
            }
        }
    }
}

// MARK: - CEP

/** Endereço pela ViaCEP (como o web), preenchendo só o que estiver vazio. */
internal object AccountViaCep {
    data class Result(val street: String, val district: String, val city: String, val state: String)

    suspend fun lookup(cep: String): Result? {
        val digits = cep.filter { it.isDigit() }
        if (digits.length != 8) return null
        return withContext(Dispatchers.IO) {
            runCatching {
                val conn = URL("https://viacep.com.br/ws/$digits/json/").openConnection() as HttpURLConnection
                conn.connectTimeout = 10_000
                conn.readTimeout = 10_000
                try {
                    if (conn.responseCode !in 200..299) return@runCatching null
                    val obj = OrvyaJson.parseToJsonElement(conn.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8))
                    if (obj["erro"] != null) return@runCatching null
                    Result(obj["logradouro"].stringValue ?: "", obj["bairro"].stringValue ?: "", obj["localidade"].stringValue ?: "", obj["uf"].stringValue ?: "")
                } finally {
                    conn.disconnect()
                }
            }.getOrNull()
        }
    }
}

/** Some com o conteúdo do leitor de tela (enfeites). */
internal fun Modifier.a11yHidden(): Modifier = clearAndSetSemantics { }

/** Rótulo de acessibilidade explícito. */
internal fun Modifier.a11y(label: String): Modifier = semantics { contentDescription = label }

/** Coluna com a margem padrão (conteúdos fora dos formulários). */
@Composable
internal fun MarginColumn(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin)) { content() }
}
