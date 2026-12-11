package net.orvya.feature.publications

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import net.orvya.core.captain.rememberCaptainStatus
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.CaptainMention
import net.orvya.core.nav.rememberRouteOpener
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.StatusBadge
import net.orvya.kit.ActivityType
import net.orvya.kit.ApiError
import net.orvya.kit.BR
import net.orvya.kit.CaptainErrors
import net.orvya.kit.CaptainPublicationTriage
import net.orvya.kit.CaptainService
import net.orvya.kit.CaptainSuggestion
import net.orvya.kit.CaptainUrgency
import net.orvya.kit.nilIfBlank
import net.orvya.feature.publications.data.Publication

/** Tom da etiqueta de urgência da triagem (Urgente em vermelho). */
internal fun captainUrgencyTone(urgency: String): StatusTone = when (urgency) {
    "ALTA" -> StatusTone.DANGER
    "BAIXA" -> StatusTone.NEUTRAL
    else -> StatusTone.WARNING
}

/**
 * Cartão do Captain na página da publicação: a triagem guardada (lida sem gastar resposta), com a urgência, o resumo, a
 * providência, o prazo calculado com os feriados do escritório e os botões que abrem o formulário já preenchido (nada é
 * criado sozinho). Sem triagem, "Resumir e sugerir prazo" (gasta uma resposta). "Perguntar ao Captain" e "Explicar ao
 * cliente" abrem o chat com a publicação citada. Processo em segredo de justiça: o cartão some (o servidor recusa).
 */
@Composable
internal fun PublicationCaptainSection(
    p: Publication,
    zone: ZoneId,
    readOnly: Boolean,
    canCreate: (ActivityType) -> Boolean,
    onAdd: (ActivityType, ActivityPrefill) -> Unit,
) {
    val session = LocalSession.current
    val toasts = LocalToasts.current
    val scope = rememberCoroutineScope()
    val open = rememberRouteOpener()
    val status = rememberCaptainStatus() ?: return
    if (!status.usable) return
    var triage by remember(p.id) { mutableStateOf<CaptainPublicationTriage?>(null) }
    var loaded by remember(p.id) { mutableStateOf(false) }
    var secret by remember(p.id) { mutableStateOf(false) }
    var analyzing by remember(p.id) { mutableStateOf(false) }

    LaunchedEffect(p.id) {
        try {
            triage = CaptainService(session.client).triage(p.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiError.Server) {
            if (e.code == "CAPTAIN_SECRECY") secret = true
        } catch (_: Throwable) {
            // Sem a triagem (sem rede, servidor antigo): o cartão fica com o botão, se puder pedir.
        }
        loaded = true
    }
    if (secret || !loaded) return

    val mention = CaptainMention("publication", p.id, "Publicação de ${BR.date(p.publishedAt, zone)}${p.journal?.let { " · $it" } ?: ""}")
    val chatOn = status.feature("copilot")
    val t = triage
    FormSection(
        null,
        // O cabeçalho dos cartões do Captain no web: a marca e o nome em degradê, no lugar do título em caixa alta.
        headerTrailing = {
            net.orvya.core.ui.CaptainLogo(Modifier.weight(1f).padding(end = OrvyaLayout.margin), markSize = 18.dp, style = Orvya.type.subheadline)
        },
        footer = when {
            t != null -> (if (t.automatic) "Triagem automática do Captain" else "Análise do Captain") +
                (t.at?.let { " em ${BR.dateTime(it, zone)}" } ?: "") + ". Confira no texto antes de usar."
            status.canRun("publications") && !readOnly -> "Resumir e sugerir prazo usa 1 resposta do Captain do mês."
            else -> null
        },
        modifier = Modifier.testTag("publications.captain"),
    ) {
        if (t != null) {
            val r = t.result
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    StatusBadge(CaptainUrgency.label(r.urgency), captainUrgencyTone(r.urgency), filled = r.urgency == "ALTA")
                    r.actLabel.nilIfBlank?.let {
                        Spacer(Modifier.width(8.dp))
                        Text(it, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                    }
                }
                r.summary.nilIfBlank?.let { Text(it, style = Orvya.type.body, color = Orvya.colors.ink) }
                r.action.nilIfBlank?.let { CaptainLine("Providência", it) }
                r.deadline?.let { d ->
                    val due = r.suggestions.firstOrNull { it.type == "DEADLINE" }?.date
                    val text = "${d.days} dias ${if (d.business) "úteis" else "corridos"}" +
                        (d.basis.nilIfBlank?.let { " ($it)" } ?: "") + (due?.let { " · vence em ${BR.date(it)}" } ?: "")
                    CaptainLine(d.purpose.nilIfBlank ?: "Prazo", text)
                }
                r.hearing?.let { h ->
                    val date = net.orvya.kit.parseLocalDate(h.date)
                    val text = listOfNotNull(date?.let { BR.date(it) }, h.time, h.place.nilIfBlank).joinToString(" · ")
                    if (text.isNotEmpty()) CaptainLine(h.kind.nilIfBlank ?: "Audiência", text)
                }
                if (r.attention.isNotEmpty()) {
                    Text("Pontos de atenção", style = Orvya.type.footnote.w(FontWeight.SemiBold), color = Orvya.colors.graphite)
                    r.attention.forEach { Text("• $it", style = Orvya.type.subheadline, color = Orvya.colors.ink) }
                }
            }
            if (!readOnly) {
                r.suggestions.forEach { s ->
                    val type = ActivityType.from(s.type) ?: return@forEach
                    if (!canCreate(type)) return@forEach
                    FormButton(
                        "Adicionar ${type.label.lowercase(BR.locale)}" + (s.date?.let { " (${BR.date(it)})" } ?: ""),
                        Modifier.testTag("publications.captain.add.${s.type}"),
                        icon = "plus",
                    ) { onAdd(type, s.toPrefill()) }
                }
            }
        } else if (status.canRun("publications") && !readOnly) {
            FormButton("Resumir e sugerir prazo", Modifier.testTag("publications.captain.analisar"), icon = "sparkles", loading = analyzing) {
                scope.launch {
                    analyzing = true
                    try {
                        triage = CaptainService(session.client).analyzePublication(p.id)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: ApiError.Server) {
                        if (e.code == "CAPTAIN_SECRECY") secret = true
                        toasts.error(CaptainErrors.message(e))
                    } catch (e: Throwable) {
                        toasts.error(CaptainErrors.message(e))
                    } finally {
                        analyzing = false
                    }
                }
            }
        }
        if (chatOn) {
            FormButton("Perguntar ao Captain", Modifier.testTag("publications.captain.perguntar"), icon = "bubble.left.and.text.bubble.right") {
                open(AppRoute.Captain(newChat = true, mention = mention))
            }
            FormButton("Explicar ao cliente", Modifier.testTag("publications.captain.explicar"), icon = "person.2") {
                open(AppRoute.Captain(newChat = true, skill = "explicar", mention = mention))
            }
        }
    }
}

@Composable
private fun CaptainLine(label: String, value: String) {
    Column {
        Text(label, style = Orvya.type.footnote.w(FontWeight.SemiBold), color = Orvya.colors.graphite)
        Text(value, style = Orvya.type.subheadline, color = Orvya.colors.ink)
    }
}

private fun CaptainSuggestion.toPrefill() = ActivityPrefill(title = title, date = date, start = startAt, note = reason)
