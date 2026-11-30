package net.orvya.android

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import net.orvya.android.auth.GoogleAuthState
import net.orvya.android.auth.GoogleSignIn
import net.orvya.android.auth.inviteTokenFrom
import net.orvya.android.push.Push
import net.orvya.core.nav.AppRoute
import net.orvya.core.nav.AppRouter
import net.orvya.core.session.AppLock
import net.orvya.core.session.SessionState
import net.orvya.core.session.ToastCenter
import net.orvya.core.theme.OrvyaTheme

/**
 * Única Activity do app (Compose). É `FragmentActivity` para o pedido de biometria do bloqueio do app. Recebe os retornos do
 * login com o Google, os links do Orvya e o toque nas notificações.
 */
class MainActivity : FragmentActivity() {
    private val router = AppRouter()
    private val toasts = ToastCenter()
    private val google = GoogleAuthState()
    private var inviteToken by mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val env = (application as OrvyaApplication).environment
        val session = env.session
        session.onSignedIn = { me ->
            router.reset()
            Push.sessionDidStart(this, env.client, me)
            router.pending?.let {
                router.pending = null
                router.navigate(it)
            }
        }
        session.onSignedOut = {
            Push.sessionWillEnd(this, env.client)
        }
        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStop(owner: LifecycleOwner) = AppLock.didEnterBackground()
            override fun onStart(owner: LifecycleOwner) = AppLock.willEnterForeground()
        })
        if (savedInstanceState == null) AppLock.lockOnLaunch()
        handle(intent)
        setContent {
            val dark = isSystemInDarkTheme()
            DisposableEffect(dark) {
                enableEdgeToEdge(
                    statusBarStyle = if (dark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
                    else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
                    navigationBarStyle = if (dark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
                    else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
                )
                onDispose {}
            }
            OrvyaTheme(dark) {
                LaunchedEffect(Unit) { if (session.state == SessionState.Launching) session.start() }
                OrvyaRoot(session, router, toasts, google, inviteToken) { inviteToken = null }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        intent ?: return
        // Toque numa notificação: abre as Notificações.
        if (intent.getStringExtra(Push.EXTRA_ALERT) != null) {
            open(AppRoute.Module("alerts"))
            return
        }
        val data: Uri = intent.data ?: return
        GoogleSignIn.parse(data)?.let {
            google.pendingCallback = it
            return
        }
        val path = data.path ?: return
        if (path.startsWith("/invite") || path.startsWith("/convite") || data.getQueryParameter("token") != null && path.contains("invite")) {
            inviteToken = inviteTokenFrom(data.toString())
            return
        }
        AppRouter.routeFromPath(path, data.encodedQuery)?.let { open(it) }
    }

    private fun open(route: AppRoute) {
        val env = (application as OrvyaApplication).environment
        if (env.session.state is SessionState.SignedIn) router.navigate(route) else router.pending = route
    }
}
