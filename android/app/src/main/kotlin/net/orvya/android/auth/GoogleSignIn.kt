package net.orvya.android.auth

import android.content.Context
import android.net.Uri
import android.util.Base64
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import java.security.MessageDigest
import java.security.SecureRandom

/**
 * Entrar com o Google no Android: o app abre o Google numa Custom Tab pelo servidor do Orvya
 * (`/auth/google/start?app=android&challenge=`), com PKCE (S256) gerado no aparelho. O retorno chega em
 * `orvya://auth/google?code=` (ou `?erro=`) e o código é trocado pela sessão em `POST /auth/google/app/exchange` com o
 * verificador. Só entra em conta já ligada ao Google; a sessão nunca fica no navegador.
 */
object GoogleSignIn {
    private const val PREFS = "orvya.google"
    private const val KEY_VERIFIER = "verifier"

    /** Gera e guarda o verificador (sobrevive à recriação da Activity enquanto o Google está aberto). */
    fun begin(context: Context): String {
        val bytes = ByteArray(48).also { SecureRandom().nextBytes(it) }
        val verifier = base64Url(bytes)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_VERIFIER, verifier).apply()
        return challenge(verifier)
    }

    /** Verificador da tentativa em andamento (uso único). */
    fun takeVerifier(context: Context): String? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val v = prefs.getString(KEY_VERIFIER, null)
        prefs.edit().remove(KEY_VERIFIER).apply()
        return v
    }

    fun challenge(verifier: String): String = base64Url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray()))

    private fun base64Url(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)

    fun open(context: Context, url: String, toolbarColor: Int) {
        val intent = CustomTabsIntent.Builder()
            .setShowTitle(true)
            .setDefaultColorSchemeParams(CustomTabColorSchemeParams.Builder().setToolbarColor(toolbarColor).build())
            .build()
        intent.launchUrl(context, Uri.parse(url))
    }

    /** Retorno do Google: `code` (sucesso) ou `erro` (código das mensagens do web). */
    data class Callback(val code: String?, val error: String?)

    fun parse(uri: Uri): Callback? {
        if (uri.scheme != "orvya" || uri.host != "auth" || uri.path != "/google") return null
        return Callback(uri.getQueryParameter("code"), uri.getQueryParameter("erro") ?: uri.getQueryParameter("error"))
    }

    /** Mensagens dos códigos de erro, iguais às do web (`GoogleSignIn.tsx`). */
    fun message(code: String): String = when (code) {
        "indisponivel" -> "O login com Google não está disponível no momento."
        "cancelado" -> "O login com Google foi cancelado."
        "sessao-expirada" -> "A tentativa de login com Google expirou. Tente novamente."
        "email-nao-verificado" -> "O e-mail da sua conta Google não está verificado."
        "vinculo-necessario" -> "Já existe uma conta Orvya com este e-mail. Entre com e-mail e senha e conecte o Google em Meu perfil › Segurança."
        "sem-conta" -> "Não há conta Orvya ligada a esta conta Google. Peça um convite ao administrador do seu escritório."
        "sem-acesso" -> "Seu acesso está desativado. Procure o administrador do escritório."
        "desativado" -> "Sua conta está desativada. Procure o administrador do escritório."
        "limite" -> "Muitas tentativas. Aguarde alguns minutos e tente novamente."
        "manutencao" -> "A plataforma está em manutenção. Tente novamente em instantes."
        else -> "Não foi possível entrar com o Google. Tente novamente."
    }
}
