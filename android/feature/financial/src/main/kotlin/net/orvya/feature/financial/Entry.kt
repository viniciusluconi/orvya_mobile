package net.orvya.feature.financial

import androidx.compose.runtime.Composable

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Financeiro do escritório (Lançamentos, Faturas, Honorários, Fluxo de caixa e Configurações). */
@Composable
fun FinancialHomeView() {
    FinancialHomeScreen()
}

/** Honorários e despesas (para quem tem `honoraries.access`, com ou sem o financeiro). */
@Composable
fun HonorariesView() {
    HonorariesScreen()
}

/** Cobranças do escritório aos seus clientes (Asaas ou Efí). */
@Composable
fun ChargesListView() {
    ChargesListScreen()
}

/** Detalhe de uma cobrança: id no provedor, `carnet:<id>` (Efí) ou `<accountId>|<id da cobrança>`. */
@Composable
fun ChargeDetailView(id: String) {
    ChargeDetailScreen(ChargeTarget.parse(id))
}
