package com.meetnote.lite

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AudioEffect
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import java.io.File
import java.io.RandomAccessFile
import kotlin.math.sqrt

/** What this phone's microphones and chips can do, for picking how to record. */
object DeviceAudio {
    fun read(ctx: Context): Map<String, Any> {
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val act = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo().also { act.getMemoryInfo(it) }
        // Built-in microphones; -1 where the phone doesn't say (before Android 9).
        var mics = -1
        if (Build.VERSION.SDK_INT >= 28) {
            mics = try {
                am.microphones.count { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC }
            } catch (e: Exception) {
                -1
            }
        }
        return mapOf(
            "sdk" to Build.VERSION.SDK_INT,
            "unprocessed" to (am.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"),
            "noiseSuppressor" to safe { NoiseSuppressor.isAvailable() },
            "autoGain" to safe { AutomaticGainControl.isAvailable() },
            "echoCanceler" to safe { AcousticEchoCanceler.isAvailable() },
            "builtinMics" to mics,
            "hasMic" to ctx.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
            "cores" to Runtime.getRuntime().availableProcessors(),
            "ramMb" to (mem.totalMem / (1024 * 1024)).toInt(),
            "lowRam" to act.isLowRamDevice,
            "abi64" to Build.SUPPORTED_64_BIT_ABIS.isNotEmpty(),
        )
    }

    private fun safe(f: () -> Boolean) = try { f() } catch (e: Throwable) { false }
}

/**
 * Records 16 kHz mono 16-bit PCM straight to numbered .wav parts on its own
 * high-priority audio thread. The Flutter screen is not in the path of the
 * sound, so a busy or frozen screen, or transcription running beside it,
 * can't drop audio. The screen gets the level about ten times a second.
 *
 * Watches itself: a read that comes back late (the phone held the thread up)
 * or a microphone that stops answering is reported as a gap, and a
 * microphone that dies is reopened.
 */
class NativeRecorder(
    private val ctx: Context,
    private val dir: File,
    private var partIndex: Int,
    private val partSeconds: Int,
    private val source: Int,
    private val noiseSuppressor: Boolean,
    private val autoGain: Boolean,
    private val external: Boolean,
    private val onEvent: (Map<String, Any?>) -> Unit,
) {
    @Volatile private var running = false
    @Volatile var paused = false
    private var thread: Thread? = null
    private val main = Handler(Looper.getMainLooper())

    private var rec: AudioRecord? = null
    private val effects = ArrayList<AudioEffect>()
    private var part: RandomAccessFile? = null
    private var partFile: File? = null
    private var partBytes = 0L
    private var doneBytes = 0L

    /** The source the phone accepted (it may fall back from the one asked). */
    var usedSource = source
        private set

    fun start(): Boolean {
        if (!open()) return false
        openPart()
        running = true
        thread = Thread({ loop() }, "meetnote-rec").also { it.start() }
        return true
    }

    /** Stops, closes the last part and returns the seconds written in total. */
    fun stop(): Double {
        running = false
        thread?.join(3000)
        thread = null
        close()
        closePart()
        return doneBytes / BYTES_PER_SEC.toDouble()
    }

    @SuppressLint("MissingPermission")
    private fun open(): Boolean {
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (min <= 0) return false
        // A second of room, so a short hold-up of this thread loses nothing.
        val size = maxOf(min * 4, BYTES_PER_SEC)
        // The source asked for first, then plainer ones every phone has.
        val sources = linkedSetOf(source, MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC)
        for (s in sources) {
            val r = try {
                AudioRecord(s, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, size)
            } catch (e: Exception) {
                null
            }
            if (r == null || r.state != AudioRecord.STATE_INITIALIZED) {
                r?.release()
                continue
            }
            if (external) externalMic()?.let { r.setPreferredDevice(it) }
            try {
                r.startRecording()
            } catch (e: Exception) {
                r.release()
                continue
            }
            if (r.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                r.release()
                continue
            }
            rec = r
            usedSource = s
            addEffects(r.audioSessionId)
            return true
        }
        return false
    }

    private fun addEffects(session: Int) {
        fun add(make: () -> AudioEffect?) {
            try {
                make()?.let {
                    it.setEnabled(true)
                    effects.add(it)
                }
            } catch (e: Throwable) {
            }
        }
        if (noiseSuppressor && NoiseSuppressor.isAvailable()) add { NoiseSuppressor.create(session) }
        if (autoGain && AutomaticGainControl.isAvailable()) add { AutomaticGainControl.create(session) }
    }

    private fun close() {
        for (e in effects) try { e.release() } catch (_: Throwable) {}
        effects.clear()
        rec?.let {
            try { it.stop() } catch (_: Exception) {}
            it.release()
        }
        rec = null
    }

    /** A wired, USB or line-in microphone, if one is plugged in. */
    private fun externalMic(): AudioDeviceInfo? {
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val order = intArrayOf(
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
        )
        val inputs = am.getDevices(AudioManager.GET_DEVICES_INPUTS)
        for (t in order) inputs.firstOrNull { it.type == t }?.let { return it }
        return null
    }

    private fun loop() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        val frame = ShortArray(RATE / 10) // 100 ms
        val bytes = ByteArray(frame.size * 2)
        var lastRead = SystemClock.elapsedRealtime()
        var lastHeader = lastRead
        var lastLevel = 0L
        var sum = 0.0
        var clipped = 0
        var count = 0
        var failures = 0
        while (running) {
            val r = rec ?: break
            if (paused) {
                // The microphone is let go while paused, not just ignored.
                if (r.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                    try { r.stop() } catch (_: Exception) {}
                }
                SystemClock.sleep(50)
                lastRead = SystemClock.elapsedRealtime()
                continue
            }
            if (r.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                try { r.startRecording() } catch (_: Exception) {}
                lastRead = SystemClock.elapsedRealtime()
            }
            val n = r.read(frame, 0, frame.size)
            val now = SystemClock.elapsedRealtime()
            if (n < 0) {
                // The microphone went away (dead object, another app took it):
                // reopen it, and say so.
                failures++
                send(mapOf("type" to "gap", "seconds" to (now - lastRead) / 1000.0, "kind" to "restart"))
                close()
                if (failures > 5 || !open()) {
                    send(mapOf("type" to "error", "kind" to "mic"))
                    break
                }
                lastRead = SystemClock.elapsedRealtime()
                continue
            }
            failures = 0
            // 100 ms of sound should take about 100 ms; much longer means this
            // thread was held up or the microphone stalled.
            val waited = now - lastRead
            lastRead = now
            if (waited > STALL_MS) {
                send(mapOf("type" to "gap", "seconds" to waited / 1000.0, "kind" to "stall"))
            }
            if (n == 0) continue
            for (i in 0 until n) {
                val v = frame[i].toInt()
                bytes[i * 2] = (v and 0xff).toByte()
                bytes[i * 2 + 1] = ((v shr 8) and 0xff).toByte()
                val f = v / 32768.0
                sum += f * f
                if (v >= 32440 || v <= -32440) clipped++
            }
            count += n
            try {
                part!!.write(bytes, 0, n * 2)
            } catch (e: Exception) {
                send(mapOf("type" to "error", "kind" to "write"))
                break
            }
            partBytes += n * 2
            if (now - lastHeader > 2000) {
                // Sizes in the header kept current, so a part cut off by a
                // crash still opens.
                writeHeader()
                lastHeader = now
            }
            if (partBytes >= partSeconds.toLong() * BYTES_PER_SEC) {
                closePart()
                openPart()
            }
            if (now - lastLevel >= 100 && count > 0) {
                send(
                    mapOf(
                        "type" to "level",
                        "rms" to sqrt(sum / count),
                        "clipped" to clipped.toDouble() / count,
                        "seconds" to count / RATE.toDouble(),
                        "elapsed" to (doneBytes + partBytes) / BYTES_PER_SEC.toDouble(),
                    ),
                )
                sum = 0.0
                clipped = 0
                count = 0
                lastLevel = now
            }
        }
        running = false
    }

