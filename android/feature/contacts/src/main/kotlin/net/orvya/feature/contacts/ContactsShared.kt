package net.orvya.feature.contacts

import android.content.Context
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
import androidx.compose.foundation.text.selection.SelectionContainer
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.nav.LocalNavigator
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.LocalSheetContext
import net.orvya.core.nav.LocalStackDepth
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.session.LocalSession
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.AddFieldButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.SuggestSearchList
import net.orvya.core.ui.sfIcon
import net.orvya.feature.contacts.data.ConsultationHTML
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.OfficeAction
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType
import net.orvya.kit.can

// Componentes compartilhados pelas telas de Contatos, Atendimentos e Documentos.

// MARK: - Texto rico (HTML sanitizado do servidor → AnnotatedString)

/**
 * Converte o HTML dos registros (já sanitizado no servidor) em texto com negrito, itálico, riscado, links e listas.
 * Não executa nada do HTML: só reconhece um conjunto pequeno de marcas; o resto vira texto puro.
 */
internal object ContactsRichText {
    fun attributed(html: String, linkColor: androidx.compose.ui.graphics.Color): AnnotatedString = buildAnnotatedString {
        var bold = 0
        var italic = 0
        var strike = 0
        val links = ArrayList<String?>()
        val lists = ArrayList<Pair<Boolean, Int>>()
        var needsBreak = false
        var lineStart = true

        fun newline() {
            if (!lineStart) {
                append("\n")
                lineStart = true
            }
        }

        fun appendText(raw: String) {
            val text = ConsultationHTML.decodeEntities(raw).replace("\n", " ")
            if (text.isBlank() && lineStart) return
            if (needsBreak) {
                newline()
                needsBreak = false
            }
            val piece = if (lineStart) text.trimStart(' ') else text
            val style = SpanStyle(
                fontWeight = if (bold > 0) FontWeight.SemiBold else null,
                fontStyle = if (italic > 0) FontStyle.Italic else null,
                textDecoration = if (strike > 0) TextDecoration.LineThrough else null,
            )
            val link = links.lastOrNull()
            if (link != null) {
                withLink(LinkAnnotation.Url(link, TextLinkStyles(SpanStyle(color = linkColor, textDecoration = TextDecoration.Underline)))) {
                    pushStyle(style)
                    append(piece)
                    pop()
                }
            } else {
                pushStyle(style)
                append(piece)
                pop()
            }
            lineStart = false
        }

        for (m in Regex("<[^>]+>|[^<]+").findAll(html)) {
            val token = m.value
            if (!token.startsWith("<")) {
                appendText(token)
                continue
            }
            val closing = token.startsWith("</")
            val name = token.trim('<', '/', '>').split(' ', '/').firstOrNull()?.lowercase() ?: ""
            when (name) {
                "strong", "b" -> bold += if (closing) -1 else 1
                "em", "i" -> italic += if (closing) -1 else 1
                "s", "del", "strike" -> strike += if (closing) -1 else 1
                "a" -> if (closing) {
                    if (links.isNotEmpty()) links.removeAt(links.lastIndex)
                } else {
                    val url = href(token)?.let { ConsultationHTML.decodeEntities(it) }
                    val scheme = url?.substringBefore(':', "")?.lowercase()
                    links += url?.takeIf { scheme in listOf("http", "https", "mailto", "tel") }
                }
                "br" -> {
                    newline()
                    needsBreak = false
                }
                "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "tr" -> {
                    if (closing) needsBreak = true else newline()
                    if (name.startsWith("h") && name.length == 2) bold += if (closing) -1 else 1
                }
                "ul", "ol" -> if (closing) {
                    if (lists.isNotEmpty()) lists.removeAt(lists.lastIndex)
                    needsBreak = true
                } else {
                    newline()
                    lists += (name == "ol") to 0
                }
                "li" -> if (closing) {
                    needsBreak = true
                } else {
                    newline()
                    needsBreak = false
                    var marker = "• "
                    if (lists.isNotEmpty()) {
                        val last = lists.removeAt(lists.lastIndex)
                        val next = last.first to last.second + 1
                        if (next.first) marker = "${next.second}. "
                        lists += next
                    }
                    append("   ".repeat(maxOf(0, lists.size - 1)) + marker)
                    lineStart = false
                }
            }
            bold = maxOf(0, bold)
            italic = maxOf(0, italic)
            strike = maxOf(0, strike)
        }
    }

    /** Valor do atributo `href` de uma marca `<a …>`. */
    fun href(tag: String): String? = Regex("href\\s*=\\s*\"([^\"]*)\"").find(tag)?.groupValues?.get(1)
}

