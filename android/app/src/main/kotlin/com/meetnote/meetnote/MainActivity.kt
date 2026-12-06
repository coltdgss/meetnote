package com.meetnote.meetnote

import android.content.Intent
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/audio")
            .setMethodCallHandler { call, result ->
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/mic")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(micStatus())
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
