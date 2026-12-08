package com.candlebook.candlebook

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Fires daily at 8:00 AM IST to display the morning trading reflection greeting
 * and schedule the next day's alarm cleanly.
 */
class MorningGreetingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        NotificationScheduler.showMorningNotification(context)
        if (BackgroundSyncHelper.isNotificationsEnabled(context)) {
            NotificationScheduler.scheduleDailyAlarms(context)
        }
    }
}
