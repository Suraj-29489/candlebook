package com.candlebook.candlebook

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Re-registers daily IST alarms and WorkManager background sync automatically
 * after device reboot or app update.
 */
class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        NotificationScheduler.rescheduleAll(context)
    }
}
