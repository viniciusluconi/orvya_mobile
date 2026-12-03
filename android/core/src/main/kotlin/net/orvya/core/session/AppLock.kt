package net.orvya.core.session

import android.content.Context
import android.content.SharedPreferences
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_WEAK
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * Bloqueio do app pela biometria ou pelo bloqueio de tela do aparelho (no iPhone, Face ID/Touch ID): pede o desbloqueio ao
 * abrir e ao voltar depois de 1 minuto em segundo plano. Ligado em Conta › Segurança.
 */
object AppLock {
    private const val KEY = "orvya.appLock.enabled"
    private var prefs: SharedPreferences? = null

    var isEnabled by mutableStateOf(false)
        private set
    var isLocked by mutableStateOf(false)
        private set
    private var backgroundedAt: Long? = null

    fun init(context: Context) {
        prefs = context.getSharedPreferences("orvya.security", Context.MODE_PRIVATE)
        isEnabled = prefs?.getBoolean(KEY, false) == true
    }

    private fun store(value: Boolean) {
        isEnabled = value
        prefs?.edit()?.putBoolean(KEY, value)?.apply()
    }

    /** Nome do método mostrado nos botões. */
    val methodName: String get() = "biometria ou bloqueio de tela"

    fun isAvailable(context: Context): Boolean =
        BiometricManager.from(context).canAuthenticate(BIOMETRIC_WEAK or DEVICE_CREDENTIAL) == BiometricManager.BIOMETRIC_SUCCESS

    fun lockOnLaunch() { if (isEnabled) isLocked = true }

    fun didEnterBackground() { backgroundedAt = System.currentTimeMillis() }

    fun willEnterForeground() {
        val at = backgroundedAt ?: return
        if (isEnabled && System.currentTimeMillis() - at > 60_000) isLocked = true
    }

    suspend fun unlock(activity: FragmentActivity) {
        if (authenticate(activity, "Desbloquear o Orvya")) isLocked = false
    }

    suspend fun enable(activity: FragmentActivity): Boolean {
        if (!authenticate(activity, "Ativar o bloqueio do Orvya")) return false
        store(true)
        return true
    }

    fun disable() = store(false)

    fun reset() {
        store(false)
        isLocked = false
    }

    private suspend fun authenticate(activity: FragmentActivity, title: String): Boolean = suspendCancellableCoroutine { cont ->
        val prompt = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    if (cont.isActive) cont.resume(true)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (cont.isActive) cont.resume(false)
                }
            },
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setAllowedAuthenticators(BIOMETRIC_WEAK or DEVICE_CREDENTIAL)
            .build()
        runCatching { prompt.authenticate(info) }.onFailure { if (cont.isActive) cont.resume(false) }
    }
}
