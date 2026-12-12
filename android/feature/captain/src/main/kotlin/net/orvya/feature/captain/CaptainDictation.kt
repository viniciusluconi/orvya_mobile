package net.orvya.feature.captain

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * Áudio do Captain: a pessoa fala, o reconhecimento de voz do aparelho transcreve (pt-BR, no próprio aparelho quando o
 * Android tem o pacote de português, senão pelo serviço de voz do sistema) e o texto vai como mensagem. O áudio não sai
 * do aparelho pelo Orvya nem fica guardado: só o texto é enviado ao Captain, como se tivesse sido digitado.
 *
 * O reconhecimento do Android para sozinho depois de um silêncio: enquanto a pessoa não toca em enviar, ele recomeça e
 * os trechos se juntam. `finish` para de ouvir, espera o último trecho e devolve o texto inteiro.
 */
class CaptainDictation(private val context: Context) {
    enum class Phase { IDLE, RECORDING, FINISHING }

    var phase by mutableStateOf(Phase.IDLE)
        private set

    /** Início da gravação (relógio do sistema), para o tempo ao lado do ponto vermelho. */
    var startedAt by mutableLongStateOf(0L)
        private set

    /** Níveis recentes da voz (0 a 1), para as barrinhas. */
    var levels by mutableStateOf(emptyList<Float>())
        private set

    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var onDevice = false
    private val segments = mutableListOf<String>()
    private var partial = ""
    private var onText: ((String) -> Unit)? = null
    private var onError: ((String) -> Unit)? = null
    private val finishTimeout = Runnable { deliver() }
    private val limit = Runnable { if (phase == Phase.RECORDING) finish() }

    /** Há reconhecimento de voz no aparelho (o do sistema ou o local). */
    val available: Boolean
        get() = SpeechRecognizer.isRecognitionAvailable(context) ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && SpeechRecognizer.isOnDeviceRecognitionAvailable(context))

    /**
     * Começa a ouvir. `onText` recebe o texto transcrito quando a pessoa toca em enviar (ou o tempo máximo acaba);
     * `onError` recebe a mensagem de erro para a pessoa (a gravação termina sem enviar nada).
     */
    fun start(onText: (String) -> Unit, onError: (String) -> Unit): Boolean {
        if (phase != Phase.IDLE) return false
        if (!available) {
            onError("O reconhecimento de voz não está disponível neste aparelho.")
            return false
        }
        this.onText = onText
        this.onError = onError
        segments.clear()
        partial = ""
        levels = emptyList()
        onDevice = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
        if (!create()) {
            onError("Não foi possível começar a gravação.")
            return false
        }
        startedAt = System.currentTimeMillis()
        phase = Phase.RECORDING
        listen()
        handler.postDelayed(limit, MAX_MILLIS)
        return true
    }

    /** Para de ouvir e envia o que foi dito (o último trecho chega em seguida; no máximo alguns segundos depois). */
    fun finish() {
        if (phase != Phase.RECORDING) return
        phase = Phase.FINISHING
        handler.removeCallbacks(limit)
        runCatching { recognizer?.stopListening() }
        handler.postDelayed(finishTimeout, FINISH_TIMEOUT_MILLIS)
    }

    /** Descarta a gravação, sem enviar. */
    fun cancel() {
        if (phase == Phase.IDLE) return
        reset()
    }

    private fun create(): Boolean {
        destroyRecognizer()
        val r = runCatching {
            if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            } else {
                SpeechRecognizer.createSpeechRecognizer(context)
            }
        }.getOrNull() ?: return false
        r.setRecognitionListener(listener)
        recognizer = r
        return true
    }

    private fun listen() {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, LANGUAGE)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            // Pausas para pensar não encerram o trecho tão cedo (nem todo serviço de voz respeita).
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 4_000L)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 4_000L)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
        }
        runCatching { recognizer?.startListening(intent) }.onFailure { fail("Não foi possível começar a gravação.") }
    }

    /** O trecho terminou (silêncio): ainda gravando, recomeça; terminando, entrega o texto. */
    private fun segmentEnded() {
        when (phase) {
            Phase.RECORDING -> handler.post { if (phase == Phase.RECORDING) listen() }
            Phase.FINISHING -> deliver()
            Phase.IDLE -> Unit
        }
    }

    private fun deliver() {
        if (phase == Phase.IDLE) return
        val text = (segments + partial).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" ")
        val done = onText
        val failed = onError
        reset()
        if (text.isBlank()) failed?.invoke("Não entendi o áudio. Tente falar mais perto do microfone.") else done?.invoke(text)
    }

    private fun fail(message: String) {
        val failed = onError
        reset()
        failed?.invoke(message)
    }

    private fun reset() {
        handler.removeCallbacks(finishTimeout)
        handler.removeCallbacks(limit)
        destroyRecognizer()
        phase = Phase.IDLE
        levels = emptyList()
        segments.clear()
        partial = ""
        onText = null
        onError = null
    }

    private fun destroyRecognizer() {
        recognizer?.let { r ->
            runCatching { r.cancel() }
            runCatching { r.destroy() }
        }
        recognizer = null
    }

    private fun first(results: Bundle?): String =
        results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit

        override fun onRmsChanged(rmsdB: Float) {
            if (phase != Phase.RECORDING) return
            // O nível vai de cerca de -2 dB (silêncio) a 10 dB (voz alta).
            val level = ((rmsdB + 2f) / 12f).coerceIn(0f, 1f)
            levels = (levels + level).takeLast(MAX_LEVELS)
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val text = first(partialResults)
            if (text.isNotBlank()) partial = text
        }

        override fun onResults(results: Bundle?) {
            val text = first(results).ifBlank { partial }
            if (text.isNotBlank()) segments += text
            partial = ""
            segmentEnded()
        }

        override fun onError(error: Int) {
            if (phase == Phase.IDLE) return
            // O pacote de português do reconhecimento local não está instalado: usa o serviço de voz do sistema.
            if (onDevice && isLanguageUnavailable(error) && phase == Phase.RECORDING) {
                onDevice = false
                if (create()) listen() else fail("Não foi possível começar a gravação.")
                return
            }
            when (error) {
                // Silêncio ou nada reconhecido no trecho: o que já foi dito fica e a gravação continua.
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> {
                    if (partial.isNotBlank()) segments += partial
                    partial = ""
                    segmentEnded()
                }
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                    fail("Permita o microfone nas configurações do Android para enviar áudio ao Captain.")
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                    if (phase == Phase.FINISHING) deliver() else fail("Sem conexão para transcrever o áudio. Tente de novo.")
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY ->
                    if (phase == Phase.FINISHING) deliver() else fail("O microfone está em uso por outro app.")
                else -> if (phase == Phase.FINISHING) deliver() else fail("Não foi possível transcrever o áudio. Tente de novo.")
            }
        }
    }

    private fun isLanguageUnavailable(error: Int): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED || error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE)

    companion object {
        const val LANGUAGE = "pt-BR"
        /** Até 3 minutos por áudio: no limite, o que foi dito é enviado. */
        const val MAX_MILLIS = 3 * 60_000L
        private const val FINISH_TIMEOUT_MILLIS = 6_000L
        private const val MAX_LEVELS = 32
    }
}
