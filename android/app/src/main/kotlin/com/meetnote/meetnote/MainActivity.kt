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
import android.provider.CalendarContract.Attendees as CalAttendees
import android.provider.CalendarContract.Instances as CalInstances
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

    /** Waits for the answer to the calendar permission request. */
    private var calendarResult: MethodChannel.Result? = null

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

    /** What the notification asked for: null to open, "share" to share. */
    private var launchAction: String? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        launchMeeting = intent?.getStringExtra(EXTRA_MEETING)
        launchAction = intent?.getStringExtra(EXTRA_ACTION)
        if (launchAction?.startsWith("prep") == true) {
            // Opened from Recents, Android hands over the old intent again:
            // that must not start another recording.
            val again = savedInstanceState != null ||
                intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
            if (again) launchMeeting = null
            else launchMeeting?.let { MeetingAlarms.opened(this, it) }
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val id = intent.getStringExtra(EXTRA_MEETING) ?: return
        if (intent.getStringExtra(EXTRA_ACTION)?.startsWith("prep") == true) {
            MeetingAlarms.opened(this, id)
        }
        notifyChannel?.invokeMethod(
            "open",
            mapOf("id" to id, "action" to intent.getStringExtra(EXTRA_ACTION)),
        )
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
                                call.argument<String>("shareLabel"),
                                call.argument<String>("channel"),
                            )
                            result.success(true)
                        }
                        "nameChannel" -> {
                            nameChannel(
                                call.argument<String>("id")!!,
                                call.argument<String>("name")!!,
                                call.argument<String>("about")!!,
                            )
                            result.success(null)
                        }
                        "launchMeeting" -> {
                            val id = launchMeeting
                            result.success(
                                if (id == null) null
                                else mapOf("id" to id, "action" to launchAction),
                            )
                            launchMeeting = null
                            launchAction = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        // The engine kept running while the app was closed: it will not ask
        // for the meeting to open, so tell it now.
        val pending = launchMeeting
        if (pending != null && flutterEngine.dartExecutor.isExecutingDart) {
            notifyChannel?.invokeMethod(
                "open",
                mapOf("id" to pending, "action" to launchAction),
            )
            launchMeeting = null
            launchAction = null
        }
        Translate(flutterEngine.dartExecutor.binaryMessenger)
        PlayUpdate(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        AppCheck(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/reminders")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sent" -> result.success(Reminders.sent(applicationContext))
                    "plan" -> {
                        Reminders.plan(
                            applicationContext,
                            call.argument<String>("channel")!!,
                            call.argument<List<Map<String, Any>>>("items")!!,
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/alarms")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "plan" -> {
                        MeetingAlarms.plan(
                            applicationContext,
                            call.argument<String>("channel")!!,
                            call.argument<List<String>>("live")!!,
                            call.argument<List<Map<String, Any>>>("items")!!,
                        )
                        result.success(null)
                    }
                    "exact" -> result.success(MeetingAlarms.exact(this))
                    "askExact" -> {
                        try {
                            MeetingAlarms.askExact(this)
                            result.success(null)
                        } catch (e: android.content.ActivityNotFoundException) {
                            result.error("settings", e.toString(), null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/audio")
            .setMethodCallHandler { call, result ->
                if (call.method == "compress") {
                    val path = call.argument<String>("path")!!
                    val outBase = call.argument<String>("outBase")!!
                    thread {
                        val ext = try {
                            WavCompressor.compress(path, outBase)
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread { result.success(ext) }
                    }
                    return@setMethodCallHandler
                }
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
                    "start" -> {
                        SystemAudioService.channelName = call.argument<String>("channel")
                        SystemAudioService.text = call.argument<String>("text")
                        startSystemAudio(result)
                    }
                    "read" -> result.success(SystemAudio.drain())
                    "capturing" -> result.success(SystemAudio.capturing)
                    "stop" -> {
                        stopService(Intent(this, SystemAudioService::class.java))
                        SystemAudio.clear()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/calendar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasCalendarPermission())
                    "requestPermission" -> {
                        if (hasCalendarPermission()) {
                            result.success(true)
                        } else {
                            calendarResult?.success(false)
                            calendarResult = result
                            requestPermissions(
                                arrayOf(android.Manifest.permission.READ_CALENDAR),
                                CALENDAR_REQUEST,
                            )
                        }
                    }
                    "events" -> {
                        if (!hasCalendarPermission()) {
                            result.error("permission", "READ_CALENDAR", null)
                        } else {
                            val from = (call.argument<Number>("from") ?: 0).toLong()
                            val to = (call.argument<Number>("to") ?: 0).toLong()
                            thread {
                                try {
                                    val list = calendarEvents(from, to)
                                    runOnUiThread { result.success(list) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("calendar", e.toString(), null) }
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/files")
            .setMethodCallHandler { call, result ->
                if (call.method == "sendEmail") {
                    result.success(
                        try {
                            sendEmail(
                                call.argument<List<String>>("to") ?: emptyList(),
                                call.argument<String>("subject") ?: "",
                                call.argument<String>("text") ?: "",
                                call.argument<String>("path"),
                                call.argument<String>("mime") ?: "application/pdf",
                            )
                        } catch (e: Exception) {
                            false
                        },
                    )
                    return@setMethodCallHandler
                }
                if (call.method == "aiApps") {
                    result.success(aiApps())
                    return@setMethodCallHandler
                }
                if (call.method == "shareWithAiPrompt") {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    val subject = call.argument<String>("subject") ?: ""
                    val text = call.argument<String>("text")
                    val aiPrompt = call.argument<String>("aiPrompt") ?: ""
                    val app = call.argument<String>("app")
                    val toast = call.argument<String>("toast")
                    // Recordings can be large: copy them off the UI thread.
                    thread {
                        val intent = try {
                            aiShareIntent(paths, subject, text, aiPrompt, app)
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread {
                            result.success(
                                try {
                                    val opened = intent?.let { startActivity(it) } != null
                                    // A system toast stays readable over the
                                    // app that opened.
                                    if (opened && !toast.isNullOrBlank()) {
                                        android.widget.Toast.makeText(
                                            this,
                                            toast,
                                            android.widget.Toast.LENGTH_LONG,
                                        ).show()
                                    }
                                    opened
                                } catch (e: Exception) {
                                    false
                                },
                            )
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "saveDownload") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")!!
                val bytes = call.argument<ByteArray>("bytes")!!
                result.success(
                    try {
                        saveDownload(name, bytes)
                    } catch (e: Exception) {
                        null
                    },
                )
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "meetnote/mic")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(micStatus())
                    "recordingFrom" -> result.success(recordingFrom())
                    // "Record during calls" helper (accessibility service).
                    "callHelper" -> result.success(CallHelperService.isEnabled(this))
                    "openCallHelper" -> {
                        val me = android.content.ComponentName(this, CallHelperService::class.java)
                            .flattenToString()
                        val i = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            // Highlights MeetNote in the list where supported.
                            .putExtra(":settings:fragment_args_key", me)
                            .putExtra(
                                ":settings:show_fragment_args",
                                android.os.Bundle().apply {
                                    putString(":settings:fragment_args_key", me)
                                },
                            )
                        result.success(
                            try {
                                startActivity(i)
                                true
                            } catch (e: Exception) {
                                false
                            },
                        )
                    }
                    // Space left where meetings are stored, in bytes.
                    "freeBytes" -> result.success(
                        try { android.os.StatFs(filesDir.path).availableBytes } catch (e: Exception) { null },
                    )
                    "openStorage" -> {
                        val ok = try {
                            startActivity(
                                Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                            true
                        } catch (e: Exception) {
                            false
                        }
                        result.success(ok)
                    }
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

    /** Renames a notification channel that exists; its other settings stay. */
    private fun nameChannel(id: String, name: String, about: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java)
        val channel = nm.getNotificationChannel(id) ?: return
        channel.name = name
        channel.description = about
        nm.createNotificationChannel(channel)
    }

    /**
     * A notification that a meeting finished processing or failed. Tapping it
     * opens the app on that meeting. Separate from the ongoing service
     * notification, which goes away when processing ends.
     */
    private fun showResult(
        id: Int,
        title: String,
        text: String,
        meetingId: String?,
        shareLabel: String?,
        channel: String?,
    ) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(
                    "results",
                    channel ?: "Meeting results",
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
        if (meetingId != null && shareLabel != null) {
            // "Share": opens the meeting and the share sheet in one tap.
            val share = Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra(EXTRA_MEETING, meetingId)
                .putExtra(EXTRA_ACTION, "share")
            val sharePi = PendingIntent.getActivity(
                this,
                id + 100000,
                share,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(
                Notification.Action.Builder(
                    android.graphics.drawable.Icon.createWithResource(this, applicationInfo.icon),
                    shareLabel,
                    sharePi,
                ).build(),
            )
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
        /** AI chat apps that get the report prompt with a shared file. */
        private const val GOOGLE_APP = "com.google.android.googlequicksearchbox"
        private val AI_APPS = listOf(
            "com.anthropic.claude",
            "com.openai.chatgpt",
            // Gemini, and the Google app that receives shares for it.
            "com.google.android.apps.bard",
            GOOGLE_APP,
            "com.microsoft.copilot",
            "ai.perplexity.app.android",
            "com.deepseek.chat",
            "ai.x.grok",
        )

        const val EXTRA_MEETING = "meetingId"
        private const val ENGINE_ID = "meetnote"

        const val EXTRA_ACTION = "meetnoteAction"
        private const val REQ_SYSTEM_AUDIO = 7301
        private const val CALENDAR_REQUEST = 7302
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
    /**
     * Writes a file to Download/MeetNote, where the user finds it in the
     * Files app (Android 10+ needs no permission for this). Returns the
     * folder path shown to the user, or null on older Android.
     */
    private fun saveDownload(name: String, bytes: ByteArray): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val values = android.content.ContentValues().apply {
            put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(android.provider.MediaStore.MediaColumns.MIME_TYPE, "text/plain")
            put(
                android.provider.MediaStore.MediaColumns.RELATIVE_PATH,
                android.os.Environment.DIRECTORY_DOWNLOADS + "/MeetNote",
            )
        }
        val uri = contentResolver.insert(
            android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            values,
        ) ?: return null
        contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return null
        return "Download/MeetNote/$name"
    }

    /**
     * The microphone in use now, named as the recording plugin does; null
     * when nothing records or apps record from different ones.
     */
    private fun recordingFrom(): Map<String, Any>? {
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        val mics = am.activeRecordingConfigurations
            .mapNotNull { it.audioDevice }
            // Device sound being captured is no microphone.
            .filter { it.type != android.media.AudioDeviceInfo.TYPE_REMOTE_SUBMIX }
            .distinctBy { it.id }
        val mic = mics.singleOrNull() ?: return null
        val type = when (mic.type) {
            android.media.AudioDeviceInfo.TYPE_BUILTIN_MIC -> "builtIn"
            android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET -> "wiredHeadset"
            android.media.AudioDeviceInfo.TYPE_LINE_ANALOG,
            android.media.AudioDeviceInfo.TYPE_LINE_DIGITAL,
            android.media.AudioDeviceInfo.TYPE_AUX_LINE -> "lineIn"
            android.media.AudioDeviceInfo.TYPE_USB_DEVICE,
            android.media.AudioDeviceInfo.TYPE_USB_ACCESSORY,
            android.media.AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
            android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetoothSco"
            android.media.AudioDeviceInfo.TYPE_BLE_HEADSET -> "bluetoothLe"
            else -> return null
        }
        return mapOf("label" to mic.productName.toString(), "type" to type)
    }

    private fun micStatus(): Map<String, Any> {
        val am = getSystemService(AUDIO_SERVICE) as AudioManager
        val inCall = am.mode == AudioManager.MODE_IN_CALL ||
            am.mode == AudioManager.MODE_IN_COMMUNICATION ||
            am.mode == AudioManager.MODE_RINGTONE
        val silenced = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            am.activeRecordingConfigurations.any { it.isClientSilenced }
        // Whether the call plays on the loudspeaker, so the microphone also
        // hears the other side.
        val speaker = if (Build.VERSION.SDK_INT >= 31) {
            am.communicationDevice?.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        } else {
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn
        }
        return mapOf(
            "inCall" to inCall,
            "silenced" to silenced,
            "speaker" to speaker,
            "callHelper" to CallHelperService.isEnabled(this),
        )
    }

    /**
     * Opens a mail app with the minutes: recipients, subject, body and the
     * file attached. The file is copied where share_plus's file provider
     * serves it, so the mail app may read it. Only mail apps are offered.
     */
    private fun sendEmail(
        to: List<String>,
        subject: String,
        text: String,
        path: String?,
        mime: String,
    ): Boolean {
        val intent = Intent(Intent.ACTION_SEND).apply {
            putExtra(Intent.EXTRA_EMAIL, to.toTypedArray())
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, text)
            selector = Intent(Intent.ACTION_SENDTO).setData(Uri.parse("mailto:"))
        }
        if (path != null) {
            val src = java.io.File(path)
            val dir = java.io.File(cacheDir, "share_plus").apply { mkdirs() }
            val copy = java.io.File(dir, src.name)
            src.copyTo(copy, overwrite = true)
            val uri = androidx.core.content.FileProvider.getUriForFile(
                this,
                "$packageName.flutter.share_provider",
                copy,
            )
            intent.type = mime
            intent.putExtra(Intent.EXTRA_STREAM, uri)
            intent.clipData = android.content.ClipData.newRawUri(src.name, uri)
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } else {
            intent.type = "text/plain"
        }
        return try {
            startActivity(Intent.createChooser(intent, null))
            true
        } catch (e: android.content.ActivityNotFoundException) {
            false
        }
    }

    /**
     * A share sheet for [paths] where AI apps receive [aiPrompt] as the
     * message text and every other app receives [text]. The files are
     * copied where share_plus's file provider serves them. With [app] (an id
     * from [aiApps]) the intent opens that AI app directly.
     */
    private fun aiShareIntent(
        paths: List<String>,
        subject: String,
        text: String?,
        aiPrompt: String,
        app: String? = null,
    ): Intent {
        require(paths.isNotEmpty())
        val dir = java.io.File(cacheDir, "share_plus")
        // Files shared last time are no longer needed (share_plus does the same).
        dir.deleteRecursively()
        dir.mkdirs()
        val uris = ArrayList<Uri>()
        val types = LinkedHashSet<String>()
        for (path in paths) {
            val src = java.io.File(path)
            val copy = java.io.File(dir, src.name)
            src.copyTo(copy, overwrite = true)
            uris.add(
                androidx.core.content.FileProvider.getUriForFile(
                    this,
                    "$packageName.flutter.share_provider",
                    copy,
                ),
            )
            types.add(
                android.webkit.MimeTypeMap.getSingleton()
                    .getMimeTypeFromExtension(src.extension.lowercase()) ?: "*/*",
            )
        }
        val intent = Intent(
            if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE,
        ).apply {
            type = types.singleOrNull() ?: "*/*"
            if (uris.size == 1) {
                putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            putExtra(Intent.EXTRA_SUBJECT, subject)
            if (!text.isNullOrBlank()) putExtra(Intent.EXTRA_TEXT, text)
            clipData = android.content.ClipData.newRawUri(subject, uris[0]).apply {
                for (u in uris.drop(1)) addItem(android.content.ClipData.Item(u))
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val target = app?.let { android.content.ComponentName.unflattenFromString(it) }
        if (target != null) {
            return intent.setComponent(target).putExtra(Intent.EXTRA_TEXT, aiPrompt)
        }
        val perApp = android.os.Bundle()
        for (app in AI_APPS) {
            perApp.putBundle(
                app,
                android.os.Bundle().apply { putString(Intent.EXTRA_TEXT, aiPrompt) },
            )
        }
        return Intent.createChooser(intent, null)
            .putExtra(Intent.EXTRA_REPLACEMENT_EXTRAS, perApp)
    }

    /**
     * The AI apps on this phone that take a shared text file, each with the
     * screen that receives it. The manifest lists them under <queries>.
     */
    private fun aiApps(): List<Map<String, String>> = AI_APPS.mapNotNull { app ->
        val takes = packageManager.queryIntentActivities(
            Intent(Intent.ACTION_SEND).setType("text/plain").setPackage(app),
            0,
        )
        // The Google app also takes shares for search: only Gemini counts.
        val hit = if (app == GOOGLE_APP) {
            takes.firstOrNull { "gemini" in it.loadLabel(packageManager).toString().lowercase() }
        } else {
            takes.firstOrNull()
        } ?: return@mapNotNull null
        val name = if (app == GOOGLE_APP) {
            "Gemini"
        } else {
            hit.activityInfo.applicationInfo.loadLabel(packageManager).toString()
        }
        mapOf(
            "id" to android.content.ComponentName(app, hit.activityInfo.name).flattenToString(),
            "name" to name,
        )
    }.distinctBy { it["name"] }

    private fun hasCalendarPermission(): Boolean =
        Build.VERSION.SDK_INT < 23 ||
            checkSelfPermission(android.Manifest.permission.READ_CALENDAR) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CALENDAR_REQUEST) {
            calendarResult?.success(
                grantResults.isNotEmpty() &&
                    grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED,
            )
            calendarResult = null
        }
    }

    /**
     * Events of every calendar on the phone between [from] and [to]
     * (milliseconds), repeats expanded, each with its invited people.
     */
    private fun calendarEvents(from: Long, to: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val cursor = CalInstances.query(
            contentResolver,
            arrayOf(CalInstances.EVENT_ID, CalInstances.TITLE, CalInstances.BEGIN, CalInstances.END, CalInstances.ALL_DAY, CalInstances.EVENT_LOCATION, CalInstances.STATUS),
            from,
            to,
        ) ?: return out
        cursor.use { c ->
            while (c.moveToNext()) {
                if (!c.isNull(6) && c.getInt(6) == android.provider.CalendarContract.Events.STATUS_CANCELED) continue
                val id = c.getLong(0)
                out.add(
                    mapOf(
                        "title" to (c.getString(1) ?: ""),
                        "start" to c.getLong(2),
                        "end" to c.getLong(3),
                        "allDay" to (c.getInt(4) == 1),
                        "location" to (c.getString(5) ?: ""),
                        "attendees" to attendees(id),
                    ),
                )
                if (out.size >= 200) break
            }
        }
        return out
    }

    private fun attendees(eventId: Long): List<Map<String, String>> {
        val out = mutableListOf<Map<String, String>>()
        val cursor = CalAttendees.query(
            contentResolver,
            eventId,
            arrayOf(CalAttendees.ATTENDEE_NAME, CalAttendees.ATTENDEE_EMAIL, CalAttendees.ATTENDEE_TYPE),
        ) ?: return out
        cursor.use { c ->
            while (c.moveToNext()) {
                if (!c.isNull(2) && c.getInt(2) == CalAttendees.TYPE_RESOURCE) continue
                out.add(mapOf("name" to (c.getString(0) ?: ""), "email" to (c.getString(1) ?: "")))
            }
        }
        return out
    }

}

/**
 * Re-encodes the app's 16 kHz mono WAV (kept raw while a meeting is
 * transcribed live) as Opus in Ogg, or AAC in MP4 where the phone has no
 * Opus encoder: about a tenth of the size, still clear enough to listen to
 * and to transcribe again. Returns the new file's extension, or null when
 * nothing usable was written.
 */
object WavCompressor {
    private const val RATE = 16000
    private const val BYTES_PER_SEC = RATE * 2

    fun compress(inPath: String, outBase: String): String? {
        val tries = mutableListOf<Triple<String, String, Int>>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tries.add(
                Triple(
                    MediaFormat.MIMETYPE_AUDIO_OPUS,
                    "ogg",
                    android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG,
                ),
            )
        }
        tries.add(
            Triple(
                MediaFormat.MIMETYPE_AUDIO_AAC,
                "m4a",
                android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
            ),
        )
        val seconds = (java.io.File(inPath).length() - 44) / BYTES_PER_SEC.toDouble()
        for ((mime, ext, kind) in tries) {
            val out = "$outBase.$ext"
            try {
                encode(inPath, out, mime, kind)
                // Kept only when it holds (nearly) the whole meeting.
                if (durationSec(out) >= seconds - maxOf(3.0, seconds * 0.01)) return ext
            } catch (e: Exception) {
                android.util.Log.w("meetnote", "compress $mime failed: $e")
            }
            java.io.File(out).delete()
        }
        return null
    }

    private fun durationSec(path: String): Double {
        val ex = MediaExtractor()
        try {
            ex.setDataSource(path)
            val f = ex.getTrackFormat(0)
            return if (f.containsKey(MediaFormat.KEY_DURATION)) {
                f.getLong(MediaFormat.KEY_DURATION) / 1e6
            } else {
                // No duration in the header: read to the last packet.
                ex.selectTrack(0)
                var last = 0L
                while (ex.sampleTime >= 0) {
                    last = ex.sampleTime
                    ex.advance()
                }
                last / 1e6
            }
        } finally {
            ex.release()
        }
    }

    private fun encode(inPath: String, out: String, mime: String, kind: Int) {
        val input = java.io.RandomAccessFile(inPath, "r")
        val format = MediaFormat.createAudioFormat(mime, RATE, 1).apply {
            // Speech: 24 kbit/s Opus, 32 kbit/s AAC.
            setInteger(
                MediaFormat.KEY_BIT_RATE,
                if (mime == MediaFormat.MIMETYPE_AUDIO_OPUS) 24000 else 32000,
            )
            if (mime == MediaFormat.MIMETYPE_AUDIO_AAC) {
                setInteger(
                    MediaFormat.KEY_AAC_PROFILE,
                    android.media.MediaCodecInfo.CodecProfileLevel.AACObjectLC,
                )
            }
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        }
        val codec = MediaCodec.createEncoderByType(mime)
        val muxer = android.media.MediaMuxer(out, kind)
        var started = false
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            input.seek(44)
            val buf = ByteArray(8192)
            var read = 0L
            var inputDone = false
            var track = -1
            val info = MediaCodec.BufferInfo()
            var idle = 0
            while (idle < 2000) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10000)
                    if (i >= 0) {
                        val ib = codec.getInputBuffer(i)!!
                        ib.clear()
                        val n = input.read(buf, 0, minOf(buf.size, ib.remaining()) and 1.inv())
                        val pts = read * 1_000_000L / BYTES_PER_SEC
                        if (n <= 0) {
                            codec.queueInputBuffer(i, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            ib.put(buf, 0, n)
                            codec.queueInputBuffer(i, 0, n, pts, 0)
                            read += n
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10000)
                when {
                    o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        track = muxer.addTrack(codec.outputFormat)
                        muxer.start()
                        started = true
                    }
                    o >= 0 -> {
                        idle = 0
                        val ob = codec.getOutputBuffer(o)!!
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (!config && info.size > 0 && started) {
                            ob.position(info.offset)
                            ob.limit(info.offset + info.size)
                            muxer.writeSampleData(track, ob, info)
                        }
                        codec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                    else -> if (inputDone) idle++
                }
            }
            if (!started) throw IllegalStateException("encoder wrote nothing")
        } finally {
            try {
                codec.stop()
            } catch (_: Exception) {
            }
            codec.release()
            try {
                if (started) muxer.stop()
            } catch (_: Exception) {
            }
            muxer.release()
            input.close()
        }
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
                for ((i, r) in ranges.withIndex()) {
                    // Not right after start(): that can throw away the setup
                    // data the codec has not read yet.
                    if (i > 0) codec.flush()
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
        // Read from the first sound that comes out: before that the codec may
        // not know its format yet, and asking throws IllegalStateException.
        var known = false
        var rate = 48000
        var channels = 1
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
                o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> known = false
                o >= 0 -> {
                    idle = 0
                    if (!known) {
                        val f = codec.getOutputFormat(o)
                        rate = f.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: rate
                        channels = f.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: channels
                        known = true
                    }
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
