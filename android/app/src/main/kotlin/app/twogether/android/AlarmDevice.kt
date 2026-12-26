package app.twogether.android

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import app.twogether.core.*
import java.time.Instant
import kotlinx.coroutines.*

internal const val OPEN_QUESTION = "app.twogether.OPEN_CURRENT_QUESTION"
private const val CHANNEL = "personal-reminder-v1"
private const val NOTICE_ID = 7201

internal class AlarmDevice(private val app: Context) : ReminderDevice {
    private val alarms get() = requireNotNull(app.getSystemService(AlarmManager::class.java))
    private val notifications get() = requireNotNull(app.getSystemService(NotificationManager::class.java))
    private fun intent() = Intent(app, ReminderReceiver::class.java)

    override fun schedule(ticket: ReminderTicket) {
        if (!Demo.enabled || ticket.window.fire <= Instant.now()) throw ServiceFailure("reminder_closed")
        if (Build.VERSION.SDK_INT >= 33 && app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED) throw ServiceFailure("reminder_denied")
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL, "Personal reminders", NotificationManager.IMPORTANCE_LOW).apply {
                setSound(null, null)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            })
        if (!notifications.areNotificationsEnabled() ||
            notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE)
            throw ServiceFailure("reminder_denied")
        val pending = PendingIntent.getBroadcast(app, NOTICE_ID, intent().putExtra("ticket", ticket.id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_CANCEL_CURRENT)
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, ticket.window.fire.toEpochMilli(), pending)
    }

    override fun cancel() {
        if (!Demo.enabled) return
        val pending = PendingIntent.getBroadcast(app, NOTICE_ID, intent(),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
        if (pending != null) {
            alarms.cancel(pending)
            pending.cancel()
        }
        notifications.cancel(NOTICE_ID)
    }
}

/** The receiver exists only in the Debug manifest. There is no exported alarm
 * action, exact-alarm permission, boot receiver or repeating background task. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!Demo.enabled) return
        val id = intent.getStringExtra("ticket") ?: return
        val result = goAsync()
        val app = context.applicationContext
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val window = withTimeout(7000L) {
                    reminderForDelivery(SecureVault(app), LocalService(Demo.enabled), id)
                } ?: return@launch
                val remaining = window.stop.toEpochMilli() - System.currentTimeMillis()
                if (remaining <= 0 || defaultTimeZone() != window.zone) return@launch
                val destination = Intent(app, MainActivity::class.java).setAction(OPEN_QUESTION)
                    .putExtra("ticket", id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                val open = PendingIntent.getActivity(app, NOTICE_ID, destination,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val notice = Notification.Builder(app, CHANNEL)
                    .setSmallIcon(R.drawable.today)
                    .setContentTitle("A little time for two")
                    .setContentText("Open Twogether whenever it suits you.")
                    .setVisibility(Notification.VISIBILITY_PRIVATE)
                    .setContentIntent(open)
                    .setTimeoutAfter(remaining)
                    .setAutoCancel(true)
                    .build()
                if (Build.VERSION.SDK_INT >= 33 && app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) return@launch
                app.getSystemService(NotificationManager::class.java)?.notify(NOTICE_ID, notice)
            } catch (_: Exception) {
                // An unavailable session, service, permission or key means silence.
            } finally {
                result.finish()
            }
        }
    }
}
