package com.candlebook.candlebook

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager

/**
 * Fires daily at 10:00 PM IST: dispatches `EveningReminderWorker` to inspect
 * Google Drive + local SQLite for today's IST entry before showing a reminder.
 */
class EveningCheckReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val work = OneTimeWorkRequestBuilder<EveningReminderWorker>().build()
        WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(
            "candlebook_evening_check_worker",
            ExistingWorkPolicy.REPLACE,
            work
        )
        if (BackgroundSyncHelper.isNotificationsEnabled(context)) {
            NotificationScheduler.scheduleDailyAlarms(context)
        }
    }
}
