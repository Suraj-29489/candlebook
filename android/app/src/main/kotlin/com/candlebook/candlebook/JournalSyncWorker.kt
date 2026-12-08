package com.candlebook.candlebook

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters

/**
 * Periodic & on-demand WorkManager worker that flushes pending local journal
 * saves and `.webp` screenshots to Google Drive (`entries/YYYY-MM-DD/`) and
 * pulls today's IST entry from Drive if missing locally.
 */
class JournalSyncWorker(
    appContext: Context,
    params: WorkerParameters
) : Worker(appContext, params) {
    override fun doWork(): Result {
        if (!BackgroundSyncHelper.isBackgroundSyncEnabled(applicationContext)) {
            return Result.success()
        }
        val ok = BackgroundSyncHelper.flushPendingUploadsInBackground(applicationContext)
        return if (ok) Result.success() else Result.retry()
    }
}
