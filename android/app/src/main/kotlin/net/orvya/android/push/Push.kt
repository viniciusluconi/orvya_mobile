package net.orvya.android.push

import android.Manifest
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import net.orvya.android.BuildConfig
import net.orvya.android.MainActivity
import net.orvya.android.OrvyaApplication
import net.orvya.android.R
import net.orvya.kit.ApiClient
import net.orvya.kit.Endpoint
import net.orvya.kit.Me
import net.orvya.kit.jsonObjectOf

/**
 * Notificações push pelo Firebase Cloud Messaging (no iPhone, o APNs): o aparelho é registrado em `POST /me/devices` ao abrir
 * a sessão do escritório (com a permissão de notificações) e removido ao sair (`DELETE /me/devices/android/current`). O
 * conteúdo do aviso nunca vai no push: só o identificador, e o app mostra um texto genérico. Sem a configuração do Firebase
 * no build, o push fica desligado.
 */
object Push {
    const val EXTRA_ALERT = "orvya.alert"
    private const val PREFS = "orvya.push"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun configured(context: Context): Boolean = FirebaseApp.getApps(context).isNotEmpty() || runCatching { FirebaseApp.initializeApp(context) != null }.getOrDefault(false)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun notificationsAllowed(context: Context): Boolean =
        NotificationManagerCompat.from(context).areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

    /** Sessão do escritório aberta: registra o aparelho (portal e impersonação não recebem push). */
    fun sessionDidStart(context: Context, client: ApiClient, me: Me) {
        if (me.isPortal || me.impersonation != null || me.tenant == null) return
        val app = context.applicationContext
        if (!configured(app) || !notificationsAllowed(app)) return
        prefs(app).edit().putString("user", me.user.id).apply()
        scope.launch { runCatching { register(client) } }
    }

    /** Antes de sair: remove o aparelho desta sessão no servidor e as notificações mostradas. */
    fun sessionWillEnd(context: Context, client: ApiClient) {
        val app = context.applicationContext
        val had = prefs(app).contains("user")
        prefs(app).edit().clear().apply()
        NotificationManagerCompat.from(app).cancelAll()
        if (had) scope.launch { runCatching { client.execute(Endpoint.delete("/me/devices/android/current")) } }
    }

    suspend fun register(client: ApiClient) {
        val token = FirebaseMessaging.getInstance().token.await()
        client.execute(
            Endpoint.post(
                "/me/devices",
                jsonObjectOf("platform" to "ANDROID", "environment" to "production", "token" to token, "appVersion" to BuildConfig.VERSION_NAME),
            ),
        )
    }

    fun onNewToken(context: Context) {
        val app = context.applicationContext as? OrvyaApplication ?: return
        if (!prefs(app).contains("user")) return
        scope.launch { runCatching { register(app.environment.client) } }
    }

    fun show(context: Context, data: Map<String, String>) {
        val alertId = data["alertId"] ?: return
        val user = data["userId"] ?: return
        if (prefs(context).getString("user", null) != user) return
        if (!notificationsAllowed(context)) return
        val open = Intent(context, MainActivity::class.java).setAction("net.orvya.android.ALERT.$alertId")
            .putExtra(EXTRA_ALERT, alertId).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pending = PendingIntent.getActivity(context, alertId.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = NotificationCompat.Builder(context, OrvyaApplication.NOTIFICATION_CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ContextCompat.getColor(context, R.color.ic_launcher_background))
            .setContentTitle("Orvya")
            .setContentText("Você recebeu uma notificação do escritório.")
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        try {
            NotificationManagerCompat.from(context).notify(alertId, 0, notification)
        } catch (_: SecurityException) {
            // Permissão retirada entre a conferência e o aviso: nada a mostrar.
        }
    }
}

class OrvyaMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) = Push.onNewToken(this)
    override fun onMessageReceived(message: RemoteMessage) = Push.show(this, message.data)
}
