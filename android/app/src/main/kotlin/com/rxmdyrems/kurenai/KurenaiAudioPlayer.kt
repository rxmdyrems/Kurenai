package com.rxmdyrems.kurenai

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Native audio-only playback for music.
 *
 * Stream URLs are resolved on the Dart side (WEB_REMIX + solved sig/n cipher).
 * This bridge hands the URL to Media3/ExoPlayer and reports state back to
 * Flutter. Errors are edge-triggered: an error is sent exactly once per
 * failure, so a failed stream cannot drive the Flutter side into a retry loop
 * or bring a dismissed mini-player back.
 */
object KurenaiAudioPlayer {
    private var player: ExoPlayer? = null
    private var sink: EventChannel.EventSink? = null
    private val handler = Handler(Looper.getMainLooper())
    private var completed = false
    private var pendingError: String? = null
    private var openGeneration = 0L
    private var openStartedAt = 0L
    private var readyLoggedFor = -1L
    private var audibleLoggedFor = -1L
    private var preloadPlayer: ExoPlayer? = null
    private var preloadGeneration = 0L

    private fun logTiming(message: String) {
        android.util.Log.d("KurenaiAudio", "[timing] $message")
        KurenaiDiagnostics.log("media3/timing", message)
    }

    private fun releasePreload() {
        preloadGeneration++
        val p = preloadPlayer
        preloadPlayer = null
        if (p != null) {
            try {
                p.stop()
                p.release()
            } catch (_: Exception) {
            }
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            emitState()
            handler.postDelayed(this, 500)
        }
    }


