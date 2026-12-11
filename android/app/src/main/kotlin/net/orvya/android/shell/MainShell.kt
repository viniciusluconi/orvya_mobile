package net.orvya.android.shell

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.launch
import net.orvya.android.AppEnvironment
import net.orvya.core.R as CoreR
import net.orvya.core.ui.MenuRow
import net.orvya.core.captain.rememberCaptainStatus
import net.orvya.core.ui.accountLine
import net.orvya.core.nav.AppDestination
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppTab
import net.orvya.core.nav.LocalChrome
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.NavStackHost
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.OrvyaSheet
import net.orvya.core.nav.SheetStyle
import net.orvya.core.nav.StackLayer
import net.orvya.core.nav.TopBarIconButton
import net.orvya.core.session.LocalSession
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.StatusTone
import net.orvya.core.theme.w
import net.orvya.core.ui.BannerView
import net.orvya.core.ui.CountBadge
import net.orvya.core.ui.DialogButton
import net.orvya.core.ui.DialogRole
import net.orvya.core.ui.OrvyaDialog
import net.orvya.core.ui.OrvyaDivider
import net.orvya.core.ui.OrvyaLogo
import net.orvya.core.ui.pressDim
import net.orvya.core.ui.rowPress
import net.orvya.core.ui.sfIcon
import net.orvya.feature.account.AccountAvatar
import net.orvya.feature.activities.AgendaView
import net.orvya.feature.activities.AlertsBadge
import net.orvya.feature.activities.AlertsView
import net.orvya.feature.matters.MattersListView
import net.orvya.feature.publications.PublicationsListView
import net.orvya.feature.publications.publicationsBadgeCount
import net.orvya.feature.publications.refreshPublicationsBadge
import net.orvya.feature.publications.startPublicationsBadge
import net.orvya.kit.OfficeAction
import net.orvya.kit.can

/**
 * Navegação principal do escritório, no padrão do app iOS: barra de abas embaixo (Agenda, a de abertura, Processos,
 * Publicações (com o recurso e a permissão), Notificações e Menu), cada aba com a própria pilha, e a folha da rota aberta
 * por cima (módulos do Menu, registros, links e notificações).
 */
@Composable
fun MainShell() {
    val session = LocalSession.current
    val router = LocalRouter.current
    val chrome = LocalChrome.current
    val me = session.me
    val showsPublications = me?.feature("publications") == true && session.member?.can(OfficeAction.PUBLICATIONS_ACCESS) == true
    LaunchedEffect(showsPublications) {
        // Notificações saíram da barra em 11/12/2026 (pedido do dono do produto): a barra fica com o Captain, e as
        // notificações abrem pelo Menu, como os demais módulos.
        val all = AppTab.entries.toSet() - AppTab.ALERTS
        router.availableTabs = if (showsPublications) all else all - AppTab.PUBLICATIONS
        if (router.tab !in router.availableTabs) router.select(AppTab.AGENDA)
    }
    LaunchedEffect(session.client) { AlertsBadge.start(session.client) }
    LaunchedEffect(session.client, showsPublications) { if (showsPublications) startPublicationsBadge(session.client) }
    // Ao voltar ao app, os contadores das abas atualizam na hora, sem esperar a próxima consulta periódica (como no iOS).
    val badgeScope = rememberCoroutineScope()
    LifecycleResumeEffect(Unit) {
        badgeScope.launch {
            AlertsBadge.refresh()
            refreshPublicationsBadge()
        }
        onPauseOrDispose { }
    }
    NotificationPermissionRequest()
    val tabs = AppTab.entries.filter { it in router.availableTabs }
    val visited = remember { mutableStateOf(setOf(AppTab.AGENDA)) }
    LaunchedEffect(router.tab) { visited.value = visited.value + router.tab }

    Column(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
        Box(Modifier.weight(1f).fillMaxWidth().consumeWindowInsets(WindowInsets.navigationBars)) {
            tabs.forEach { tab ->
                if (tab in visited.value || tab == router.tab) {
                    key(tab) {
                        val active = tab == router.tab
                        StackLayer(visible = active, interactive = active, depth = 0) {
                            NavStackHost(router.stack(tab)) { TabRoot(tab) }
                        }
                    }
                }
            }
        }
        val captainStatus = rememberCaptainStatus()
        if (!chrome.tabBarHidden) {
            TabBar(
                tabs, router.tab, unread = AlertsBadge.unread, publications = publicationsBadgeCount,
                // O Captain na barra de abas: abre direto numa conversa nova (as conversas ficam a um toque no chat).
                onCaptain = if (captainStatus?.usable == true) ({ router.present(AppRoute.Captain(newChat = true)) }) else null,
            ) { router.select(it) }
        }
    }

    // Registro ou módulo aberto sobre as abas, com a própria pilha.
    OrvyaSheet(item = router.sheet, onDismiss = { router.closeSheet() }, style = SheetStyle.ROUTE) { sheet ->
        key(sheet) {
            NavStackHost(sheet.stack) { RouteDestination(sheet.route) }
        }
    }
    // A Pesquisa global abre em tela inteira, com a mesma pilha das folhas.
    OrvyaSheet(item = router.fullScreen, onDismiss = { router.closeFullScreen() }, style = SheetStyle.FULL_SCREEN) { sheet ->
        key(sheet) {
            NavStackHost(sheet.stack) { RouteDestination(sheet.route) }
        }
    }
}

