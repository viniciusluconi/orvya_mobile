package net.orvya.feature.calculations

import androidx.compose.runtime.Composable
import net.orvya.feature.calculations.ui.AIAnalysisDetailScreen
import net.orvya.feature.calculations.ui.AIAnalysisListScreen
import net.orvya.feature.calculations.ui.CalculationsHomeScreen
import net.orvya.feature.calculations.ui.DashboardsHomeScreen
import net.orvya.feature.calculations.ui.DebtCalculationEditorView
import net.orvya.feature.calculations.ui.ReportsHomeScreen

// Pontos de entrada do módulo usados pelo :app (RouteDestination e barra de abas).

/** Cálculos: as calculadoras em cartões (com o RGPS liberado) ou a lista de atualização judicial. */
@Composable
fun CalculationsHomeView() = CalculationsHomeScreen()

/** Rota `/app/calculations/{id}`: o cálculo de débitos salvo, aberto no editor. */
@Composable
fun CalculationDetailView(id: String) = DebtCalculationEditorView(id)

/** Análise com IA (aba Menu): escolher o item e ver as tarefas. */
@Composable
fun AIAnalysisListView() = AIAnalysisListScreen()

/** Rota `/app/ai-analysis/{id}`: uma análise específica, acompanhada até terminar. */
@Composable
fun AIAnalysisDetailView(id: String) = AIAnalysisDetailScreen(id)

/** Central de relatórios. */
@Composable
fun ReportsView() = ReportsHomeScreen()

/** Business Intelligence (painéis). */
@Composable
fun DashboardsView() = DashboardsHomeScreen()
