package com.candlebook.candlebook

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

/**
 * Schedules daily IST (Asia/Kolkata) notifications:
 *  - 8:00 AM IST -> Morning Greeting (`morning_greeting` channel)
 *  - 10:00 PM IST -> Conditional Evening Reminder ONLY if today's IST entry
 *    is missing locally and on Google Drive (`journal_reminder` channel)
 * Plus periodic/one-off WorkManager background Drive sync.
 */
object NotificationScheduler {
    const val CHANNEL_MORNING = "morning_greeting"
    const val CHANNEL_EVENING = "journal_reminder"
    const val EXTRA_OPEN_ROUTE = "candlebook_open_route"

    private const val REQ_MORNING = 8001
    private const val REQ_EVENING = 22001
    private const val NOTIF_ID_MORNING = 800
    private const val NOTIF_ID_EVENING = 2200
    private const val UNIQUE_PERIODIC_SYNC = "candlebook_periodic_drive_sync"
    private const val UNIQUE_IMMEDIATE_SYNC = "candlebook_immediate_drive_sync"

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val morning = NotificationChannel(
            CHANNEL_MORNING,
            "Morning Reflection Greeting",
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = "Daily 8:00 AM IST greeting to start your trading day Mindfully"
        }

        val evening = NotificationChannel(
            CHANNEL_EVENING,
            "Daily Journal Reminder",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "10:00 PM IST reminder if today's journal entry hasn't been written yet"
        }

        mgr.createNotificationChannel(morning)
        mgr.createNotificationChannel(evening)
    }

    fun rescheduleAll(context: Context) {
        ensureChannels(context)
        if (BackgroundSyncHelper.isNotificationsEnabled(context)) {
            scheduleDailyAlarms(context)
        } else {
            cancelDailyAlarms(context)
        }
        if (BackgroundSyncHelper.isBackgroundSyncEnabled(context)) {
            ensurePeriodicBackgroundSync(context)
        } else {
            WorkManager.getInstance(context.applicationContext)
                .cancelUniqueWork(UNIQUE_PERIODIC_SYNC)
        }
    }

    fun scheduleDailyAlarms(context: Context) {
        ensureChannels(context)
        val alarmManager =
            context.applicationContext.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        // 8:00 AM IST
        scheduleSingleAlarm(
            context = context,
            alarmManager = alarmManager,
            triggerAtMillis = IstDateHelper.nextTriggerMillisIst(8, 0),
            requestCode = REQ_MORNING,
            receiverClass = MorningGreetingReceiver::class.java
        )

        // 10:00 PM (22:00) IST
        scheduleSingleAlarm(
            context = context,
            alarmManager = alarmManager,
            triggerAtMillis = IstDateHelper.nextTriggerMillisIst(22, 0),
            requestCode = REQ_EVENING,
            receiverClass = EveningCheckReceiver::class.java
        )
    }

    private fun scheduleSingleAlarm(
        context: Context,
        alarmManager: AlarmManager,
        triggerAtMillis: Long,
        requestCode: Int,
        receiverClass: Class<*>
    ) {
        val intent = Intent(context.applicationContext, receiverClass)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pending = PendingIntent.getBroadcast(
            context.applicationContext,
            requestCode,
            intent,
            flags
        )

        try {
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                alarmManager.canScheduleExactAlarms()
            } else {
                true
            }
            if (canExact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pending
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pending
                )
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending)
            }
        } catch (_: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pending
                )
            }
        }
    }

    fun cancelDailyAlarms(context: Context) {
        val alarmManager =
            context.applicationContext.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val flags = PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        PendingIntent.getBroadcast(
            context.applicationContext,
            REQ_MORNING,
            Intent(context.applicationContext, MorningGreetingReceiver::class.java),
            flags
        )?.let { alarmManager.cancel(it) }
        PendingIntent.getBroadcast(
            context.applicationContext,
            REQ_EVENING,
            Intent(context.applicationContext, EveningCheckReceiver::class.java),
            flags
        )?.let { alarmManager.cancel(it) }
    }

    fun ensurePeriodicBackgroundSync(context: Context) {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()

        val req = PeriodicWorkRequestBuilder<JournalSyncWorker>(6, TimeUnit.HOURS)
            .setConstraints(constraints)
            .build()

        WorkManager.getInstance(context.applicationContext)
            .enqueueUniquePeriodicWork(
                UNIQUE_PERIODIC_SYNC,
                ExistingPeriodicWorkPolicy.KEEP,
                req
            )
    }

    fun triggerImmediateBackgroundSync(context: Context) {
        if (!BackgroundSyncHelper.isBackgroundSyncEnabled(context)) return
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()

        val req = OneTimeWorkRequestBuilder<JournalSyncWorker>()
            .setConstraints(constraints)
            .build()

        WorkManager.getInstance(context.applicationContext)
            .enqueueUniqueWork(
                UNIQUE_IMMEDIATE_SYNC,
                ExistingWorkPolicy.REPLACE,
                req
            )
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun showMorningNotification(context: Context) {
        ensureChannels(context)
        if (!BackgroundSyncHelper.isNotificationsEnabled(context) ||
            !hasNotificationPermission(context)
        ) {
            return
        }
        val launchIntent = Intent(context.applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_ROUTE, "/journal")
        }
        val pi = PendingIntent.getActivity(
            context.applicationContext,
            REQ_MORNING,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(context.applicationContext, CHANNEL_MORNING)
            .setSmallIcon(R.drawable.ic_candlebook_notification)
            .setContentTitle("Good Morning!")
            .setContentText("Ready to plan & journal today's trading session?")
            .setStyle(
                NotificationCompat.BigTextStyle()
                    .bigText("Good Morning! Ready to plan & journal today's trading session?")
            )
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()

        NotificationManagerCompat.from(context.applicationContext).notify(NOTIF_ID_MORNING, notif)
    }

    fun showEveningReminderNotification(context: Context, todayIstKey: String) {
        ensureChannels(context)
        if (!BackgroundSyncHelper.isNotificationsEnabled(context) ||
            !hasNotificationPermission(context)
        ) {
            return
        }
        val launchIntent = Intent(context.applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_ROUTE, "/editor/$todayIstKey")
        }
        val pi = PendingIntent.getActivity(
            context.applicationContext,
            REQ_EVENING,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(context.applicationContext, CHANNEL_EVENING)
            .setSmallIcon(R.drawable.ic_candlebook_notification)
            .setContentTitle("Candlebook Reflection")
            .setContentText("You haven't written today's journal yet")
            .setStyle(
                NotificationCompat.BigTextStyle()
                    .bigText("You haven't written today's journal yet. Tap to open today's page ($todayIstKey).")
            )
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()

        NotificationManagerCompat.from(context.applicationContext).notify(NOTIF_ID_EVENING, notif)
    }
}
