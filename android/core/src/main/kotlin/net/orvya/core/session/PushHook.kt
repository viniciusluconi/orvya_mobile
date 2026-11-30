package net.orvya.core.session

import androidx.compose.runtime.staticCompositionLocalOf

/**
 * Registro do aparelho para o push, fornecido pelo `:app` (que tem o Firebase): as telas chamam depois que a pessoa
 * permite as notificações, para o aparelho passar a receber sem esperar a próxima sessão.
 */
val LocalPushRegistration = staticCompositionLocalOf<() -> Unit> { {} }
