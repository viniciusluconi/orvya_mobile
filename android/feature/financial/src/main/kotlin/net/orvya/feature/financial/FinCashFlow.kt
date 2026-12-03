package net.orvya.feature.financial

import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import net.orvya.core.files.FilePreviewOverlay
import net.orvya.core.files.rememberFilePreviewer
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.session.LocalSession
import net.orvya.core.state.LoadState
import net.orvya.core.state.rememberLoader
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.OrvyaRadius
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.theme.w
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.ChoiceOption
import net.orvya.core.ui.ErrorStateView
import net.orvya.core.ui.FormPicker
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.OrvyaForm
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.pressDim
import net.orvya.feature.financial.data.FinCashCell
import net.orvya.feature.financial.data.FinCashFlow
import net.orvya.feature.financial.data.FinCashRow
import net.orvya.kit.BR

/**
 * Fluxo de caixa anual: um mês por vez (passado = realizado; atual = realizado e previsto; futuro = previsto), com saldo
 * inicial, entradas e saídas por categoria, transferências (com conta filtrada), saldo do período e final.
 */
@Composable
internal fun FinCashFlowSection(lookups: FinLookups, chrome: FinChrome) {
    val session = LocalSession.current
    val access = rememberFinAccess()
    val scope = rememberCoroutineScope()
    val previewer = rememberFilePreviewer()
    var year by remember { mutableIntStateOf(access.today.year) }
    var monthIndex by remember { mutableIntStateOf(access.today.monthValue - 1) }
    var accountId by remember { mutableStateOf("") }
    var costCenterId by remember { mutableStateOf("") }
    val loader = rememberLoader(year, accountId, costCenterId) {
        session.finService.cashFlow(year, if (accountId.isEmpty()) emptyList() else listOf(accountId), if (costCenterId.isEmpty()) emptyList() else listOf(costCenterId))
    }

    FinPage(
        chrome = chrome,
        actions = {
            TopBarIconButton("square.and.arrow.down", "Exportar XLSX", Modifier.testTag("financial.exportar")) {
                val y = year
                val accounts = if (accountId.isEmpty()) emptyList() else listOf(accountId)
                val centers = if (costCenterId.isEmpty()) emptyList() else listOf(costCenterId)
                scope.launch { previewer.open { session.finService.exportCashFlow(y, accounts, centers) } }
            }
        },
    ) {
        RefreshBox(onRefresh = { loader.load() }) {
            OrvyaForm(Modifier.testTag("financial.fluxo")) {
                FormSection {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        ActionIconButton("chevron.left", "Ano anterior") { year -= 1 }
                        Text(year.toString(), style = Orvya.type.headline, color = Orvya.colors.ink, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
                        ActionIconButton("chevron.right", "Próximo ano") { year += 1 }
                    }
                    RowDivider()
                    FormPicker(
                        "Conta", listOf(ChoiceOption("", "Todas as contas")) + lookups.accounts.map { ChoiceOption(it.id, it.name) },
                        accountId, { accountId = it },
                    )
                    FormPicker(
                        "Centro de custo", listOf(ChoiceOption("", "Todos os centros de custo")) + lookups.costCenters.map { ChoiceOption(it.id, it.name) },
                        costCenterId, { costCenterId = it },
                    )
                }
                when (val s = loader.state) {
                    is LoadState.Loaded -> {
                        val cf = s.value
                        MonthPicker(cf, monthIndex) { monthIndex = it }
                        MonthContent(cf, monthIndex.coerceIn(0, 11))
                    }
                    is LoadState.Failed -> Box(Modifier.fillMaxWidth().heightIn(min = 280.dp)) { ErrorStateView(s.error) { loader.load() } }
                    else -> FinLoadingRow()
                }
            }
        }
        FilePreviewOverlay(previewer)
    }
}

private fun kindLabel(kind: String): String = when (kind) {
    "past" -> "Realizado"
    "current" -> "Atual"
    else -> "Previsto"
}

