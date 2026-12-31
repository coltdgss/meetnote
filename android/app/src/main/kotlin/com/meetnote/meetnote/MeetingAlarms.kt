package com.meetnote.meetnote

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shows the reminders of meetings set for a time (planned in
 * lib/services/meeting_alarms.dart), also when the app is closed. Holds the
 * plan; decides nothing.
 */
object MeetingAlarms {
    private const val CHANNEL = "meeting_alarms"
    private const val ID = 901

    private fun prefs(c: Context) = c.getSharedPreferences("meeting_alarms", Context.MODE_PRIVATE)

    private fun manager(c: Context) =
        c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun alarms(c: Context) = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun items(c: Context): List<JSONObject> = try {
        JSONArray(prefs(c).getString("plan", "[]")).let { a ->
            List(a.length()) { a.getJSONObject(it) }
        }
    } catch (e: org.json.JSONException) {
        emptyList()
    }

    /** Replaces the whole plan. Reminders shown for meetings not in [live] go. */
    fun plan(c: Context, channel: String, live: List<String>, items: List<Map<String, Any>>) {
        prefs(c).edit()
            .putString("channel", channel)
            .putString("plan", JSONArray(items.map { JSONObject(it) }).toString())
            .apply()
        val nm = manager(c)
        for (n in nm.activeNotifications) {
            if (n.id == ID && n.tag !in live) nm.cancel(n.tag, ID)
        }
        arm(c)
    }

    /** Shows what is due and waits for the next one. */
    fun run(c: Context) {
        val now = System.currentTimeMillis()
        val (due, left) = items(c).partition { it.getLong("at") <= now }
        // One the phone slept or was off through is of no use much later.
        for (r in due) if (now < r.getLong("until")) show(c, r, now)
        prefs(c).edit().putString("plan", JSONArray(left).toString()).apply()
        arm(c)
    }

    /** Whether Android lets the app be on time to the minute. */
    fun exact(c: Context) =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms(c).canScheduleExactAlarms()

    /** Opens Android's page where the user allows that. */
    fun askExact(activity: android.app.Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        activity.startActivity(
            Intent(
                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                Uri.fromParts("package", activity.packageName, null),
            ),
        )
    }

    /** One alarm, for the soonest reminder. */
    private fun arm(c: Context) {
        val pi = PendingIntent.getBroadcast(
            c,
            ID,
            Intent(c, MeetingAlarmReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val am = alarms(c)
        val next = items(c).minOfOrNull { it.getLong("at") }
        if (next == null) {
            am.cancel(pi)
            return
        }
        try {
            if (exact(c)) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
                return
            }
        } catch (e: SecurityException) {
            // Taken back just now: a few minutes late is better than never.
        }
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
    }

    private fun builder(c: Context, nm: NotificationManager): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    prefs(c).getString("channel", null) ?: "Meetings",
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            )
            Notification.Builder(c, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        return b.setSmallIcon(c.applicationInfo.icon)
    }

    private fun show(c: Context, r: JSONObject, now: Long) {
        val nm = manager(c)
        if (!nm.areNotificationsEnabled()) return
        val id = r.getString("id")
        fun open(action: String) = PendingIntent.getActivity(
            c,
            ID,
            Intent(c, MainActivity::class.java)
                // Different for each meeting and button, or Android would
                // give all of them the newest one's extras.
                .setData(Uri.fromParts("meetnote", "$action/$id", null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(MainActivity.EXTRA_MEETING, id)
                .putExtra(MainActivity.EXTRA_ACTION, action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = builder(c, nm)
            .setContentTitle(r.getString("title"))
            .setContentText(r.getString("text"))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setContentIntent(open("prep"))
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(builder(c, nm).setContentTitle(r.getString("hidden")).build())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            b.setTimeoutAfter(r.getLong("until") - now)
        }
        val record = r.optString("record")
        if (record.isNotEmpty()) {
            b.addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(c, c.applicationInfo.icon),
                    record,
                    open("prepRecord"),
                ).build(),
            )
        }
        nm.notify(r.getString("tag"), ID, b.build())
    }

    /** The Start button does not take its notification away by itself. */
    fun opened(c: Context, id: String) {
        val nm = manager(c)
        for (n in nm.activeNotifications) {
            if (n.id == ID && n.tag?.startsWith("$id@") == true) nm.cancel(n.tag, ID)
        }
    }
}

/** The alarm, and Android starting again, which forgets every alarm. */
class MeetingAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = MeetingAlarms.run(context)
}
