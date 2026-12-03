package net.orvya.feature.financial

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.pressDim

/** Abas do Financeiro (como o web): Lançamentos | Faturas | Honorários | Fluxo de caixa | Configurações. */
internal enum class FinSection(val raw: String, val title: String, val icon: String) {
    ENTRIES("entries", "Lançamentos", "list.bullet.rectangle"),
    BILLS("bills", "Faturas", "doc.text"),
    HONORARIES("honoraries", "Honorários", "briefcase"),
    CASH_FLOW("cashFlow", "Fluxo de caixa", "chart.bar.xaxis"),
    SETTINGS("settings", "Configurações", "gearshape");

    /** Lançamentos não exigem plano; Honorários exigem `billing`; os demais, `financial` (`FinancialPage` do web). */
    fun visible(a: FinAccess): Boolean = when (this) {
        ENTRIES, SETTINGS -> a.financial
        HONORARIES -> a.honoraries && a.planBilling
        BILLS, CASH_FLOW -> a.financial && a.planFinancial
    }
}

/** Financeiro do escritório. Quem só tem honorários vê Honorários e despesas. */
@Composable
internal fun FinancialHomeScreen() {
    val session = LocalSession.current
    val access = rememberFinAccess()
    val lookups = remember(session.contextVersion) { FinLookups() }
    var section by rememberSaveable { mutableStateOf(FinSection.ENTRIES.raw) }
    LaunchedEffect(lookups) { lookups.load(session) }

    if (!access.financial) {
        if (access.honoraries && access.planBilling) {
            HonorariesScreen()
        } else {
            OrvyaScreen(title = "Financeiro") {
                FinLockedView("Acesso restrito", "Você não tem permissão para acessar o módulo financeiro. Solicite ao administrador do escritório.")
            }
        }
        return
    }
    val sections = FinSection.entries.filter { it.visible(access) }
    val current = sections.firstOrNull { it.raw == section } ?: FinSection.ENTRIES
    val chrome = FinChrome("Financeiro") { FinSectionChips(sections, current) { section = it.raw } }
    when (current) {
        FinSection.ENTRIES -> FinEntriesSection(lookups, chrome)
        FinSection.BILLS -> FinBillsSection(lookups, chrome)
        FinSection.HONORARIES -> FinHonorariesContent(chrome)
        FinSection.CASH_FLOW -> FinCashFlowSection(lookups, chrome)
        FinSection.SETTINGS -> FinSettingsSection(lookups, chrome)
    }
}

/** Abas do Financeiro em cápsulas roláveis, opacas e brancas como a barra do topo. */
@Composable
private fun FinSectionChips(sections: List<FinSection>, current: FinSection, onSelect: (FinSection) -> Unit) {
    val c = Orvya.colors
    Row(
        Modifier.fillMaxWidth().background(c.canvas).horizontalScroll(rememberScrollState()).padding(horizontal = OrvyaLayout.margin),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        sections.forEach { s ->
            val selected = s == current
            // A cápsula fica baixa, mas a área de toque chega aos 44 dp.
            Box(
                Modifier.heightIn(min = 44.dp).semantics { this.selected = selected }.testTag("financial.aba.${s.raw}")
                    .pressDim { onSelect(s) },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier.heightIn(min = 34.dp).clip(CircleShape).background(if (selected) c.buttonPrimary else c.soft).padding(horizontal = 14.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        s.title,
                        style = Orvya.type.subheadline.w(if (selected) FontWeight.SemiBold else FontWeight.Normal),
                        color = if (selected) Color.White else c.ink,
                    )
                }
            }
        }
    }
}
