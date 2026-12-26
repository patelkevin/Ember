package com.kevinpatel.ember

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import android.widget.RemoteViews

/**
 * Home-screen media widget for Ember.
 * Dispatches standard media key intents to audio_service's MediaButtonReceiver
 * so transport controls work safely even when the UI process isn't running.
 */
class EmberMediaWidget : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    private fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.ember_widget)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val launchPi = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.widget_root, launchPi)

        views.setOnClickPendingIntent(
            R.id.widget_prev,
            mediaKeyPendingIntent(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS, 101),
        )
        views.setOnClickPendingIntent(
            R.id.widget_play_pause,
            mediaKeyPendingIntent(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, 102),
        )
        views.setOnClickPendingIntent(
            R.id.widget_next,
            mediaKeyPendingIntent(context, KeyEvent.KEYCODE_MEDIA_NEXT, 103),
        )
        return views
    }

    private fun mediaKeyPendingIntent(
        context: Context,
        keyCode: Int,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = ComponentName(
                context,
                "com.ryanheise.audioservice.MediaButtonReceiver",
            )
            putExtra(
                Intent.EXTRA_KEY_EVENT,
                KeyEvent(KeyEvent.ACTION_DOWN, keyCode),
            )
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
