package com.candlebook.candlebook

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters

/**
 * Runs around 10:00 PM IST: checks Google Drive and local SQLite for today's
 * IST entry and displays the reminder notification ONLY when today's page is missing.
 */
class EveningReminderWorker(
    appContext: Context,
    params: WorkerParameters
) : Worker(appContext, params) {
    override fun doWork(): Result {
        if (!BackgroundSyncHelper.isNotificationsEnabled(applicationContext)) {
            return Result.success()
        }
        val todayIst = IstDateHelper.todayIstKey()
        val existsToday = BackgroundSyncHelper.hasTodayEntryLocallyOrOnDrive(
            applicationContext,
            todayIst
        )
        if (!existsToday) {
            NotificationScheduler.showEveningReminderNotification(
                applicationContext,
                todayIst
            )
        }
        return Result.success()
    }
}
