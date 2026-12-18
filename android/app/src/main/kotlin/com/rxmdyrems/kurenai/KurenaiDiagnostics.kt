package com.rxmdyrems.kurenai

import java.text.SimpleDateFormat
import java.util.ArrayDeque
import java.util.Date
import java.util.Locale

/**
 * Small in-memory ring buffer of native diagnostic lines (Kotlin, Media3,
 * playback). Dart reads it when the user exports logs. Secrets are redacted
 * before storage and the buffer is bounded so it cannot grow without limit.
 */
object KurenaiDiagnostics {
    private const val MAX_LINES = 600
    private val lines = ArrayDeque<String>()
    private val stamp = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)

    @Synchronized
    fun log(category: String, message: String) {
        val clean = redact(message).replace('\n', ' ')
        val line = "${stamp.format(Date())} I [$category] $clean"
        lines.addLast(line)
        while (lines.size > MAX_LINES) lines.removeFirst()
    }

    @Synchronized
    fun dump(): String = lines.joinToString("\n")

    @Synchronized
    fun clear() = lines.clear()

    private fun redact(input: String): String {
        var out = input.replace(Regex("https?://\\S+"), "<url>")
        out = out.replace(
            Regex("(?i)\\b(authorization|bearer|token|password|passwd|session|cookie|apikey|api[_-]?key|sapisid)\\b([\"\\s:=]+)(\\S+)"),
            "$1$2<redacted>",
        )
        return out
    }
}