    private fun ensurePlayer(context: Context): ExoPlayer {
        val existing = player
        if (existing != null) return existing
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.CONTENT_TYPE_MUSIC)
            .build()
        val p = ExoPlayer.Builder(context.applicationContext)
            .setAudioAttributes(attrs, true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) {
                    completed = true
                }
                if (state == Player.STATE_READY && readyLoggedFor != openGeneration) {
                    readyLoggedFor = openGeneration
                    logTiming("prepare_ready gen=$openGeneration ms=${System.currentTimeMillis() - openStartedAt}")
                }
                emitState()
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying && audibleLoggedFor != openGeneration) {
                    audibleLoggedFor = openGeneration
                    logTiming("first_audible gen=$openGeneration ms=${System.currentTimeMillis() - openStartedAt}")
                }
                emitState()
            }
            override fun onPlayerError(error: PlaybackException) {
                var httpCode: Int? = null
                var cause: Throwable? = error.cause
                while (cause != null) {
                    if (cause is HttpDataSource.InvalidResponseCodeException) {
                        httpCode = cause.responseCode
                        break
                    }
                    cause = cause.cause
                }
                val host = try {
                    var c: Throwable? = error.cause
                    var uri: android.net.Uri? = null
                    while (c != null) {
                        if (c is HttpDataSource.InvalidResponseCodeException) { uri = c.dataSpec?.uri; break }
                        c = c.cause
                    }
                    uri?.host
                } catch (_: Exception) { null }
                val msg = "${error.errorCodeName}: ${error.message ?: "playback error"}${if (httpCode != null) " (HTTP $httpCode)" else ""}".take(200)
                android.util.Log.e("KurenaiAudio", "player error ${error.errorCodeName} http=$httpCode host=$host ${error.message}", error)
                KurenaiDiagnostics.log("media3/error", "code=${error.errorCodeName} http=$httpCode host=$host msg=${error.message}")
                synchronized(this@KurenaiAudioPlayer) {
                    pendingError = msg
                }
                emitState()
            }
        })
        player = p
        return p
    }

    fun register(messenger: BinaryMessenger, context: Context) {
        MethodChannel(messenger, "kurenai/audio").setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> {
                    ensurePlayer(context)
                    result.success(null)
                }
                "open" -> {
                    ensurePlayer(context)
                    val url = call.argument<String>("url")
                    val headers = call.argument<Map<String, String>>("headers")
                    if (url == null) {
                        result.error("no_url", "No URL", null)
                        return@setMethodCallHandler
                    }
                    completed = false
                    synchronized(this@KurenaiAudioPlayer) { pendingError = null }
                    openGeneration++
                    openStartedAt = System.currentTimeMillis()
                    releasePreload()
                    // Contract: `open` prepares the item AND starts playback.
                    // Dart does not call `play` after `open`.
                    val host = try { Uri.parse(url).host } catch (_: Exception) { "?" }
                    android.util.Log.d("KurenaiAudio", "open gen=$openGeneration host=$host headerKeys=${headers?.keys}")
                    KurenaiDiagnostics.log("media3", "open gen=$openGeneration host=$host headerKeys=${headers?.keys}")
                    logTiming("open_start gen=$openGeneration")
                    val appContext = context.applicationContext
                    val requestHeaders = headers ?: emptyMap()
                    val httpFactory = YouTubeFixingHttpDataSourceFactory()
                        .setDefaultRequestProperties(requestHeaders)
                    val mediaSourceFactory = DefaultMediaSourceFactory(
                        DefaultDataSource.Factory(appContext, httpFactory),
                    )
                    val mime = parseMime(url)
                    val builder = MediaItem.Builder().setUri(url)
                    if (mime != null) builder.setMimeType(mime)
                    val mediaItem = builder.build()
                    try {
                        player?.stop()
                        player?.clearMediaItems()
                        player?.setMediaSource(mediaSourceFactory.createMediaSource(mediaItem))
                        player?.prepare()
                        player?.play()
                        logTiming("open_prepare_called gen=$openGeneration ms=${System.currentTimeMillis() - openStartedAt}")
                        result.success(null)
                    } catch (e: Exception) {
                        synchronized(this@KurenaiAudioPlayer) {
                            pendingError = (e.message ?: "prepare failed").take(200)
                        }
                        android.util.Log.e("KurenaiAudio", "open failed", e)
                        KurenaiDiagnostics.log("media3/error", "open failed: ${e.message}")
                        emitState()
                        result.error("open_failed", e.message, null)
                    }
                }
                "preload" -> {
                    if (player == null) ensurePlayer(context)
                    val url = call.argument<String>("url")
                    val headers = call.argument<Map<String, String>>("headers")
                    if (url == null || url.isEmpty() || player == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    releasePreload()
                    val gen = preloadGeneration
                    val host = try { Uri.parse(url).host } catch (_: Exception) { "?" }
                    try {
                        val appContext = context.applicationContext
                        val httpFactory = YouTubeFixingHttpDataSourceFactory()
                            .setDefaultRequestProperties(headers ?: emptyMap())
                        val factory = DefaultMediaSourceFactory(
                            DefaultDataSource.Factory(appContext, httpFactory),
                        )
                        val builder = MediaItem.Builder().setUri(url)
                        parseMime(url)?.let { builder.setMimeType(it) }
                        val next = ExoPlayer.Builder(appContext).build()
                        next.volume = 0f
                        next.setMediaSource(factory.createMediaSource(builder.build()))
                        next.prepare()
                        preloadPlayer = next
                        android.util.Log.d("KurenaiAudio", "preload gen=$gen host=$host")
                        KurenaiDiagnostics.log("media3/preload", "gen=$gen host=$host")
                        result.success(true)
                    } catch (e: Exception) {
                        android.util.Log.w("KurenaiAudio", "preload failed: ${e.message}")
                        KurenaiDiagnostics.log("media3/error", "preload failed: ${e.message}")
                        result.success(false)
                    }
                }
                "play" -> { player?.play(); result.success(null) }
                "pause" -> { player?.pause(); result.success(null) }
                "seek" -> {
                    val ms = (call.argument<Number>("ms") ?: 0).toLong()
                    player?.seekTo(ms)
                    result.success(null)
                }
                "stop" -> {
                    completed = false
                    synchronized(this@KurenaiAudioPlayer) { pendingError = null }
                    releasePreload()
                    player?.stop()
                    player?.clearMediaItems()
                    emitState()
                    result.success(null)
                }
                "setVolume" -> {
                    val v = (call.argument<Number>("volume") ?: 1.0).toFloat()
                    player?.volume = v
                    result.success(null)
                }
                "dispose" -> {
                    handler.removeCallbacks(tick)
                    releasePreload()
                    player?.release()
                    player = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "kurenai/audio_events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink?) {
                sink = events
                handler.removeCallbacks(tick)
                handler.post(tick)
            }
            override fun onCancel(args: Any?) {
                sink = null
                handler.removeCallbacks(tick)
            }
        })
    }

    private fun parseMime(url: String): String? {
        val match = Regex("[?&]mime=([^&]+)").find(url)
        return match?.groupValues?.get(1)?.let { java.net.URLDecoder.decode(it, "UTF-8") }
    }

    private fun emitState() {
        val p = player ?: return
        val s = sink ?: return
        val pos = p.currentPosition
        val dur = p.duration.takeIf { it != C.TIME_UNSET } ?: 0L
        val playbackState = p.playbackState
        val state = when {
            playbackState == Player.STATE_BUFFERING -> "loading"
            playbackState == Player.STATE_READY && p.isPlaying -> "playing"
            playbackState == Player.STATE_READY -> "paused"
            playbackState == Player.STATE_ENDED -> "ended"
            else -> "idle"
        }
        val err: String?
        synchronized(this@KurenaiAudioPlayer) {
            err = pendingError
            pendingError = null
        }
        val map = mapOf(
            "playing" to p.isPlaying,
            "positionMs" to pos,
            "durationMs" to dur,
            "buffering" to (playbackState == Player.STATE_BUFFERING),
            "completed" to completed,
            "state" to state,
            "error" to err,
        )
        handler.post { s.success(map) }
    }
}

