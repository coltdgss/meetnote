package com.meetnote.meetnote

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

/**
 * Records what other apps play (online classes, videos, browsers) through
 * Android's playback capture, as 16 kHz mono 16-bit PCM. Android 10+ only.
 *
 * Android does not let other apps capture call audio (Zoom, Teams, Meet in a
 * call use the "voice communication" stream), and apps can opt out, so this
 * mainly catches media sound. Calls still reach the microphone on speaker.
 */
@TargetApi(Build.VERSION_CODES.Q)
class SystemAudioService : Service() {
    private var projection: MediaProjection? = null
    private var record: AudioRecord? = null
    @Volatile private var running = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val code = intent?.getIntExtra(EXTRA_CODE, Activity.RESULT_CANCELED)
            ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra(EXTRA_DATA)
        // Android 14 requires the media projection service to be in the
        // foreground before the projection is taken.
        startInForeground()
        try {
            begin(code, data!!)
        } catch (e: Exception) {
            SystemAudio.reportStarted(e.toString())
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun startInForeground() {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                channelName ?: "System audio",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
        val n = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(applicationInfo.loadLabel(packageManager))
            .setContentText(text ?: "Recording device sound")
            .setOngoing(true)
            .build()
        startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
    }

    private fun begin(code: Int, data: Intent) {
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val p = mpm.getMediaProjection(code, data)
            ?: throw IllegalStateException("no media projection")
        p.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopSelf()
            }
        }, Handler(Looper.getMainLooper()))
        projection = p
        capture(p, CAPTURE_TRIES)
    }

    /**
     * Opens the capture. Android can refuse it for a moment right after the
     * user said yes, above all while the microphone is already recording, so
     * it is tried again a few times before giving up.
     */
    private fun capture(p: MediaProjection, tries: Int) {
        if (projection !== p) return // Stopped while waiting.
        try {
            open(p)
            SystemAudio.reportStarted(null)
        } catch (e: Exception) {
            Log.w("MeetNote", "device sound not opened, ${tries - 1} tries left", e)
            if (tries > 1) {
                Handler(Looper.getMainLooper()).postDelayed({ capture(p, tries - 1) }, RETRY_MS)
            } else {
                SystemAudio.reportStarted(e.toString())
                stopSelf()
            }
        }
    }

    @SuppressLint("MissingPermission") // RECORD_AUDIO is asked before recording.
    private fun open(p: MediaProjection) {
        val config = AudioPlaybackCaptureConfiguration.Builder(p)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(RATE)
            .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
            .build()
        val min = AudioRecord.getMinBufferSize(
            RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        val r = AudioRecord.Builder()
            .setAudioFormat(format)
            .setBufferSizeInBytes(maxOf(min, RATE * 2 / 2) * 2)
            .setAudioPlaybackCaptureConfig(config)
            .build()
        if (r.state != AudioRecord.STATE_INITIALIZED) {
            r.release()
            throw IllegalStateException("playback capture not available")
        }
        record = r
        r.startRecording()
        running = true
        SystemAudio.capturing = true
        thread(name = "system-audio") {
            val buf = ByteArray(RATE * 2 / 10) // 100 ms
            while (running) {
                val n = r.read(buf, 0, buf.size)
                if (n > 0) SystemAudio.append(buf, n)
                if (n < 0) break
            }
        }
    }

    override fun onDestroy() {
        running = false
        SystemAudio.capturing = false
        record?.let {
            try {
                it.stop()
            } catch (_: Exception) {
            }
            it.release()
        }
        record = null
        projection?.stop()
        projection = null
        SystemAudio.reportStarted("stopped")
        super.onDestroy()
    }

    companion object {
        const val EXTRA_CODE = "code"
        const val EXTRA_DATA = "data"
        const val RATE = 16000
        private const val CAPTURE_TRIES = 8
        private const val RETRY_MS = 400L
        private const val CHANNEL = "system_audio"
        private const val NOTIFICATION_ID = 702

        /** Texts of the notification, in the language of the app. */
        var channelName: String? = null
        var text: String? = null
    }
}

/** Shared between the activity's channel and the capture service. */
object SystemAudio {
    private const val MAX = 16000 * 2 * 30 // 30 s if nobody reads
    private val buffer = ByteArrayOutputStream()
    private val main = Handler(Looper.getMainLooper())

    /** Whether device sound is being captured; Android can end it by itself. */
    @Volatile var capturing = false

    /** Called once when capture starts (null) or fails (the reason). */
    @Volatile var onStarted: ((String?) -> Unit)? = null

    fun reportStarted(error: String?) {
        val cb = onStarted ?: return
        onStarted = null
        main.post { cb(error) }
    }

    @Synchronized fun append(bytes: ByteArray, n: Int) {
        buffer.write(bytes, 0, n)
        if (buffer.size() > MAX) {
            val all = buffer.toByteArray()
            buffer.reset()
            buffer.write(all, all.size - MAX, MAX)
        }
    }

    @Synchronized fun drain(): ByteArray {
        val out = buffer.toByteArray()
        buffer.reset()
        return out
    }

    @Synchronized fun clear() = buffer.reset()

    fun supported() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    @TargetApi(Build.VERSION_CODES.Q)
    fun consentIntent(activity: Activity): Intent {
        val mpm = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        // Android 14+: offer only "entire screen", since sharing one app
        // window does not carry other apps' sound.
        return if (Build.VERSION.SDK_INT >= 34) {
            mpm.createScreenCaptureIntent(
                android.media.projection.MediaProjectionConfig.createConfigForDefaultDisplay(),
            )
        } else {
            mpm.createScreenCaptureIntent()
        }
    }
}