@Composable
private fun MonthPicker(cf: FinCashFlow, monthIndex: Int, onSelect: (Int) -> Unit) {
    val c = Orvya.colors
    val state = rememberLazyListState(initialFirstVisibleItemIndex = (monthIndex - 1).coerceAtLeast(0))
    LazyRow(
        Modifier.fillMaxWidth().padding(vertical = 12.dp),
        state = state,
        contentPadding = PaddingValues(horizontal = OrvyaLayout.margin),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(cf.months, key = { it.index }) { m ->
            val selected = monthIndex == m.index
            Column(
                Modifier.heightIn(min = 44.dp).clip(RoundedCornerShape(OrvyaRadius.control))
                    .background(if (selected) c.buttonPrimary else c.soft)
                    .semantics { this.selected = selected }
                    .pressDim { onSelect(m.index) }
                    .padding(horizontal = 12.dp, vertical = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Text(m.label, style = Orvya.type.subheadline.w(if (selected) FontWeight.SemiBold else FontWeight.Normal), color = if (selected) Color.White else c.ink)
                Text(kindLabel(m.kind), style = Orvya.type.caption2, color = if (selected) Color.White.copy(alpha = 0.85f) else c.graphite)
            }
        }
    }
}

@Composable
private fun MonthContent(cf: FinCashFlow, index: Int) {
    val kind = cf.months.firstOrNull { it.index == index }?.kind ?: "past"
    fun cell(list: List<FinCashCell>) = list.getOrNull(index) ?: FinCashCell()
    FormSection("Saldo inicial") { Cells(cell(cf.openingBalance), kind, bold = true) }
    FormSection("Entradas") {
        if (cf.inflows.isEmpty()) EmptyLine("Sem entradas")
        cf.inflows.forEach { CategoryRow(it, index, kind) }
        TotalRow("Total de entradas", cell(cf.inflowTotal), kind)
    }
    FormSection("Saídas") {
        if (cf.outflows.isEmpty()) EmptyLine("Sem saídas")
        cf.outflows.forEach { CategoryRow(it, index, kind) }
        TotalRow("Total de saídas", cell(cf.outflowTotal), kind)
    }
    val t = cf.transfers
    if (t != null && index < t.size) {
        FormSection("Transferências") { Cells(t[index], kind, bold = false) }
    }
    FormSection("Saldo do período") { Cells(cell(cf.periodBalance), kind, bold = true) }
    FormSection("Saldo final") { Cells(cell(cf.closingBalance), kind, bold = true) }
}

@Composable
private fun EmptyLine(text: String) {
    Text(text, style = Orvya.type.body, color = Orvya.colors.graphite, modifier = Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 12.dp))
    RowDivider()
}

@Composable
private fun CategoryRow(r: FinCashRow, index: Int, kind: String) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        Row(Modifier.padding(horizontal = OrvyaLayout.margin), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(10.dp).clip(CircleShape).background(finColor(r.color)))
            Spacer(Modifier.width(6.dp))
            Text(r.parentName?.let { "$it › ${r.name}" } ?: r.name, style = Orvya.type.body, color = Orvya.colors.ink)
        }
        CellValues(r.values.getOrNull(index) ?: FinCashCell(), kind, bold = false)
    }
    RowDivider()
}

@Composable
private fun TotalRow(label: String, cell: FinCashCell, kind: String) {
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        Text(label, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, modifier = Modifier.padding(horizontal = OrvyaLayout.margin))
        CellValues(cell, kind, bold = true)
    }
    RowDivider()
}

@Composable
private fun Cells(cell: FinCashCell, kind: String, bold: Boolean) {
    Column(Modifier.fillMaxWidth().padding(vertical = 6.dp)) { CellValues(cell, kind, bold) }
    RowDivider()
}

@Composable
private fun CellValues(cell: FinCashCell, kind: String, bold: Boolean) {
    if (kind == "current") {
        Value("Realizado", cell.realized, bold)
        Value("Previsto", cell.forecast, bold)
    } else {
        Value(if (kind == "past") "Realizado" else "Previsto", if (kind == "past") cell.realized else cell.forecast, bold)
    }
}

@Composable
private fun Value(label: String, v: String, bold: Boolean) {
    Row(Modifier.fillMaxWidth().padding(horizontal = OrvyaLayout.margin, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = Orvya.type.caption, color = Orvya.colors.graphite)
        Spacer(Modifier.weight(1f))
        Text(
            BR.money(v),
            style = Orvya.type.body.w(if (bold) FontWeight.SemiBold else FontWeight.Normal).monospacedDigits(),
            color = if (FinFormat.isNegative(v)) Orvya.colors.statusDanger else Orvya.colors.ink,
        )
    }
}