@Composable
private fun TabRoot(tab: AppTab) {
    when (tab) {
        AppTab.AGENDA -> AgendaView()
        AppTab.MATTERS -> MattersListView()
        AppTab.PUBLICATIONS -> PublicationsListView()
        AppTab.ALERTS -> AlertsView()
        AppTab.MENU -> OfficeMenuView()
    }
}

/**
 * Barra de abas: opaca e branca, com a divisória de 3 dp por cima; ícones sempre em contorno, o escolhido no azul da marca
 * e o contador vermelho de não lidas nas Notificações.
 */
@Composable
private fun TabBar(
    tabs: List<AppTab>,
    selected: AppTab,
    unread: Int,
    publications: Int,
    onCaptain: (() -> Unit)? = null,
    onSelect: (AppTab) -> Unit,
) {
    val c = Orvya.colors
    Column(Modifier.fillMaxWidth().background(c.canvas).windowInsetsPadding(WindowInsets.navigationBars)) {
        OrvyaDivider()
        Row(Modifier.fillMaxWidth().height(56.dp), verticalAlignment = Alignment.CenterVertically) {
            tabs.forEach { tab ->
                // O Captain antes do Menu, como no iPhone (no lugar que era das Notificações).
                if (tab == AppTab.MENU && onCaptain != null) CaptainTabItem(onCaptain)
                val isSelected = tab == selected
                val tint = if (isSelected) c.brandPrimary else c.graphite
                Column(
                    Modifier.weight(1f).height(56.dp)
                        .semantics(mergeDescendants = true) { this.selected = isSelected; contentDescription = when {
                            tab == AppTab.MENU && unread > 0 -> "${tab.title}, $unread notificações não lidas"
                            tab == AppTab.PUBLICATIONS && publications > 0 -> "${tab.title}, $publications a tratar"
                            else -> tab.title
                        } }
                        .testTag("tab.${tab.raw}")
                        .pressDim(role = Role.Tab) { onSelect(tab) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
                ) {
                    Box {
                        Icon(sfIcon(tab.icon), contentDescription = null, tint = tint, modifier = Modifier.size(26.dp))
                        if (tab == AppTab.MENU && unread > 0) CountBadge(unread, Modifier.offset(x = 14.dp, y = (-6).dp))
                        if (tab == AppTab.PUBLICATIONS && publications > 0) CountBadge(publications, Modifier.offset(x = 14.dp, y = (-6).dp))
                    }
                    Spacer(Modifier.height(3.dp))
                    Text(tab.title, style = Orvya.type.caption2.w(FontWeight.Medium), color = tint, maxLines = 1)
                }
            }
        }
    }
}

/**
 * O Captain na barra, como item comum antes do Menu (igual ao iPhone): a marca no estilo dos outros ícones e o nome. Abre
 * direto uma conversa nova, em branco; nunca fica como a aba escolhida.
 */
@Composable
private fun androidx.compose.foundation.layout.RowScope.CaptainTabItem(onClick: () -> Unit) {
    val c = Orvya.colors
    Column(
        Modifier.weight(1f).height(56.dp)
            .semantics(mergeDescendants = true) { contentDescription = "Captain" }
            .testTag("tab.captain")
            .pressDim { onClick() },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
    ) {
        Box(Modifier.size(26.dp), contentAlignment = Alignment.Center) { net.orvya.core.ui.CaptainMark(24.dp, color = c.graphite) }
        Spacer(Modifier.height(3.dp))
        Text("Captain", style = Orvya.type.caption2.w(FontWeight.Medium), color = c.graphite, maxLines = 1)
    }
}

/**
 * Aba Menu: a pessoa no topo (abre a Conta), as abas da barra (abrem a aba) e os módulos do escritório numa lista direta,
 * com as mesmas regras de plano e perfil do menu da web, e Sair no fim; a Pesquisa global fica na lupa do topo.
 */
@Composable
fun OfficeMenuView() {
    val session = LocalSession.current
    val router = LocalRouter.current
    val scope = rememberCoroutineScope()
    var confirmLogout by remember { mutableStateOf(false) }
    val me = session.me
    val member = session.member
    val tabItems = AppTab.entries.filter { it != AppTab.MENU && it != AppTab.ALERTS && it in router.availableTabs }
    val captain = rememberCaptainStatus()
    val items = buildList {
        add(AppDestination.CONTACTS)
        add(AppDestination.DOCUMENTS)
        if (me?.feature("lawsuitSearch") == true) add(AppDestination.LAWSUIT_SEARCH)
        if (me?.feature("odsign") == true) add(AppDestination.ODSIGN)
        if (member?.can(OfficeAction.FINANCIAL_ACCESS) == true) {
            add(AppDestination.FINANCIAL)
            add(AppDestination.CHARGES)
        } else if (member?.can(OfficeAction.HONORARIES_ACCESS) == true && me?.feature("billing") == true) {
            add(AppDestination.HONORARIES)
        }
        // O Captain fica no lugar da antiga Análise com IA (saiu do servidor em 01/12/2026), com o Captain liberado.
        if (captain?.usable == true) add(AppDestination.CAPTAIN)
        if (member?.can(OfficeAction.ADMIN_ACCESS) == true) add(AppDestination.ADMIN)
    }
    OrvyaScreen(
        title = "Menu",
        actions = { TopBarIconButton("magnifyingglass", "Pesquisar", Modifier.testTag("menu.search")) { router.present(AppRoute.Module("search")) } },
    ) {
        LazyColumn(Modifier.fillMaxSize().padding(horizontal = OrvyaLayout.margin).testTag("menu.lista")) {
            item {
                val name = me?.user?.displayName ?: ""
                Row(
                    Modifier.fillMaxWidth().padding(bottom = 8.dp)
                        .semantics(mergeDescendants = true) { contentDescription = "Conta de $name" }
                        .testTag("more.profile")
                        .rowPress { router.present(AppRoute.Module("profile")) }
                        .padding(vertical = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AccountAvatar(name, me?.user?.hasPhoto == true, 44.dp)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(name, style = Orvya.type.body.w(FontWeight.SemiBold), color = Orvya.colors.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(accountLine(me?.user?.email, me?.tenant?.name), style = Orvya.type.subheadline, color = Orvya.colors.graphite, maxLines = 2)
                    }
                    Icon(sfIcon("chevron.right"), contentDescription = null, tint = Orvya.colors.graphite, modifier = Modifier.size(18.dp))
                }
            }
            tabItems.forEach { tab ->
                item(key = "tab-${tab.raw}") { MenuRow(tab.title, tab.icon, Modifier.testTag("more.${tab.raw}")) { router.present(AppRoute.Module(tab.raw)) } }
            }
            // Notificações (fora da barra desde 11/12/2026), com o número de não lidas.
            item(key = "alerts") {
                MenuRow(AppTab.ALERTS.title, AppTab.ALERTS.icon, Modifier.testTag("more.alerts"), badge = AlertsBadge.unread) {
                    router.present(AppRoute.Module("alerts"))
                }
            }
            items.forEach { d ->
                item(key = d.module) {
                    if (d == AppDestination.CAPTAIN) {
                        // Como o item do menu lateral do web: a marca do Captain e "Experimente o Captain" em degradê.
                        MenuRow(
                            "Experimente o Captain", d.icon, Modifier.testTag("more.${d.module}"),
                            iconContent = { net.orvya.core.ui.CaptainMark(26.dp) },
                            titleContent = { net.orvya.core.ui.CaptainWordmark("Experimente o Captain", Orvya.type.body) },
                        ) { router.present(AppRoute.Module(d.module)) }
                    } else {
                        MenuRow(d.title, d.icon, Modifier.testTag("more.${d.module}"), drawable = if (d == AppDestination.CALCULATIONS) CoreR.drawable.icon_calculator else null) {
                            router.present(AppRoute.Module(d.module))
                        }
                    }
                }
            }
            item { MenuRow("Sair", "rectangle.portrait.and.arrow.right", Modifier.testTag("menu.logout")) { confirmLogout = true } }
            item {
                Text(
                    AppEnvironment.appVersion.let { "Orvya $it" },
                    style = Orvya.type.footnote,
                    color = Orvya.colors.graphite,
                    modifier = Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 32.dp),
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
            }
        }
    }
    // Sair pede confirmação para um toque sem querer não encerrar a sessão.
    OrvyaDialog(
        visible = confirmLogout,
        onDismiss = { confirmLogout = false },
        title = "Sair da conta?",
        message = "Para voltar, entre de novo com seu e-mail e senha ou Google.",
        buttons = listOf(
            DialogButton("Sair", DialogRole.DESTRUCTIVE, "menu.logout.confirmar") { scope.launch { session.logout() } },
            DialogButton("Cancelar", DialogRole.CANCEL),
        ),
    )
}


/**
 * Pede a permissão de notificações (Android 13+) uma vez, ao abrir a sessão do escritório, como o iPhone pede ao entrar;
 * aceita, registra o aparelho para o push.
 */
@Composable
private fun NotificationPermissionRequest() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val session = LocalSession.current
    if (android.os.Build.VERSION.SDK_INT < 33) return
    val launcher = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.RequestPermission(),
    ) { granted ->
        val me = session.me
        if (granted && me != null) net.orvya.android.push.Push.sessionDidStart(context, session.client, me)
    }
    LaunchedEffect(Unit) {
        val prefs = context.getSharedPreferences("orvya.push.ask", android.content.Context.MODE_PRIVATE)
        val granted = androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!granted && !prefs.getBoolean("asked", false) && net.orvya.android.push.Push.configured(context)) {
            prefs.edit().putBoolean("asked", true).apply()
            launcher.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}
