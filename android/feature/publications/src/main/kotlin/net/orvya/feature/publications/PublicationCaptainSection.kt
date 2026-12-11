package net.orvya.feature.publications

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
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
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.StatusBadge
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.sfIcon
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
            val suggestions = r.suggestions.mapNotNull { s -> ActivityType.from(s.type)?.let { s to it } }
            Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    StatusBadge(CaptainUrgency.label(r.urgency), captainUrgencyTone(r.urgency), filled = r.urgency == "ALTA")
                    r.actLabel.nilIfBlank?.let {
                        Spacer(Modifier.width(8.dp))
                        Text(it, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = Orvya.colors.ink)
                    }
                }
                r.summary.nilIfBlank?.let { Text(it, style = Orvya.type.body, color = Orvya.colors.ink) }
                r.action.nilIfBlank?.let { CaptainLine("Providência", it) }
                // Prazo e audiência sem sugestão com data: a linha com o que o Captain leu.
                r.deadline?.takeIf { suggestions.none { (s, type) -> type == ActivityType.DEADLINE && s.date != null } }?.let { d ->
                    val text = "${d.days} dias ${if (d.business) "úteis" else "corridos"}" + (d.basis.nilIfBlank?.let { " ($it)" } ?: "")
                    CaptainLine(d.purpose.nilIfBlank ?: "Prazo", text)
                }
                r.hearing?.takeIf { suggestions.none { (_, type) -> type == ActivityType.HEARING || type == ActivityType.EVENT } }?.let { h ->
                    val date = net.orvya.kit.parseLocalDate(h.date)
                    val text = listOfNotNull(date?.let { BR.date(it) }, h.time, h.place.nilIfBlank).joinToString(" · ")
                    if (text.isNotEmpty()) CaptainLine(h.kind.nilIfBlank ?: "Audiência", text)
                }
                suggestions.forEach { (s, type) ->
                    SuggestionBlock(s, type, zone, canAdd = !readOnly && canCreate(type)) { onAdd(type, s.toPrefill()) }
                }
                if (r.attention.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("Pontos de atenção", style = Orvya.type.footnote.w(FontWeight.SemiBold), color = Orvya.colors.graphite)
                        r.attention.forEach { Text("• $it", style = Orvya.type.subheadline, color = Orvya.colors.ink) }
                    }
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
            // Lado a lado, nas pílulas secundárias do app (fundo suave e texto azul); o texto encolhe um pouco para caber.
            Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SecondaryPill("Perguntar ao Captain", Modifier.weight(1f).testTag("publications.captain.perguntar")) {
                    open(AppRoute.Captain(newChat = true, mention = mention))
                }
                SecondaryPill("Explicar ao cliente", Modifier.weight(1f).testTag("publications.captain.explicar")) {
                    open(AppRoute.Captain(newChat = true, skill = "explicar", mention = mention))
                }
            }
        }
    }
}

/**
 * Sugestão de atividade da triagem: o tipo, o título, o vencimento em destaque ("Vence em …", em vermelho no prazo), o
 * motivo e o botão compacto com borda que abre o formulário já preenchido (nada é criado sozinho).
 */
@Composable
private fun SuggestionBlock(s: CaptainSuggestion, type: ActivityType, zone: ZoneId, canAdd: Boolean, onAdd: () -> Unit) {
    val c = Orvya.colors
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(type.label, style = Orvya.type.footnote.w(FontWeight.SemiBold), color = c.graphite)
        Text(s.title, style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
        val start = s.startAt
        val due = s.date
        when {
            start != null -> Text("Em ${BR.dateTime(start, zone)}", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
            due != null && type == ActivityType.DEADLINE ->
                Text("Vence em ${BR.date(due)}", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.statusDanger)
            due != null -> Text("Até ${BR.date(due)}", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.ink)
        }
        s.reason.nilIfBlank?.let { Text(it, style = Orvya.type.caption, color = c.graphite, maxLines = 3, overflow = TextOverflow.Ellipsis) }
        if (canAdd) {
            Spacer(Modifier.height(4.dp))
            Row(
                Modifier.heightIn(min = 36.dp).clip(CircleShape).border(1.dp, c.brandPrimary, CircleShape)
                    .pressDim(onClick = onAdd).padding(horizontal = 14.dp).testTag("publications.captain.add.${s.type}"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(sfIcon("plus"), contentDescription = null, tint = c.brandPrimary, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text("Adicionar ${type.label.lowercase(BR.locale)}", style = Orvya.type.subheadline.w(FontWeight.SemiBold), color = c.brandPrimary)
            }
        }
    }
}

/** Pílula secundária do app (fundo suave, texto azul) com o texto que encolhe até caber na metade da largura. */
@Composable
private fun SecondaryPill(title: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    PillButton(modifier, kind = PillKind.SECONDARY, compact = true, onClick = onClick) {
        val color = LocalContentColor.current
        BasicText(
            title,
            style = LocalTextStyle.current,
            maxLines = 1,
            color = { color },
            autoSize = TextAutoSize.StepBased(minFontSize = 12.sp, maxFontSize = LocalTextStyle.current.fontSize, stepSize = 0.5.sp),
        )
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