    private fun send(event: Map<String, Any?>) = main.post { onEvent(event) }

    private fun openPart() {
        partIndex++
        dir.mkdirs()
        val f = File(dir, String.format(java.util.Locale.US, "part-%03d.wav", partIndex))
        val raf = RandomAccessFile(f, "rw")
        raf.setLength(0)
        raf.write(ByteArray(44))
        part = raf
        partFile = f
        partBytes = 0
        writeHeader()
    }

    private fun closePart() {
        val raf = part ?: return
        try {
            writeHeader()
            raf.close()
        } catch (_: Exception) {}
        doneBytes += partBytes
        if (partBytes == 0L) partFile?.delete()
        part = null
        partFile = null
        partBytes = 0
    }

    private fun writeHeader() {
        val raf = part ?: return
        val h = java.nio.ByteBuffer.allocate(44).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray()).putInt((36 + partBytes).toInt()).put("WAVE".toByteArray())
        h.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(RATE).putInt(BYTES_PER_SEC).putShort(2).putShort(16)
        h.put("data".toByteArray()).putInt(partBytes.toInt())
        val pos = raf.filePointer
        raf.seek(0)
        raf.write(h.array())
        raf.seek(pos)
    }

    companion object {
        const val RATE = 16000
        const val BYTES_PER_SEC = RATE * 2
        const val STALL_MS = 1000L
    }
}
