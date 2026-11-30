package net.orvya.core.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSearchBar
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.SheetStyle
import net.orvya.core.nav.TopBarTextButton
import net.orvya.core.nav.rememberDismiss
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.kit.ApiError
import net.orvya.kit.LookupService
import net.orvya.kit.MemberLookup
import net.orvya.kit.SuggestOption
import net.orvya.kit.SuggestType

/**
 * Seleção com busca no servidor (`/suggest`): contatos, clientes, processos, responsáveis, equipes, varas… Mostra uma linha
 * "rótulo — valor" e abre a busca em folha inteira (o `EntityPicker` do iOS).
 */
@Composable
fun EntityPicker(
    title: String,
    type: SuggestType,
    selection: SuggestOption?,
    onSelect: (SuggestOption?) -> Unit,
    modifier: Modifier = Modifier,
    allowsClear: Boolean = true,
    placeholder: String = "Selecionar",
    filled: Boolean = false,
    icon: String? = null,
    enabled: Boolean = true,
) {
    var open by remember { mutableStateOf(false) }
    if (filled) {
        FilledValueLabel(selection?.label, placeholder, modifier.testId("picker.${type.raw}"), icon = icon, enabled = enabled) { open = true }
    } else {
        FormRow(modifier.testId("picker.${type.raw}"), onClick = { open = true }, enabled = enabled) {
            if (icon != null) {
                Icon(sfIcon(icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(16.dp))
            }
            Text(title, style = Orvya.type.body, color = Orvya.colors.ink)
            Spacer(Modifier.weight(1f).width(12.dp))
            Text(
                selection?.label ?: placeholder,
                style = Orvya.type.body,
                color = if (selection == null) Orvya.colors.graphite else Orvya.colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.width(6.dp))
            Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
        }
    }
    OrvyaSheet(visible = open, onDismiss = { open = false }, style = SheetStyle.FORM) {
        SuggestSearchList(
            type = type,
            title = title,
            onClear = if (allowsClear && selection != null) ({ onSelect(null); open = false }) else null,
        ) { option ->
            onSelect(option)
            open = false
        }
    }
}

/** Lista de busca reutilizável no `/suggest` (também para seleção múltipla, pelo `onSelect`). */
@Composable
fun SuggestSearchList(
    type: SuggestType,
    title: String,
    onClear: (() -> Unit)? = null,
    excludeIds: Set<String> = emptySet(),
    onSelect: (SuggestOption) -> Unit,
) {
    val session = LocalSession.current
    var query by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<SuggestOption>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loading by remember { mutableStateOf(false) }
    var attempt by remember { mutableStateOf(0) }
    LaunchedEffect(query, attempt) {
        delay(250)
        loading = true
        try {
            results = LookupService(session.client).suggest(type, query, 20).filter { it.id !in excludeIds }
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            results = emptyList()
            error = e
        } finally {
            loading = false
        }
    }
    OrvyaScreen(
        title = title,
        actions = { if (onClear != null) TopBarTextButton("Limpar", onClick = onClear) },
    ) {
        Column(Modifier.fillMaxSize()) {
            OrvyaSearchBar(query, { query = it }, "Buscar", autoFocus = true, onClose = { query = "" })
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    error != null -> ErrorStateView(error!!) { attempt++ }
                    results.isEmpty() && loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
                    results.isEmpty() -> EmptyStateView(if (query.isEmpty()) "Digite para buscar" else "Nenhum resultado", icon = "magnifyingglass")
                    else -> LazyColumn(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
                        dividedItems(results, key = { it.id }) { option ->
                            ListRow(onClick = { onSelect(option) }) {
                                Column(Modifier.weight(1f)) {
                                    Text(option.label, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 2)
                                    option.sublabel?.takeIf { it.isNotEmpty() }?.let { sub ->
                                        Text(sub, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Seletor de membro do escritório (responsável, envolvidos) a partir de `/lookups/members`, com busca por nome ou e-mail.
 * Na escolha única, volta ao tocar na pessoa. Abra numa folha ou empilhe com `NavLink`.
 */
@Composable
fun MemberPicker(
    title: String,
    selection: Set<String>,
    onSelectionChange: (Set<String>) -> Unit,
    single: Boolean = false,
    includeInactive: Boolean = false,
) {
    val session = LocalSession.current
    val dismiss = rememberDismiss()
    var members by remember { mutableStateOf<List<MemberLookup>>(emptyList()) }
    var error by remember { mutableStateOf<Throwable?>(null) }
    var loaded by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    var attempt by remember { mutableStateOf(0) }
    LaunchedEffect(attempt) {
        try {
            members = LookupService(session.client).members()
            error = null
        } catch (e: ApiError.Cancelled) {
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            error = e
        }
        loaded = true
    }
    val shown = members.filter { includeInactive || it.status == null || it.status == "ACTIVE" }.filter {
        val term = query.trim()
        term.isEmpty() || it.name.contains(term, ignoreCase = true) || (it.email ?: "").contains(term, ignoreCase = true)
    }
    OrvyaScreen(title = title) {
        Column(Modifier.fillMaxSize()) {
            OrvyaSearchBar(query, { query = it }, "Buscar pessoa", autoFocus = false, onClose = { query = "" })
            Box(Modifier.weight(1f)) {
                when {
                    error != null && members.isEmpty() -> ErrorStateView(error!!) { attempt++ }
                    shown.isEmpty() && !loaded -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { ProgressSpinner() }
                    shown.isEmpty() -> EmptyStateView(if (query.isEmpty()) "Nenhuma pessoa encontrada" else "Nenhum resultado", icon = "magnifyingglass")
                    else -> LazyColumn(Modifier.fillMaxSize()) {
                        dividedItems(shown, key = { it.userId }) { m ->
                            val isSelected = m.userId in selection
                            ListRow(onClick = {
                                if (single) {
                                    onSelectionChange(setOf(m.userId))
                                    dismiss()
                                } else if (isSelected) {
                                    onSelectionChange(selection - m.userId)
                                } else {
                                    onSelectionChange(selection + m.userId)
                                }
                            }) {
                                AvatarView(m.name, size = 28.dp)
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(m.name, style = Orvya.type.body, color = Orvya.colors.ink, maxLines = 1)
                                    m.email?.let { e -> Text(e, style = Orvya.type.caption, color = Orvya.colors.graphite, maxLines = 1) }
                                }
                                if (isSelected) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Seletor de uma opção numa lista própria (tela empilhada), com a marca no escolhido. */
@Composable
fun <T> OptionListScreen(title: String, options: List<ChoiceOption<T>>, selection: T, onSelect: (T) -> Unit) {
    val dismiss = rememberDismiss()
    OrvyaScreen(title = title) {
        LazyColumn(Modifier.fillMaxSize()) {
            dividedItems(options) { o ->
                ListRow(onClick = { onSelect(o.value); dismiss() }) {
                    if (o.icon != null) {
                        Icon(sfIcon(o.icon), contentDescription = null, tint = Orvya.colors.icon, modifier = Modifier.size(22.dp))
                        Spacer(Modifier.width(16.dp))
                    }
                    Text(o.title, style = Orvya.type.body, color = Orvya.colors.ink, modifier = Modifier.weight(1f))
                    if (o.value == selection) Icon(sfIcon("checkmark"), contentDescription = "Selecionado", tint = Orvya.colors.brandPrimary)
                }
            }
        }
    }
}