/** Registro em texto rico, selecionável, com links tocáveis. */
@Composable
internal fun ContactsHTMLText(html: String, modifier: Modifier = Modifier) {
    val color = Orvya.colors.brandPrimary
    val text = remember(html, color) { ContactsRichText.attributed(html, color) }
    SelectionContainer(modifier.fillMaxWidth()) {
        Text(text, style = Orvya.type.body, color = Orvya.colors.ink)
    }
}

// MARK: - Máscaras

internal object ContactsMasks {
    fun digits(s: String): String = s.filter { it.isDigit() }
    fun cpf(s: String): String = trimmed(BR.mask(digits(s).take(11), "###.###.###-##"))
    fun cnpj(s: String): String = trimmed(BR.mask(digits(s).take(14), "##.###.###/####-##"))
    fun cep(s: String): String = trimmed(BR.mask(digits(s).take(8), "#####-###"))
    fun phone(s: String): String {
        val d = digits(s).take(11)
        return trimmed(BR.mask(d, if (d.length > 10) "(##) #####-####" else "(##) ####-####"))
    }
    fun cnj(s: String): String = trimmed(BR.mask(digits(s).take(20), "#######-##.####.#.##.####"))

    /**
     * Tira a pontuação do fim: `BR.mask` escreve o separador seguinte antes do próximo dígito. Sem isso, o telefone
     * apagado ficava "(" (e passava pelo "Obrigatório") e apagar parava no separador que a máscara repunha.
     */
    private fun trimmed(masked: String): String = masked.trimEnd { !it.isDigit() }
}

// MARK: - Campos de formulário

/** Opções de seletor a partir das tabelas de rótulos (`[(valor, rótulo)]`). */
internal fun options(table: List<Pair<String, String>>): List<ChoiceOption<String>> = table.map { ChoiceOption(it.first, it.second) }

/** Membros do escritório (`/lookups/members`), carregados uma vez por tela. */
@Composable
internal fun rememberMembers(): List<MemberLookup> {
    val session = LocalSession.current
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    LaunchedEffect(Unit) {
        if (members.isEmpty()) members = runCatching { LookupService(session.client).members() }.getOrDefault(emptyList())
    }
    return members
}

/** Seleção de um membro do escritório (`/lookups/members`, só ativos), em menu. */
@Composable
internal fun ContactsMemberSelect(
    title: String,
    selection: String?,
    onSelect: (String?) -> Unit,
    allowsNone: Boolean = true,
    noneLabel: String = "Selecione",
    testTag: String? = null,
) {
    val members = rememberMembers()
    val list = buildList {
        if (allowsNone || selection == null) add(ChoiceOption<String?>(null, noneLabel))
        members.filter { it.status == null || it.status == "ACTIVE" || it.userId == selection }.forEach { add(ChoiceOption<String?>(it.userId, it.name)) }
    }
    FormPicker(title, list, selection, onSelect, Modifier.testTag(testTag ?: "member.$title"))
}

/** Seleção de vários contatos (clientes do atendimento) pela busca `/suggest?type=contact`. */
@Composable
internal fun ContactsMultiContactPicker(
    title: String,
    selection: List<SuggestOption>,
    onChange: (List<SuggestOption>) -> Unit,
    addLabel: String = "Adicionar cliente",
) {
    var presented by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth()) {
        selection.forEach { option ->
            Row(
                Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = OrvyaLayout.margin, end = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(sfIcon("person"), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(16.dp))
                Text(option.label, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                ActionIconButton("minus.circle.fill", "Remover ${option.label}", tint = Orvya.colors.statusDanger) {
                    onChange(selection.filterNot { it.id == option.id })
                }
            }
        }
        // Campo cinza de adicionar, sem o texto azul de link.
        AddFieldButton(addLabel, icon = "plus", modifier = Modifier.padding(horizontal = OrvyaLayout.margin, vertical = 8.dp).testTag("picker.contacts.add")) {
            presented = true
        }
    }
    OrvyaSheet(visible = presented, onDismiss = { presented = false }) {
        SuggestSearchList(type = SuggestType.CONTACT, title = title) { option ->
            if (selection.none { it.id == option.id }) onChange(selection + option)
            presented = false
        }
    }
}

// MARK: - Arquivos gerados no aparelho

