package com.meetnote.meetnote

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shows the reminders that Dart planned (lib/services/reminders.dart), also
 * when the app is closed. Holds the plan and what was shown; decides nothing.
 */
object Reminders {
    private const val CHANNEL = "reminders"
    private const val ID = 900
    private const val DAY = 86_400_000L

    /** Later than this, a reminder about today's meeting is of no use. */
    private const val LATE = 2 * 3_600_000L

    private fun prefs(c: Context) = c.getSharedPreferences("reminders", Context.MODE_PRIVATE)

    private fun list(c: Context, key: String) = try {
        JSONArray(prefs(c).getString(key, "[]"))
    } catch (e: org.json.JSONException) {
        JSONArray()
    }

    fun sent(c: Context): List<Map<String, Any>> = list(c, "sent").let { a ->
        List(a.length()) {
            val o = a.getJSONObject(it)
            mapOf("kind" to o.getString("kind"), "at" to o.getLong("at"))
        }
    }

    /** Replaces the whole plan; an empty one takes everything back. */
    fun plan(c: Context, channel: String, items: List<Map<String, Any>>) {
        prefs(c).edit()
            .putString("channel", channel)
            .putString("plan", JSONArray(items.map { JSONObject(it) }).toString())
            .apply()
        // The app is in use: a reminder still on the screen has done its work.
        manager(c).cancel(ID)
        arm(c)
    }

    /** Shows what is due and waits for the next one. */
    fun run(c: Context) {
        val now = System.currentTimeMillis()
        val plan = list(c, "plan")
        val left = JSONArray()
        var due: JSONObject? = null
        for (i in 0 until plan.length()) {
            val r = plan.getJSONObject(i)
            val at = r.getLong("at")
            when {
                at > now -> left.put(r)
                now - at <= LATE && due == null -> due = r
                // The phone was off: another day at the same hour.
                r.getString("kind") != "due" ->
                    left.put(r.put("at", at + ((now - at) / DAY + 1) * DAY))
            }
        }
        val edit = prefs(c).edit().putString("plan", left.toString())
        if (due != null && show(c, due)) {
            val sent = list(c, "sent")
            sent.put(JSONObject().put("kind", due.getString("kind")).put("at", now))
            while (sent.length() > 20) sent.remove(0)
            edit.putString("sent", sent.toString())
        }
        edit.apply()
        arm(c)
    }

    private fun manager(c: Context) =
        c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** One alarm, for the soonest reminder. Need not be to the minute. */
    private fun arm(c: Context) {
        val alarms = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = PendingIntent.getBroadcast(
            c,
            ID,
            Intent(c, ReminderReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val plan = list(c, "plan")
        val next = (0 until plan.length()).minOfOrNull { plan.getJSONObject(it).getLong("at") }
        if (next == null) alarms.cancel(pi)
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
    }

    private fun show(c: Context, r: JSONObject): Boolean {
        val nm = manager(c)
        if (!nm.areNotificationsEnabled()) return false
        // A channel of its own, so turning reminders off in Android's
        // settings leaves "report ready" alone.
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    prefs(c).getString("channel", null) ?: "Reminders",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
            Notification.Builder(c, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(c)
        }
        val open = PendingIntent.getActivity(
            c,
            ID,
            Intent(c, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val text = r.getString("text")
        nm.notify(
            ID,
            builder
                .setSmallIcon(c.applicationInfo.icon)
                .setContentTitle(r.getString("title"))
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
        return true
    }
}

/** The alarm, and Android starting again, which forgets every alarm. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Reminders.run(context)
}
