package dev.tailpower.tailpower_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class TailPowerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            renderWidget(context, appWidgetManager, id)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_LOCK -> PowerActionExecutor.execute(context, "lock")
            ACTION_SLEEP -> PowerActionExecutor.execute(context, "sleep")
            ACTION_SHUTDOWN -> PowerActionExecutor.execute(context, "shutdown")
        }
    }

    companion object {
        const val ACTION_LOCK = "dev.tailpower.action.LOCK"
        const val ACTION_SLEEP = "dev.tailpower.action.SLEEP"
        const val ACTION_SHUTDOWN = "dev.tailpower.action.SHUTDOWN"

        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(
                ComponentName(context, TailPowerWidgetProvider::class.java),
            )
            for (id in ids) {
                renderWidget(context, mgr, id)
            }
        }

        private fun renderWidget(
            context: Context,
            mgr: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val prefs = context.getSharedPreferences(PowerActionExecutor.PREFS_NAME, Context.MODE_PRIVATE)
            val deviceName = prefs.getString("deviceName", "TailPower") ?: "TailPower"

            val views = RemoteViews(context.packageName, R.layout.tailpower_widget)
            views.setTextViewText(R.id.widget_title, deviceName)

            val launchIntent = Intent(context, MainActivity::class.java)
            val openAppPi = PendingIntent.getActivity(
                context,
                10,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_header, openAppPi)

            views.setOnClickPendingIntent(
                R.id.widget_btn_lock,
                actionPendingIntent(context, ACTION_LOCK, 1),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_sleep,
                actionPendingIntent(context, ACTION_SLEEP, 2),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_shutdown,
                actionPendingIntent(context, ACTION_SHUTDOWN, 3),
            )

            mgr.updateAppWidget(appWidgetId, views)
        }

        private fun actionPendingIntent(
            context: Context,
            action: String,
            reqCode: Int,
        ): PendingIntent {
            val intent = Intent(context, TailPowerWidgetProvider::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
