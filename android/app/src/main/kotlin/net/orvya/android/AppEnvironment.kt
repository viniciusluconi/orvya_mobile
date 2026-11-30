package net.orvya.android

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.serialization.Serializable
import net.orvya.core.files.TemporaryFiles
import net.orvya.core.session.AppLock
import net.orvya.core.session.SessionStore
import net.orvya.kit.ApiClient
import net.orvya.kit.ApiConfiguration
import net.orvya.kit.CredentialStore
import net.orvya.kit.OrvyaJson
import net.orvya.kit.SessionCredentials

class OrvyaApplication : Application() {
    lateinit var environment: AppEnvironment
        private set

    override fun onCreate() {
        super.onCreate()
        environment = AppEnvironment(this)
        AppLock.init(this)
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(
                NotificationChannel(NOTIFICATION_CHANNEL, getString(R.string.notification_channel), NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
    }

    companion object {
        const val NOTIFICATION_CHANNEL = "avisos"
    }
}

/** Dependências do app: cliente da API e sessão, montados uma vez por processo (o `AppEnvironment` do iOS). */
class AppEnvironment(context: Context) {
    val baseUrl: String = BuildConfig.ORVYA_BASE_URL
    val credentialStore: CredentialStore = KeystoreCredentialStore(context)
    val client = ApiClient(ApiConfiguration(baseUrl, userAgent(context)), credentialStore)
    val session = SessionStore(client) { TemporaryFiles.purge(context) }

    companion object {
        val appVersion: String get() = "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"

        /** Identifica o app nos registros de sessão (Meu perfil › Sessões mostra o User-Agent). */
        fun userAgent(context: Context): String =
            "Orvya-Android/${BuildConfig.VERSION_NAME}(${BuildConfig.VERSION_CODE}) (${Build.MANUFACTURER} ${Build.MODEL}; Android ${Build.VERSION.RELEASE})"
    }
}

/**
 * Cookies da sessão num arquivo cifrado (AES-GCM) pela chave do Android Keystore, fora do backup (o Keychain do iPhone).
 * Chave inválida (restauração, troca de aparelho) apaga o arquivo e a pessoa entra de novo.
 */
class KeystoreCredentialStore(context: Context, scope: String = "session") : CredentialStore {
    private val file = AtomicFile(File(context.noBackupFilesDir, "orvya-$scope"))
    private val alias = "orvya-$scope-v1"

    @Serializable
    private data class Stored(val sid: String? = null, val exp: Long? = null, val csrf: String? = null)

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(
                KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build(),
            )
        }.generateKey()
    }

    @Synchronized
    override fun load(): SessionCredentials {
        if (!file.baseFile.exists()) return SessionCredentials.empty
        return try {
            val bytes = file.readFully()
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
            val json = cipher.doFinal(bytes, 12, bytes.size - 12).decodeToString()
            val s = OrvyaJson.decodeFromString(Stored.serializer(), json)
            if (s.exp != null && s.exp < System.currentTimeMillis()) SessionCredentials(csrfToken = s.csrf)
            else SessionCredentials(s.sid, s.exp, s.csrf)
        } catch (e: Exception) {
            file.delete()
            SessionCredentials.empty
        }
    }

    @Synchronized
    override fun save(credentials: SessionCredentials) {
        if (credentials.sessionToken == null && credentials.csrfToken == null) {
            file.delete()
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val json = OrvyaJson.encodeToString(Stored.serializer(), Stored(credentials.sessionToken, credentials.sessionExpiresAt, credentials.csrfToken))
        val encrypted = cipher.iv + cipher.doFinal(json.encodeToByteArray())
        val out = file.startWrite()
        try {
            out.write(encrypted)
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
        }
    }

    @Synchronized
    override fun clear() {
        file.delete()
    }
}
