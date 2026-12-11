package com.apps.winka.miyori

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.time.LocalDate
import java.time.ZoneId

/**
 * Redraws every Miyori widget when the local date changes, so counters,
 * check-in state and countdowns roll over at midnight without opening the app.
 *
 * Manifest-registered DATE_CHANGED is not delivered on Android 8+, so an
 * inexact alarm shortly after the next local midnight backs it up. TIME_SET
 * and TIMEZONE_CHANGED are exempt broadcasts and also move the boundary.
 */
class WidgetClock : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in handled) return
        if (refresh(context)) schedule(context) else cancel(context)
    }

    companion object {
        const val ACTION_DAY = "com.apps.winka.miyori.WIDGET_DAY"
        private val handled = setOf(
            ACTION_DAY,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_LOCALE_CHANGED,
        )

        /** Redraws all placed widgets. Returns false when none are placed. */
        fun refresh(context: Context): Boolean {
            val manager = AppWidgetManager.getInstance(context)
            var any = false
            MiyoriWidget.providers.forEach { provider ->
                val ids = manager.getAppWidgetIds(ComponentName(context, provider.javaClass))
                if (ids.isNotEmpty()) {
                    any = true
                    provider.onUpdate(context, manager, ids)
                }
            }
            return any
        }

        private fun pending(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, WidgetClock::class.java).setAction(ACTION_DAY),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** Arms an inexact alarm a few seconds after the next local midnight. */
        fun schedule(context: Context) {
            val alarms = context.getSystemService(AlarmManager::class.java) ?: return
            val next = LocalDate.now().plusDays(1)
                .atStartOfDay(ZoneId.systemDefault())
                .toInstant().toEpochMilli() + 5_000
            runCatching {
                alarms.setWindow(AlarmManager.RTC, next, 10 * 60 * 1000L, pending(context))
            }
        }

        fun cancel(context: Context) {
            context.getSystemService(AlarmManager::class.java)?.cancel(pending(context))
        }
    }
}
