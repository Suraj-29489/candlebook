package com.candlebook.candlebook

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Strict Asia/Kolkata (IST, UTC+05:30) date and scheduling utilities
 * independent of device system timezone.
 */
object IstDateHelper {
    val istTimeZone: TimeZone = TimeZone.getTimeZone("Asia/Kolkata")
    val utcTimeZone: TimeZone = TimeZone.getTimeZone("UTC")

    fun todayIstKey(nowMillis: Long = System.currentTimeMillis()): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = istTimeZone
        }
        return fmt.format(Date(nowMillis))
    }

    fun formatIstIso(epochMillis: Long = System.currentTimeMillis()): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'+05:30'", Locale.US).apply {
            timeZone = istTimeZone
        }
        return fmt.format(Date(epochMillis))
    }

    fun formatUtcIso(epochMillis: Long = System.currentTimeMillis()): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
            timeZone = utcTimeZone
        }
        return fmt.format(Date(epochMillis))
    }

    /**
     * Returns the next trigger timestamp (epoch milliseconds) for [hourOfDay]:[minute]
     * strictly evaluated in IST (`Asia/Kolkata`).
     */
    fun nextTriggerMillisIst(
        hourOfDay: Int,
        minute: Int,
        nowMillis: Long = System.currentTimeMillis()
    ): Long {
        val cal = Calendar.getInstance(istTimeZone).apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, hourOfDay)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (cal.timeInMillis <= nowMillis + 2_000L) {
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return cal.timeInMillis
    }
}
