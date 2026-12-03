package net.orvya.feature.matters

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import net.orvya.core.files.openUrl
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.RouteLink
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.monospacedDigits
import net.orvya.core.ui.ActionIconButton
import net.orvya.core.ui.FormButton
import net.orvya.core.ui.FormRow
import net.orvya.core.ui.FormSection
import net.orvya.core.ui.InfoRow
import net.orvya.core.ui.OrvyaIcon
import net.orvya.core.ui.RefreshBox
import net.orvya.core.ui.RowDivider
import net.orvya.core.ui.StatusBadge
import net.orvya.feature.matters.data.MatterEditGroup
import net.orvya.feature.matters.data.MatterElapsed
import net.orvya.feature.matters.data.MatterLabels
import net.orvya.feature.matters.data.MatterOverview
import net.orvya.feature.matters.data.MatterParty
import net.orvya.feature.matters.data.MattersLinkedService
import net.orvya.kit.BR
import net.orvya.kit.nilIfBlank

/**
 * Visão geral do processo no celular: dados processuais e partes e envolvidos (o título fica na barra do topo; andamentos,
 * documentos e financeiro estão nas próprias abas).
 */
@Composable
internal fun MatterOverviewTab(overview: MatterOverview, refreshToken: Int, open: (MatterSheet) -> Unit, refresh: suspend () -> Unit) {
    val session = LocalSession.current
    val context = LocalContext.current
    val m = overview.matter
    val readOnly = session.matterReadOnly
    val canChange = m.permissions.canEdit && !readOnly
    val zone = session.matterZone
    var documents by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var showAllParties by remember { mutableStateOf(false) }

    LaunchedEffect(m.id, refreshToken) {
        val ids = m.parties.map { it.contactId }.distinct()
        runCatching { MattersLinkedService(session.client).contactDocuments(ids) }.getOrNull()?.let { docs ->
            documents = docs.associate { it.id to it.label }
        }
    }

    RefreshBox({ refresh() }) {
        Column(Modifier.fillMaxSize().background(Orvya.colors.canvas).verticalScroll(rememberScrollState()).padding(bottom = 24.dp).testTag("matters.visaoGeral")) {
            FormSection(
                "Dados processuais",
                headerTrailing = if (canChange) ({ ActionIconButton(OrvyaIcon.edit, "Editar dados processuais") { open(MatterSheet.Edit(MatterEditGroup.PROCESS)) } }) else null,
            ) {
                if (m.isLawsuit) {
                    InfoRow("Número CNJ", m.cnjFormatted ?: "Não informado")
                    InfoRow("Classe", m.actionType)
                    InfoRow("Tribunal", m.court?.code)
                    InfoRow("Juízo", m.courtText.nilIfBlank)
                    InfoRow("Instância", m.instance?.let { MatterLabels.instance(it) })
                    InfoRow("Segredo de justiça", if (m.judicialSecrecy == true) "Sim" else null)
                    m.distributedAt?.let { d ->
                        val elapsed = if (m.isActive) MatterElapsed.since(d, session.matterToday()) else null
                        InfoRow("Distribuição", BR.date(d) + (elapsed?.let { " ($it)" } ?: ""))
                    }
                    InfoRow("Tipo", MatterLabels.type(m.type))
                    InfoRow("Ficha", m.recordNumber)
                    InfoRow("Valor da causa", m.claimValue?.let { BR.money(it) })
                    m.tribunalUrl?.takeIf { it.isNotBlank() }?.let { url ->
                        FormButton("Abrir no tribunal", icon = "arrow.up.right.square") { openUrl(context, url) }
                    }
                } else {
                    InfoRow("Tipo", MatterLabels.type(m.type))
                    InfoRow("Ficha", m.recordNumber)
                }
                InfoRow("Criado em", m.createdAt?.let { BR.date(it, zone) })
                InfoRow("Criado por", m.createdByName)
                m.fromConsultation?.let { origin ->
                    RouteLink(AppRoute.Consultation(origin.id)) {
                        Row(Modifier.padding(start = OrvyaLayout.margin, top = 13.dp, bottom = 13.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("Atendimento de origem", style = Orvya.type.body, color = Orvya.colors.ink)
                            Spacer(Modifier.width(12.dp))
                            Text(
                                origin.subject, style = Orvya.type.body, color = Orvya.colors.graphite, textAlign = TextAlign.End, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
                            )
                        }
                    }
                    RowDivider()
                }
            }

            FormSection(
                "Partes e envolvidos",
                headerTrailing = if (canChange) ({ ActionIconButton(OrvyaIcon.edit, "Editar partes e envolvidos") { open(MatterSheet.Edit(MatterEditGroup.PARTIES)) } }) else null,
            ) {
                if (m.parties.isEmpty()) {
                    FormRow { Text("Nenhuma parte cadastrada", style = Orvya.type.body, color = Orvya.colors.graphite) }
                }
                val groups = listOf("ACTIVE", "PASSIVE", null).associateWith { partyGroups(m.parties, it) }
                // Uma linha por parte, com a qualificação na segunda linha.
                groups.values.forEach { list ->
                    list.forEach { (role, parties) ->
                        (if (showAllParties) parties else parties.take(4)).forEach { p ->
                            RouteLink(AppRoute.Contact(p.contactId)) { MatterPartyRow(p, role, documents[p.contactId]) }
                            RowDivider()
                        }
                    }
                }
                if (groups.values.any { list -> list.any { it.second.size > 4 } }) {
                    FormButton(if (showAllParties) "Mostrar menos partes" else "Ver todas as partes (${m.parties.size})") { showAllParties = !showAllParties }
                }
            }
        }
    }
}

/** Partes de um polo agrupadas pela qualificação, na ordem em que aparecem. */
private fun partyGroups(parties: List<MatterParty>, pole: String?): List<Pair<String, List<MatterParty>>> {
    val rows = parties.filter { p -> (if (p.pole == "THIRD") null else p.effectivePole) == pole }
    val byRole = LinkedHashMap<String, MutableList<MatterParty>>()
    rows.forEach { p -> byRole.getOrPut(p.roleName.nilIfBlank ?: "Sem qualificação") { mutableListOf() } += p }
    return byRole.map { it.key to it.value.toList() }
}

@Composable
private fun MatterPartyRow(p: MatterParty, role: String, document: String?) {
    Column(Modifier.padding(start = OrvyaLayout.margin, top = 10.dp, bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(p.contactName, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            if (p.isMainClient) {
                Spacer(Modifier.width(6.dp))
                StatusBadge("Cliente principal", StatusTone.INFO)
            } else if (p.isClient) {
                Spacer(Modifier.width(6.dp))
                StatusBadge("Cliente")
            }
        }
        Text(
            listOfNotNull(role, document.nilIfBlank).joinToString(" · "),
            style = Orvya.type.footnote.monospacedDigits(),
            color = Orvya.colors.graphite,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
