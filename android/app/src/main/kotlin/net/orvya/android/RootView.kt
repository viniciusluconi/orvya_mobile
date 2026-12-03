package net.orvya.android

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import kotlinx.coroutines.launch
import net.orvya.android.auth.AuthFlowView
import net.orvya.android.auth.GoogleAuthState
import net.orvya.android.shell.MainShell
import net.orvya.android.shell.RouteDestination
import net.orvya.core.nav.AppRouter
import net.orvya.core.nav.ChromeState
import net.orvya.core.nav.LocalChrome
import net.orvya.core.nav.LocalRouteContent
import net.orvya.core.nav.LocalRouter
import net.orvya.core.nav.LocalSheetHost
import net.orvya.core.nav.OrvyaScreen
import net.orvya.core.nav.NavIcon
import net.orvya.core.nav.SheetHost
import net.orvya.core.nav.SheetHostView
import net.orvya.core.session.AppLock
import net.orvya.core.session.LocalSession
import net.orvya.core.session.LocalToasts
import net.orvya.core.session.SessionState
import net.orvya.core.session.SessionStore
import net.orvya.core.session.ToastCenter
import net.orvya.core.session.ToastOverlay
import net.orvya.core.theme.Orvya
import net.orvya.core.theme.OrvyaLayout
import net.orvya.core.theme.w
import net.orvya.core.ui.PillButton
import net.orvya.core.ui.PillKind
import net.orvya.core.ui.ProgressSpinner
import net.orvya.core.ui.StateMessageView
import net.orvya.core.ui.OrvyaSymbol
import net.orvya.feature.platform.PortalRootView

/** Raiz do app: tema, sessão, roteador, folhas e toasts (o `OrvyaApp` + `RootView` do iOS). */
@Composable
fun OrvyaRoot(
    session: SessionStore,
    router: AppRouter,
    toasts: ToastCenter,
    google: GoogleAuthState,
    inviteToken: String?,
    onInviteHandled: () -> Unit,
) {
    val sheets = remember { SheetHost() }
    val chrome = remember { ChromeState() }
    val context = androidx.compose.ui.platform.LocalContext.current
    CompositionLocalProvider(
        LocalSession provides session,
        LocalRouter provides router,
        LocalToasts provides toasts,
        LocalSheetHost provides sheets,
        LocalChrome provides chrome,
        LocalRouteContent provides { route -> RouteDestination(route) },
        net.orvya.core.session.LocalPushRegistration provides {
            session.me?.let { net.orvya.android.push.Push.sessionDidStart(context, session.client, it) }
        },
    ) {
        Box(Modifier.fillMaxSize().background(Orvya.colors.canvas)) {
            when (val state = session.state) {
                SessionState.Launching -> SplashView()
                SessionState.SignedOut -> AuthFlowView(google, inviteToken, onInviteHandled)
                is SessionState.Failed -> FailedView(state.message)
                is SessionState.SignedIn -> {
                    val me = state.me
                    key(session.contextVersion) {
                        when {
                            me.isPortal -> PortalRootView()
                            me.tenant == null && me.user.isPlatformStaff -> PlatformOnlyView()
                            me.tenant == null -> NoTenantView()
                            else -> MainShell()
                        }
                    }
                }
            }
            SheetHostView(sheets)
            if (session.state is SessionState.SignedIn) AppLockOverlay()
            ToastOverlay(toasts)
        }
    }
}

@Composable
fun SplashView() {
    Column(
        Modifier.fillMaxSize().background(Orvya.colors.canvas),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        OrvyaSymbol(96.dp)
        Spacer(Modifier.height(24.dp))
        ProgressSpinner()
    }
}

@Composable
private fun FailedView(message: String) {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    StateMessageView("Não foi possível abrir o Orvya", message, "exclamationmark.triangle", Modifier.background(Orvya.colors.canvas)) {
        Column(Modifier.widthIn(max = 280.dp).padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            PillButton("Tentar novamente") { scope.launch { session.refresh() } }
            PillButton("Sair", kind = PillKind.SECONDARY) { scope.launch { session.logout() } }
        }
    }
}

/** Conta sem escritório ativo (vínculos removidos): só sair ou trocar de conta. */
@Composable
private fun NoTenantView() {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    OrvyaScreen(title = "Orvya", navigationIcon = NavIcon.None) {
        StateMessageView(
            "Nenhum escritório ativo",
            "Sua conta não tem vínculo ativo com um escritório. Peça um novo convite ao administrador do escritório.",
            "building.2",
        ) {
            PillButton("Sair", Modifier.widthIn(max = 260.dp).padding(top = 6.dp), kind = PillKind.SECONDARY) { scope.launch { session.logout() } }
        }
    }
}

/** Conta só da plataforma (sem escritório): o Super Admin não faz parte do app. */
@Composable
private fun PlatformOnlyView() {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    OrvyaScreen(title = "Orvya", navigationIcon = NavIcon.None) {
        StateMessageView(
            "Administração da plataforma",
            "O Super Admin é usado pelo navegador, em app.orvya.net. No celular, entre com uma conta vinculada a um escritório.",
            "desktopcomputer",
        ) {
            PillButton("Sair", Modifier.widthIn(max = 260.dp).padding(top = 6.dp), kind = PillKind.SECONDARY) { scope.launch { session.logout() } }
        }
    }
}

/** Bloqueio do app (biometria ou bloqueio de tela) sobre o conteúdo. */
@Composable
private fun AppLockOverlay() {
    if (!AppLock.isLocked) return
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val activity = androidx.activity.compose.LocalActivity.current as? FragmentActivity
    Column(
        Modifier.fillMaxSize().background(Orvya.colors.canvas).padding(horizontal = OrvyaLayout.margin),
        verticalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        OrvyaSymbol(64.dp)
        Text("O Orvya está bloqueado", style = Orvya.type.title3.w(FontWeight.SemiBold), color = Orvya.colors.ink)
        PillButton("Desbloquear", Modifier.testTag("applock.unlock")) {
            if (activity != null) scope.launch { AppLock.unlock(activity) }
        }
        PillButton("Sair da conta", kind = PillKind.SECONDARY) {
            AppLock.reset()
            scope.launch { session.logout() }
        }
    }
}