/**
 * HTTP data source for googlevideo streams.
 *
 * googlevideo rejects unbounded Range requests and full-file Range requests
 * with HTTP 403 (checked against real streams: `bytes=0-` and
 * `bytes=0-(clen-1)` both return 403, while bounded chunks return 206).
 * This source always requests bounded chunks of at most [CHUNK_SIZE] bytes and
 * opens the next chunk seamlessly when the current one ends. Seeking is just a
 * new open() at the requested position. Redirects (googlevideo answers larger
 * positions with 302) are followed by [DefaultHttpDataSource].
 */
class YouTubeFixingHttpDataSource(
    private val delegate: DefaultHttpDataSource,
    private val defaultHeaders: Map<String, String> = emptyMap(),
) : HttpDataSource {
    private var baseSpec: DataSpec? = null
    private var totalLength: Long = C.LENGTH_UNSET.toLong()
    private var chunkStart: Long = 0
    private var chunkEnd: Long = -1
    private var remaining: Long = C.LENGTH_UNSET.toLong()
    private var chunked = false

    override fun open(dataSpec: DataSpec): Long {
        close()
        baseSpec = dataSpec
        val url = dataSpec.uri.toString()
        var clen = parseClen(url)
        if (clen == null) clen = contentLengthFromHead(url, defaultHeaders)
        totalLength = clen ?: C.LENGTH_UNSET.toLong()
        val pos = dataSpec.position
        val openStartAt = System.currentTimeMillis()
        remaining = when {
            dataSpec.length != C.LENGTH_UNSET.toLong() -> dataSpec.length
            clen != null -> (clen - pos).coerceAtLeast(0)
            else -> C.LENGTH_UNSET.toLong()
        }
        chunked = totalLength != C.LENGTH_UNSET.toLong() && totalLength > 0
        android.util.Log.d(
            "KurenaiAudio",
            "datasource open pos=$pos reqLen=${dataSpec.length} clen=$clen chunked=$chunked",
        )
        if (!chunked) {
            val result = delegate.open(dataSpec)
            chunkStart = pos
            chunkEnd = Long.MAX_VALUE
            return result
        }
        openChunk(pos)
        android.util.Log.d(
            "KurenaiAudio",
            "[timing] datasource_first_chunk ms=${System.currentTimeMillis() - openStartAt}",
        )
        return if (remaining != C.LENGTH_UNSET.toLong()) remaining else totalLength - pos
    }

    private fun openChunk(start: Long) {
        val spec = baseSpec ?: return
        val maxEnd = if (totalLength != C.LENGTH_UNSET.toLong()) totalLength - 1 else Long.MAX_VALUE
        val end = minOf(start + CHUNK_SIZE - 1, maxEnd)
        val len = (end - start + 1).coerceAtLeast(1)
        val sub = spec.buildUpon().setPosition(start).setLength(len).build()
        delegate.open(sub)
        chunkStart = start
        chunkEnd = end
        android.util.Log.d("KurenaiAudio", "chunk $start-$end code=${delegate.responseCode}")
    }

    override fun read(buffer: ByteArray, offset: Int, readLength: Int): Int {
        if (readLength == 0) return 0
        if (remaining == 0L) return C.RESULT_END_OF_INPUT
        var attempts = 0
        while (attempts < 2) {
            attempts++
            val want = if (remaining == C.LENGTH_UNSET.toLong()) readLength else minOf(readLength.toLong(), remaining).toInt()
            if (want <= 0) return C.RESULT_END_OF_INPUT
            val read = delegate.read(buffer, offset, want)
            if (read != C.RESULT_END_OF_INPUT) {
                if (remaining != C.LENGTH_UNSET.toLong()) remaining -= read
                return read
            }
            // End of the current chunk: open the next one if more bytes remain.
            if (!chunked) return C.RESULT_END_OF_INPUT
            val next = chunkEnd + 1
            if (totalLength != C.LENGTH_UNSET.toLong() && next >= totalLength) {
                return C.RESULT_END_OF_INPUT
            }
            if (remaining != C.LENGTH_UNSET.toLong() && remaining <= 0) {
                return C.RESULT_END_OF_INPUT
            }
            openChunk(next)
        }
        return C.RESULT_END_OF_INPUT
    }

    override fun close() {
        try {
            delegate.close()
        } catch (_: Exception) {
        }
    }

    override fun getUri(): Uri? = delegate.uri

    override fun addTransferListener(transferListener: androidx.media3.datasource.TransferListener) {
        delegate.addTransferListener(transferListener)
    }

    override fun setRequestProperty(name: String, value: String) {
        delegate.setRequestProperty(name, value)
    }

    override fun clearRequestProperty(name: String) {
        delegate.clearRequestProperty(name)
    }

    override fun clearAllRequestProperties() {
        delegate.clearAllRequestProperties()
    }

    override fun getResponseCode(): Int = delegate.responseCode

    override fun getResponseHeaders(): Map<String, List<String>> = delegate.responseHeaders

    private fun parseClen(url: String): Long? {
        val match = Regex("[?&]clen=(\\d+)").find(url)
        return match?.groupValues?.get(1)?.toLongOrNull()
    }

    private fun contentLengthFromHead(url: String, headers: Map<String, String>): Long? {
        return try {
            val conn = java.net.URL(url).openConnection() as java.net.HttpURLConnection
            conn.requestMethod = "HEAD"
            conn.instanceFollowRedirects = true
            conn.connectTimeout = 8000
            conn.readTimeout = 8000
            headers.forEach { (k, v) -> conn.setRequestProperty(k, v) }
            conn.connect()
            val len = conn.contentLengthLong
            conn.disconnect()
            if (len > 0) len else null
        } catch (e: Exception) {
            android.util.Log.w("KurenaiAudio", "HEAD request failed: ${e.message}")
            null
        }
    }

    companion object {
        /** Bounded chunk size. googlevideo serves these as HTTP 206. */
        const val CHUNK_SIZE = 512L * 1024L
    }
}

class YouTubeFixingHttpDataSourceFactory : HttpDataSource.Factory {
    private val delegate = DefaultHttpDataSource.Factory()
    private var headers: Map<String, String> = emptyMap()

    init {
        delegate.setAllowCrossProtocolRedirects(true)
        delegate.setConnectTimeoutMs(8000)
        delegate.setReadTimeoutMs(15000)
    }

    override fun createDataSource(): HttpDataSource {
        val ds = delegate.createDataSource()
        return YouTubeFixingHttpDataSource(ds as DefaultHttpDataSource, headers)
    }

    override fun setDefaultRequestProperties(headers: Map<String, String>): YouTubeFixingHttpDataSourceFactory {
        this.headers = headers.toMap()
        delegate.setDefaultRequestProperties(headers)
        return this
    }
}
