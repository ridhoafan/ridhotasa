package com.ridhotasa.ridhotasa

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import java.io.File
import kotlin.math.ceil

/**
 * 4x2 Android Home Screen LDR + Locket Photo Widget for `ridhotasa`.
 * Renders live partner status, Locket photo thumbnail, sticky love note,
 * day/meetup counter, deep-link tap action, and 1-tap background "Kangen ♡" button.
 */
class RidhotasaWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            renderWidget(context, appWidgetManager, appWidgetId)
        }
        WidgetSyncWorker.enqueueOneShot(context)
    }

    companion object {
        const val PREFS_NAME = "HomeWidgetPreferences"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, RidhotasaWidgetProvider::class.java)
            )
            for (id in ids) {
                renderWidget(context, manager, id)
            }
        }

        private fun renderWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val partnerName = prefs.getString("partner_name", "ridhotasa") ?: "ridhotasa"
            val statusPreset = prefs.getString("status_preset", "online") ?: "online"
            val statusText = prefs.getString("status_text", "") ?: ""
            val inVoiceRoom = prefs.getBoolean("in_voice_room", false)
            val pinnedNote = prefs.getString("pinned_note", "") ?: ""
            val dayCount = prefs.getInt("day_count", 0)
            val nextMeetupAt = prefs.getLong("next_meetup_at", 0L)
            val locketCaption = prefs.getString("locket_caption", "") ?: ""
            val locketPhotoPath = prefs.getString("locket_photo_path", "") ?: ""

            val views = RemoteViews(context.packageName, R.layout.ridhotasa_widget_layout)

            views.setTextViewText(R.id.widget_partner_name, partnerName)
            views.setTextViewText(
                R.id.widget_day_badge,
                if (dayCount > 0) "Hari ke-$dayCount" else "ridhotasa ♡"
            )

            val liveStatus = when {
                inVoiceRoom -> "🎙️ Di Ruang Berdua · Ketuk buat gabung"
                statusText.isNotBlank() -> "${presetEmoji(statusPreset)} $statusText"
                else -> presetLabel(statusPreset)
            }
            views.setTextViewText(R.id.widget_status_line, liveStatus)

            val noteLine = when {
                locketCaption.isNotBlank() -> "“$locketCaption”"
                pinnedNote.isNotBlank() -> pinnedNote
                else -> "Ruang teduh cuma buat kita berdua ♡"
            }
            views.setTextViewText(R.id.widget_love_note, noteLine)

            val meetupHint = formatMeetupCountdown(nextMeetupAt)
            views.setTextViewText(R.id.widget_meetup_hint, meetupHint)

            // Decode Locket photo thumbnail safely below Android's RemoteViews binder limit.
            val bitmap = decodeScaledBitmap(locketPhotoPath, 320, 320)
            if (bitmap != null) {
                views.setImageViewBitmap(R.id.widget_locket_image, bitmap)
                views.setViewVisibility(R.id.widget_locket_image, View.VISIBLE)
                views.setViewVisibility(R.id.widget_locket_placeholder, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_locket_image, View.GONE)
                views.setViewVisibility(R.id.widget_locket_placeholder, View.VISIBLE)
            }

            // Card tap opens Ruang Berdua directly if partner is inside, else Chat.
            val targetUri = if (inVoiceRoom) {
                Uri.parse("ridhotasa://open/room")
            } else {
                Uri.parse("ridhotasa://open/chat")
            }
            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = targetUri
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("action", if (inVoiceRoom) "open_room" else "open_chat")
            }
            val openPi = PendingIntent.getActivity(
                context,
                4001 + appWidgetId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPi)

            // 1-tap background "Kangen ♡" button
            val kangenIntent = Intent(context, WidgetNudgeReceiver::class.java).apply {
                action = WidgetNudgeReceiver.ACTION_SEND_KANGEN
            }
            val kangenPi = PendingIntent.getBroadcast(
                context,
                4501 + appWidgetId,
                kangenIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_kangen_button, kangenPi)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun presetEmoji(preset: String): String = when (preset) {
            "online" -> "●"
            "busy" -> "💻"
            "nobar" -> "🍿"
            "sleep" -> "🌙"
            else -> "○"
        }

        private fun presetLabel(preset: String): String = when (preset) {
            "online" -> "● Lagi santai"
            "busy" -> "💻 Lagi sibuk"
            "nobar" -> "🍿 Siap nobar"
            "sleep" -> "🌙 Tidur dulu"
            else -> "○ Lagi off"
        }

        private fun formatMeetupCountdown(nextMeetupAtMs: Long): String {
            if (nextMeetupAtMs <= 0L) return ""
            val diffMs = nextMeetupAtMs - System.currentTimeMillis()
            if (diffMs <= 0L) return "Hari ini ketemu! ✨"
            val days = ceil(diffMs / 86_400_000.0).toLong()
            return "$days hari lagi ketemu"
        }

        private fun decodeScaledBitmap(path: String, reqWidth: Int, reqHeight: Int): Bitmap? {
            if (path.isBlank()) return null
            val file = File(path)
            if (!file.exists()) return null
            return try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                var sampleSize = 1
                while (bounds.outHeight / sampleSize > reqHeight * 2 ||
                    bounds.outWidth / sampleSize > reqWidth * 2
                ) {
                    sampleSize *= 2
                }
                val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
                BitmapFactory.decodeFile(file.absolutePath, opts)
            } catch (_: Exception) {
                null
            }
        }
    }
}
