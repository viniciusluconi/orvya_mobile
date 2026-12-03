package net.orvya.kit

import java.io.ByteArrayOutputStream
import java.util.UUID

/** Corpo multipart/form-data. Campos repetidos seguem como `nome[]`, que o PHP lê como lista (como `multipartForm` do web). */
class MultipartForm(val boundary: String = "OrvyaBoundary-${UUID.randomUUID()}") {
    class Part(val name: String, val value: ByteArray, val fileName: String?, val mimeType: String?)

    private val _parts = mutableListOf<Part>()
    val parts: List<Part> get() = _parts

    fun add(name: String, value: String?): MultipartForm = apply {
        if (value != null) _parts += Part(name, value.toByteArray(Charsets.UTF_8), null, null)
    }

    fun addFile(name: String, data: ByteArray, fileName: String, mimeType: String): MultipartForm = apply {
        _parts += Part(name, data, fileName, mimeType)
    }

    val payloadBytes: Int get() = _parts.sumOf { it.value.size }

    val contentType: String get() = "multipart/form-data; boundary=$boundary"

    fun encoded(): ByteArray {
        val counts = _parts.groupingBy { it.name }.eachCount()
        val out = ByteArrayOutputStream()
        fun w(s: String) = out.write(s.toByteArray(Charsets.UTF_8))
        for (p in _parts) {
            val name = if ((counts[p.name] ?: 0) > 1 && !p.name.endsWith("]")) p.name + "[]" else p.name
            w("--$boundary\r\n")
            var disposition = "Content-Disposition: form-data; name=\"${escape(name)}\""
            if (p.fileName != null) disposition += "; filename=\"${escape(p.fileName)}\""
            w("$disposition\r\n")
            if (p.mimeType != null) w("Content-Type: ${p.mimeType}\r\n")
            w("\r\n")
            out.write(p.value)
            w("\r\n")
        }
        w("--$boundary--\r\n")
        return out.toByteArray()
    }

    companion object {
        /** Limite total do envio, igual ao `UPLOAD_MAX_TOTAL_BYTES` do pacote shared. */
        const val MAX_TOTAL_BYTES = 29 * 1024 * 1024
        /** Limite por arquivo (`UPLOAD_MAX_FILE_BYTES`) e de arquivos por envio (`UPLOAD_MAX_FILES`). */
        const val MAX_FILE_BYTES = 25 * 1024 * 1024
        const val MAX_FILES = 20

        private fun escape(s: String) = s.replace("\\", "\\\\").replace("\"", "%22").replace("\r", "").replace("\n", "")

        /** Tipo MIME pela extensão (os uploads do Orvya conferem o conteúdo no servidor). */
        fun mimeType(forExtension: String): String = when (forExtension.lowercase()) {
            "pdf" -> "application/pdf"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "heic" -> "image/heic"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "xls" -> "application/vnd.ms-excel"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "odt" -> "application/vnd.oasis.opendocument.text"
            "txt" -> "text/plain"
            "csv" -> "text/csv"
            "json" -> "application/json"
            "rtf" -> "application/rtf"
            "zip" -> "application/zip"
            "mp3" -> "audio/mpeg"
            "m4a" -> "audio/mp4"
            "mp4" -> "video/mp4"
            "mov" -> "video/quicktime"
            else -> "application/octet-stream"
        }
    }
}
