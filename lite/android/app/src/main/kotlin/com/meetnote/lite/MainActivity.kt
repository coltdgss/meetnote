package com.meetnote.lite

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.speech.ModelDownloadListener
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * The few things Flutter plugins don't cover: free space, the phone's own
 * on-device speech recogniser, and opening a chosen AI app with a file.
 */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private var recognizer: SpeechRecognizer? = null
    private var recorder: NativeRecorder? = null
    private var recEvents: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote_lite/native")
            .setMethodCallHandler { call, result ->
                try {
                    handle(call, result)
                } catch (e: Exception) {
                    result.error("native", e.message, null)
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote_lite/recorder")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    recEvents = events
                }

                override fun onCancel(arguments: Any?) {
                    recEvents = null
                }
            })
    }

    override fun onDestroy() {
        releaseRecognizer()
        recorder?.stop()
        recorder = null
        io.shutdown()
        super.onDestroy()
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "freeBytes" -> result.success(freeBytes(call.argument<String>("path") ?: filesDir.path))
            "unmetered" -> result.success(unmetered())
            "osSpeech" -> osSpeech(result)
            "osDownload" -> osDownload(call.argument<String>("locale") ?: "", result)
            "osTranscribe" -> osTranscribe(
                call.argument<ByteArray>("pcm") ?: ByteArray(0),
                call.argument<String>("locale") ?: "",
                call.argument<List<String>>("bias") ?: emptyList(),
                result,
            )
            "openVoiceSettings" -> result.success(
                open(Intent(android.provider.Settings.ACTION_VOICE_INPUT_SETTINGS)) ||
                    open(Intent(android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS)),
            )
            "openSpeechServiceStore" -> result.success(
                open(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("market://details?id=$SPEECH_SERVICE"))) ||
                    open(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://play.google.com/store/apps/details?id=$SPEECH_SERVICE"))),
            )
            "emailReport" -> result.success(
                emailReport(
                    call.argument<String>("to") ?: "",
                    call.argument<String>("subject") ?: "",
                    call.argument<String>("body") ?: "",
                ),
            )
            "markdownPdf" -> markdownPdf(
                call.argument<String>("markdown") ?: "",
                call.argument<String>("path") ?: "",
                call.argument<Boolean>("preferJapanese") ?: false,
                result,
            )
            "deviceAudio" -> result.success(DeviceAudio.read(this))
            "recStart" -> result.success(
                recStart(
                    call.argument<String>("dir") ?: "",
                    call.argument<Int>("partIndex") ?: 0,
                    call.argument<Int>("partSeconds") ?: 300,
                    call.argument<Int>("source") ?: android.media.MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    call.argument<Boolean>("noiseSuppressor") ?: false,
                    call.argument<Boolean>("autoGain") ?: false,
                    call.argument<Boolean>("external") ?: false,
                ),
            )
            "recPause" -> { recorder?.paused = true; result.success(null) }
            "recResume" -> { recorder?.paused = false; result.success(null) }
            "recStop" -> {
                val r = recorder
                recorder = null
                if (r == null) {
                    result.success(-1.0)
                } else {
                    Thread { val sec = r.stop(); main.post { result.success(sec) } }.start()
                }
            }
            "micGranted" -> result.success(
                checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
                    android.content.pm.PackageManager.PERMISSION_GRANTED,
            )
            "osRelease" -> { releaseRecognizer(); result.success(null) }
            "aiApps" -> result.success(AI_APPS.filter { packageManager.getLaunchIntentForPackage(it) != null })
            "shareTo" -> result.success(
                shareTo(
                    call.argument<String>("package") ?: "",
                    call.argument<String>("path") ?: "",
                    call.argument<String>("text") ?: "",
                ),
            )
            else -> result.notImplemented()
        }
    }

    // ---------------- recording ----------------

    /** Starts the app's own recorder. Null if the microphone won't open. */
    private fun recStart(
        dir: String,
        partIndex: Int,
        partSeconds: Int,
        source: Int,
        noiseSuppressor: Boolean,
        autoGain: Boolean,
        external: Boolean,
    ): Map<String, Any>? {
        recorder?.stop()
        val r = NativeRecorder(
            this, File(dir), partIndex, partSeconds, source, noiseSuppressor, autoGain, external,
        ) { e -> recEvents?.success(e) }
        if (!r.start()) return null
        recorder = r
        return mapOf("source" to r.usedSource)
    }

    // ---------------- PDF ----------------

    /** Lays the report out with the phone's own text engine, off the main thread. */
    private fun markdownPdf(markdown: String, path: String, preferJapanese: Boolean, result: MethodChannel.Result) {
        if (path.isEmpty()) {
            result.success(false)
            return
        }
        Thread {
            val ok = try {
                MarkdownPdf(preferJapanese).write(markdown, File(path)) > 0
            } catch (e: Exception) {
                false
            } catch (e: OutOfMemoryError) {
                false
            }
            main.post { result.success(ok) }
        }.start()
    }

    // ---------------- storage ----------------

    private fun unmetered(): Boolean {
        val cm = getSystemService(android.net.ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun freeBytes(path: String): Long {
        var f: File? = File(path)
        while (f != null && !f.exists()) f = f.parentFile
        return StatFs((f ?: filesDir).path).availableBytes
    }

    // ---------------- on-device speech ----------------

    private fun onDeviceAvailable(): Boolean =
        Build.VERSION.SDK_INT >= 33 && SpeechRecognizer.isOnDeviceRecognitionAvailable(this)

    private fun recognizer(): SpeechRecognizer {
        recognizer?.let { return it }
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        recognizer = r
        return r
    }

    private fun releaseRecognizer() {
        recognizer?.destroy()
        recognizer = null
    }

    private fun osSpeech(result: MethodChannel.Result) {
        if (!onDeviceAvailable()) {
            result.success(mapOf("available" to false))
            return
        }
        var answered = false
        fun answer(v: Map<String, Any>) {
            if (answered) return
            answered = true
            result.success(v)
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        recognizer().checkRecognitionSupport(
            intent,
            { main.post(it) },
            object : RecognitionSupportCallback {
                override fun onSupportResult(s: RecognitionSupport) {
                    answer(
                        mapOf(
                            "available" to true,
                            "installed" to s.installedOnDeviceLanguages,
                            "supported" to s.supportedOnDeviceLanguages,
                            "pending" to s.pendingOnDeviceLanguages,
                        ),
                    )
                }

                override fun onError(error: Int) {
                    answer(mapOf("available" to true))
                }
            },
        )
        main.postDelayed({ answer(mapOf("available" to true)) }, 8000)
    }

    /**
     * Asks the system to download its own on-device model for [locale]; the
     * phone may show its own prompt. Answers true once the system has taken
     * the request (Android 14+ reports it; Android 13 gives no feedback).
     */
    private fun osDownload(locale: String, result: MethodChannel.Result) {
        if (!onDeviceAvailable() || locale.isEmpty()) {
            result.success(false)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
        if (Build.VERSION.SDK_INT < 34) {
            recognizer().triggerModelDownload(intent)
            result.success(true)
            return
        }
        var answered = false
        fun answer(ok: Boolean) {
            if (answered) return
            answered = true
            result.success(ok)
        }
        recognizer().triggerModelDownload(
            intent,
            { main.post(it) },
            object : ModelDownloadListener {
                override fun onProgress(completedPercent: Int) = answer(true)
                override fun onSuccess() = answer(true)
                override fun onScheduled() = answer(true)
                override fun onError(error: Int) = answer(false)
            },
        )
        main.postDelayed({ answer(true) }, 4000)
    }

    /**
     * Feeds one piece of 16 kHz mono PCM16 to the on-device recogniser
     * through a pipe and returns its text ("" when it heard no words).
     */
    /**
     * Opens the user's own mail app with a new message filled in. Nothing is
     * sent here: the user reads it there and presses Send themselves. False
     * when the phone has no mail app.
     */
    private fun emailReport(to: String, subject: String, body: String): Boolean {
        if (to.isEmpty()) return false
        val uri = android.net.Uri.parse(
            "mailto:" + android.net.Uri.encode(to) +
                "?subject=" + android.net.Uri.encode(subject) +
                "&body=" + android.net.Uri.encode(body),
        )
        val intent = Intent(Intent.ACTION_SENDTO, uri)
            .putExtra(Intent.EXTRA_EMAIL, arrayOf(to))
            .putExtra(Intent.EXTRA_SUBJECT, subject)
            .putExtra(Intent.EXTRA_TEXT, body)
        return open(intent)
    }

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }

    private fun osTranscribe(pcm: ByteArray, locale: String, bias: List<String>, result: MethodChannel.Result) {
        if (!onDeviceAvailable()) {
            result.error("unavailable", "Điện thoại không có bộ chép lời trên máy.", null)
            return
        }
        val pipe = ParcelFileDescriptor.createPipe()
        val session = Session(result, pipe[0])
        val r = recognizer()
        r.setRecognitionListener(session)

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pipe[0])
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
            .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
        if (bias.isNotEmpty() && Build.VERSION.SDK_INT >= 33) {
            // A hint only: each phone's recogniser decides whether to use it.
            intent.putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(bias))
        }
        r.startListening(intent)

        // Write the audio on a background thread; closing the pipe ends the session.
        val write = pipe[1]
        io.execute {
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(write).use { it.write(pcm) }
            } catch (_: IOException) {
            }
        }
        // Generous limit: the audio's length plus a minute.
        main.postDelayed(session.timeout, pcm.size / 32L + 60_000L)
    }

    /** One recognition: collects segment texts and answers Dart once. */
    private inner class Session(
        private val result: MethodChannel.Result,
        private val read: ParcelFileDescriptor,
    ) : RecognitionListener {
        private val parts = mutableListOf<String>()
        private var done = false
        val timeout = Runnable {
            // The recogniser went quiet; keep what it gave and start fresh next time.
            if (!done) {
                end()
                releaseRecognizer()
                result.success(text())
            }
        }

        private fun text() = parts.joinToString(" ").trim()

        private fun end() {
            done = true
            main.removeCallbacks(timeout)
            try { read.close() } catch (_: IOException) {}
        }

        private fun complete() {
            if (done) return
            end()
            result.success(text())
        }

        private fun add(b: Bundle?) {
            val t = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()
            if (!t.isNullOrEmpty()) parts.add(t)
        }

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onPartialResults(partialResults: Bundle?) {}
        override fun onEvent(eventType: Int, params: Bundle?) {}

        override fun onError(error: Int) {
            if (done) return
            if (error == SpeechRecognizer.ERROR_NO_MATCH ||
                error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
            ) {
                complete()
                return
            }
            end()
            releaseRecognizer()
            result.error("speech", "Lỗi bộ chép lời của điện thoại ($error).", null)
        }

        override fun onResults(results: Bundle?) {
            add(results)
            complete()
        }

        override fun onSegmentResults(segmentResults: Bundle) = add(segmentResults)

        override fun onEndOfSegmentedSession() = complete()
    }

    // ---------------- sharing ----------------

    private fun shareTo(pkg: String, path: String, text: String): Boolean {
        if (pkg !in AI_APPS) return false
        val file = File(path)
        if (!file.exists()) return false
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TEXT, text)
            clipData = ClipData.newUri(contentResolver, file.name, uri)
            setPackage(pkg)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    companion object {
        const val SPEECH_SERVICE = "com.google.android.tts"
        val AI_APPS = listOf(
            "com.openai.chatgpt",
            "com.google.android.apps.bard",
            "com.anthropic.claude",
        )
    }
}
