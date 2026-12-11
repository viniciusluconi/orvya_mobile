package net.orvya.core.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w

/**
 * Logotipo horizontal do Orvya no topo à esquerda da raiz da Agenda, direto sobre a barra (sem fundo), cabendo antes do
 * título centralizado. Use em `leading` da tela da Agenda.
 */
@Composable
fun BarLogo() {
    Box(
        Modifier.padding(start = 12.dp).height(36.dp).semantics { heading() }.testTag("agenda.logo"),
        contentAlignment = Alignment.Center,
    ) {
        // A descendente do "y" puxa o desenho para baixo; o deslocamento centraliza a altura das letras na barra.
        OrvyaLogo(height = 24.dp, modifier = Modifier.offset(y = (-2).dp))
    }
}

/** Faixas de contexto: somente leitura, impersonação e teste grátis. */
@Composable
fun SessionBanners() {
    val me = LocalSession.current.me ?: return
    Column(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin), verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
        me.impersonation?.let { imp ->
            BannerView(
                if (imp.mode == "READ_ONLY") "Acesso de suporte em modo somente leitura." else "Acesso de suporte com permissão de alteração.",
                tone = StatusTone.INFO, icon = "person.badge.shield.checkmark",
            )
        }
        val tenant = me.tenant
        if (tenant?.readOnly == true) {
            BannerView("O escritório está em modo somente leitura. Consulte o administrador do escritório.", tone = StatusTone.WARNING, icon = "lock")
        } else if (tenant?.status == "TRIAL" && tenant.trialDaysLeft != null) {
            val days = tenant.trialDaysLeft
            BannerView(if (days == 1) "Último dia do teste grátis." else "Teste grátis: faltam $days dias.", tone = StatusTone.INFO, icon = "clock")
        }
    }
}

/** "e-mail · escritório". */
fun accountLine(email: String?, office: String?): String = listOfNotNull(email?.takeIf { it.isNotEmpty() }, office?.takeIf { it.isNotEmpty() }).joinToString(" · ")

/** Linha do Menu: ícone cinza de 28 dp e o nome do módulo em peso médio, 52 dp de altura, com a divisória de 3 dp embaixo. */
@Composable
fun MenuRow(
    title: String,
    icon: String,
    modifier: Modifier = Modifier,
    drawable: Int? = null,
    iconContent: (@Composable () -> Unit)? = null,
    titleContent: (@Composable () -> Unit)? = null,
    /** Contador à direita (as notificações não lidas); 0 esconde. */
    badge: Int = 0,
    onClick: () -> Unit,
) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().height(52.dp).rowPress(onClick = onClick),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(28.dp), contentAlignment = Alignment.Center) {
                if (iconContent != null) {
                    iconContent()
                } else if (drawable != null) {
                    Image(painterResource(drawable), contentDescription = null, modifier = Modifier.size(22.dp), colorFilter = androidx.compose.ui.graphics.ColorFilter.tint(Orvya.colors.icon))
                } else {
                    Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(25.dp))
                }
            }
            Spacer(Modifier.width(20.dp))
            if (titleContent != null) titleContent()
            else Text(title, style = Orvya.type.body.w(FontWeight.Medium), color = Orvya.colors.ink, maxLines = 1)
            if (badge > 0) {
                Spacer(Modifier.weight(1f))
                CountBadge(badge)
            }
        }
        OrvyaDivider()
    }
}