internal object ContactsLocalFile {
    /** Grava um arquivo gerado no app (planilha modelo, linhas rejeitadas) no diretório temporário da sessão. */
    fun write(context: Context, data: ByteArray, name: String): File? = runCatching {
        val dir = File(TemporaryFiles.directory(context), UUID.randomUUID().toString()).apply { mkdirs() }
        File(dir, name).apply { writeBytes(data) }
    }.getOrNull()
}

// MARK: - Permissões e textos

/** Escrita bloqueada (escritório somente leitura ou impersonação só leitura). */
internal val SessionStore.contactsReadOnly: Boolean get() = me?.isReadOnly ?: true

/** Honorários e despesas do contato (web: `honoraries.access`; o servidor confere o plano `billing`). */
internal val SessionStore.contactsCanSeeMoney: Boolean
    get() = (member?.can(OfficeAction.HONORARIES_ACCESS) ?: false) && (me?.feature("billing") ?: false)

internal val SessionStore.contactsIsAdmin: Boolean get() = member?.can(OfficeAction.ADMIN_ACCESS) ?: false

internal object ContactsPlural {
    fun contacts(n: Int) = "$n ${if (n == 1) "contato" else "contatos"}"
    fun documents(n: Int) = "$n ${if (n == 1) "documento" else "documentos"}"
    fun consultations(n: Int) = "$n ${if (n == 1) "atendimento" else "atendimentos"}"
}

/** Particípios das mensagens de lote ("excluído", "excluídos", "excluído"). */
internal data class BatchWords(val one: String, val many: String, val verb: String)

/** Resultado agregado de ações em lote: "3 contatos atualizados com sucesso." / parcial / nenhum. */
internal object ContactsBatchMessage {
    fun show(ok: Int, failed: Int, total: Int, noun: (Int) -> String, done: BatchWords, detail: String?, toasts: ToastCenter) {
        val reason = detail?.let { " $it" } ?: ""
        when {
            failed == 0 -> toasts.success("${noun(ok)} ${if (ok == 1) done.one else done.many} com sucesso.")
            ok > 0 -> toasts.error(
                "$ok de $total ${done.many}. $failed não ${if (failed == 1) "pôde ser ${done.verb}" else "puderam ser ${done.verb}s"}.$reason",
            )
            else -> toasts.error((if (failed == 1) "O registro não foi ${done.verb}." else "Nenhum dos $failed registros foi ${done.verb}.") + reason)
        }
    }
}

// MARK: - Carregamento sob demanda e retorno à tela

/**
 * Seções carregadas sob demanda (uma por aba), com carregando, erro e nova tentativa. Mudar `reloadKey` relê; o valor
 * anterior fica na tela durante a nova carga.
 */
@Composable
internal fun <T> ContactsAsyncRows(reloadKey: Any, load: suspend () -> T, rows: @Composable (T) -> Unit) {
    var value by remember { mutableStateOf<Result<T>?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(reloadKey, attempt) {
        try {
            value = Result.success(load())
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            if (value?.isSuccess != true) value = Result.failure(e)
        }
    }
    val v = value
    when {
        v == null -> Box(Modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) { ProgressSpinner() }
        v.isFailure -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(v.exceptionOrNull()!!) { attempt++ } }
        else -> @Suppress("UNCHECKED_CAST") rows(v.getOrNull() as T)
    }
}

/**
 * Chama `action` quando a tela volta a ficar no topo depois de outra cobri-la (o `onAppear` repetido do iOS: volta do
 * detalhe, da edição ou da exclusão).
 */
@Composable
internal fun OnReturn(action: suspend () -> Unit) {
    val stack = LocalNavigator.current
    val depth = LocalStackDepth.current
    val router = LocalRouter.current
    val inSheet = LocalSheetContext.current != null
    val covered = stack.depth > depth || (!inSheet && depth == 0 && router.sheet != null)
    var wasCovered by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(covered) {
        if (covered) {
            wasCovered = true
        } else if (wasCovered) {
            wasCovered = false
            scope.launch { action() }
        }
    }
}

/** Linha com o texto em grafite (estado vazio dentro de seções). */
@Composable
internal fun SecondaryRow(text: String, modifier: Modifier = Modifier, detail: String? = null) {
    Column(
        modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = OrvyaLayout.margin, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(text, style = Orvya.type.body, color = Orvya.colors.graphite)
        if (detail != null) Text(detail, style = Orvya.type.caption, color = Orvya.colors.graphite)
    }
}
