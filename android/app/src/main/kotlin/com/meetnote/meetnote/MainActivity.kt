package com.meetnote.meetnote

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.app.Notification
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var systemAudioResult: MethodChannel.Result? = null

    private var notifyChannel: MethodChannel? = null

    /** Meeting a tapped notification asked to open, until Dart takes it. */
    private var launchMeeting: String? = null

    /**
     * The app's Flutter engine outlives this screen. Recording runs in that
     * engine, and the foreground service keeps the process alive, so when
     * the app is swiped away from Recents during a meeting the recording
     * goes on, and opening the app again shows it still running. By default
     * Flutter destroys the engine with the screen, which stopped recording.
     */
    override fun provideFlutterEngine(context: android.content.Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get(ENGINE_ID)?.let { return it }
        return FlutterEngine(context.applicationContext).also { cache.put(ENGINE_ID, it) }
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        launchMeeting = intent?.getStringExtra(EXTRA_MEETING)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val id = intent.getStringExtra(EXTRA_MEETING) ?: return
        notifyChannel?.invokeMethod("open", id)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        notifyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/notify")
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "show" -> {
                            showResult(
                                call.argument<Int>("id") ?: 1,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("text") ?: "",
                                call.argument<String>("meetingId"),
                            )
                            result.success(true)
                        }
                        "launchMeeting" -> {
                            result.success(launchMeeting)
                            launchMeeting = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        // The engine kept running while the app was closed: it will not ask
        // for the meeting to open, so tell it now.
        val pending = launchMeeting
        if (pending != null && flutterEngine.dartExecutor.isExecutingDart) {
            launchMeeting = null
            notifyChannel?.invokeMethod("open", pending)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/audio")
            .setMethodCallHandler { call, result ->
                if (call.method == "clip") {
                    val path = call.argument<String>("path")!!
                    val out = call.argument<String>("out")!!
                    val start = call.argument<Double>("start")!!
                    val end = call.argument<Double>("end")!!
                    thread {
                        val ok = try {
                            AudioClipper.clip(path, out, start, end)
                        } catch (e: Exception) {
                            false
                        }
                        runOnUiThread { result.success(ok) }
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "decodeRanges") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")!!
                val ranges = call.argument<List<List<Double>>>("ranges")!!
                thread {
                    try {
                        val pcm = AudioDecoder.decodeRanges(path, ranges)
                        runOnUiThread { result.success(pcm) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("decode", e.toString(), null) }
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/system_audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(SystemAudio.supported())
                    "start" -> startSystemAudio(result)
                    "read" -> result.success(SystemAudio.drain())
                    "stop" -> {
                        stopService(Intent(this, SystemAudioService::class.java))
                        SystemAudio.clear()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/mic")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(micStatus())
                    // Space left where meetings are stored, in bytes.
                    "freeBytes" -> result.success(
                        try { android.os.StatFs(filesDir.path).availableBytes } catch (e: Exception) { null },
                    )
                    "openSettings" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * A notification that a meeting finished processing or failed. Tapping it
     * opens the app on that meeting. Separate from the ongoing service
     * notification, which goes away when processing ends.
     */
    private fun showResult(id: Int, title: String, text: String, meetingId: String?) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(
                    "results",
                    "Meeting results",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val open = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        if (meetingId != null) open.putExtra(EXTRA_MEETING, meetingId)
        val pi = PendingIntent.getActivity(
            this,
            id,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, "results")
        } else {
            Notification.Builder(this)
        }
        val n = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        try {
            nm.notify(id, n)
        } catch (e: SecurityException) {
            // Notifications turned off for the app: nothing to show.
        }
    }

    companion object {
        const val EXTRA_MEETING = "meetingId"
        private const val ENGINE_ID = "meetnote"
        private const val REQ_SYSTEM_AUDIO = 7301
    }

    /**
     * Asks Android's "start recording or casting" consent, then starts the
     * capture service. Answers true once sound is flowing, false if the user
     * said no.
     */
    private fun startSystemAudio(result: MethodChannel.Result) {
        if (!SystemAudio.supported()) {
            result.error("system_audio", "Android 10 or newer is needed", null)
            return
        }
        systemAudioResult?.success(false)
        systemAudioResult = result
        SystemAudio.clear()
        startActivityForResult(SystemAudio.consentIntent(this), REQ_SYSTEM_AUDIO)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_SYSTEM_AUDIO) return
        val result = systemAudioResult ?: return
        systemAudioResult = null
        if (resultCode != RESULT_OK || data == null) {
            result.success(false)
            return
        }
        SystemAudio.onStarted = { error ->
            if (error == null) result.success(true) else result.error("system_audio", error, null)
        }
        val intent = Intent(this, SystemAudioService::class.java)
            .putExtra(SystemAudioService.EXTRA_CODE, resultCode)
            .putExtra(SystemAudioService.EXTRA_DATA, data)
        startForegroundService(intent)
    }

    /**
     * Whether a phone or VoIP call is active, and whether Android is
     * silencing a recording because another app has priority on the
     * microphone (Android 10+). Used only as a hint for why the recording
     * level dropped to digital silence.
     */
    private fun micStatus(): Map<String, Any> {
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        val inCall = am.mode == AudioManager.MODE_IN_CALL ||
            am.mode == AudioManager.MODE_IN_COMMUNICATION ||
            am.mode == AudioManager.MODE_RINGTONE
        val silenced = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            am.activeRecordingConfigurations.any { it.isClientSilenced }
        return mapOf("inCall" to inCall, "silenced" to silenced)
    }
}

/**
 * Copies part of an Opus (Ogg) or AAC (MP4) recording into a new file of
 * the same kind without re-encoding it, so a long meeting can be sent to a
 * speech model part by part. Returns false for any other format.
 */
object AudioClipper {
    fun clip(path: String, out: String, startSec: Double, endSec: Double): Boolean {
        val ex = MediaExtractor()
        ex.setDataSource(path)
        var muxer: android.media.MediaMuxer? = null
        try {
            val track = (0 until ex.trackCount).firstOrNull {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return false
            val format = ex.getTrackFormat(track)
            val mime = format.getString(MediaFormat.KEY_MIME)
            val kind = when {
                mime == MediaFormat.MIMETYPE_AUDIO_OPUS &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ->
                    android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG
                mime == MediaFormat.MIMETYPE_AUDIO_AAC ->
                    android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
                else -> return false
            }
            ex.selectTrack(track)
            val startUs = (startSec * 1e6).toLong()
            val endUs = (endSec * 1e6).toLong()
            ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val m = android.media.MediaMuxer(out, kind)
            muxer = m
            val t = m.addTrack(format)
            m.start()
            val size = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
            } else {
                1 shl 16
            }
            val buf = ByteBuffer.allocate(maxOf(size, 1 shl 16))
            val info = MediaCodec.BufferInfo()
            var first = -1L
            var written = 0
            while (true) {
                val n = ex.readSampleData(buf, 0)
                if (n < 0) break
                val ts = ex.sampleTime
                if (ts > endUs) break
                // Packets before the start (from the sync point) are left
                // out; the part starts at time zero.
                if (ts >= startUs) {
                    if (first < 0) first = ts
                    val flags = if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                        MediaCodec.BUFFER_FLAG_KEY_FRAME
                    } else {
                        0
                    }
                    info.set(0, n, ts - first, flags)
                    m.writeSampleData(t, buf, info)
                    written++
                }
                ex.advance()
            }
            m.stop()
            return written > 0
        } finally {
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            ex.release()
        }
    }
}

/**
 * Decodes parts of an audio file with Android's own codecs into 16 kHz mono
 * 16-bit little-endian PCM, for on-device voice prints.
 */
object AudioDecoder {
    private const val OUT_RATE = 16000

    fun decodeRanges(path: String, ranges: List<List<Double>>): ByteArray {
        val out = ByteArrayOutputStream()
        val ex = MediaExtractor()
        ex.setDataSource(path)
        try {
            val track = (0 until ex.trackCount).firstOrNull {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("no audio track")
            ex.selectTrack(track)
            val format = ex.getTrackFormat(track)
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            try {
                for (r in ranges) {
                    decodeRange(ex, codec, (r[0] * 1e6).toLong(), (r[1] * 1e6).toLong(), out)
                }
            } finally {
                codec.stop()
                codec.release()
            }
        } finally {
            ex.release()
        }
        return out.toByteArray()
    }

    private fun decodeRange(
        ex: MediaExtractor,
        codec: MediaCodec,
        startUs: Long,
        endUs: Long,
        out: ByteArrayOutputStream,
    ) {
        ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        codec.flush()
        var rate = codec.outputFormat.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: 48000
        var channels = codec.outputFormat.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: 1
        val info = MediaCodec.BufferInfo()
        val mono = ArrayList<Float>()
        var inputDone = false
        var done = false
        var idle = 0
        while (!done && idle < 200) {
            if (!inputDone) {
                val i = codec.dequeueInputBuffer(5000)
                if (i >= 0) {
                    val buf = codec.getInputBuffer(i)!!
                    val n = ex.readSampleData(buf, 0)
                    if (n < 0 || ex.sampleTime > endUs + 500_000) {
                        codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                        ex.advance()
                    }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 5000)
            when {
                o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    rate = codec.outputFormat.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: rate
                    channels = codec.outputFormat.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: channels
                }
                o >= 0 -> {
                    idle = 0
                    val buf: ByteBuffer = codec.getOutputBuffer(o)!!
                    buf.position(info.offset)
                    buf.limit(info.offset + info.size)
                    val shorts = buf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    val frames = shorts.remaining() / channels
                    for (f in 0 until frames) {
                        val t = info.presentationTimeUs + f * 1_000_000L / rate
                        if (t < startUs || t > endUs) continue
                        var sum = 0f
                        for (c in 0 until channels) sum += shorts.get(f * channels + c)
                        mono.add(sum / channels)
                    }
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0 ||
                        info.presentationTimeUs > endUs
                    ) {
                        done = true
                    }
                }
                else -> idle++
            }
        }
        // Linear resample to 16 kHz and write as 16-bit PCM.
        val step = rate.toDouble() / OUT_RATE
        val n = (mono.size / step).toInt()
        val bytes = ByteBuffer.allocate(n * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until n) {
            val p = i * step
            val j = p.toInt()
            val a = mono[j]
            val b = if (j + 1 < mono.size) mono[j + 1] else a
            val v = (a + (b - a) * (p - j)).toInt().coerceIn(-32768, 32767)
            bytes.putShort(v.toShort())
        }
        out.write(bytes.array())
    }

    private fun MediaFormat.getIntegerOrNull(key: String): Int? =
        if (containsKey(key)) getInteger(key) else null
}
