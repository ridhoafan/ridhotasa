package com.ridhotasa.ridhotasa

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import java.io.File
import kotlin.math.ceil
import kotlin.math.max

/**
 * 4x2 Android Home Screen LDR + Locket Photo Widget for `ridhotasa` (v1.2.0).
 *
 * Supports 3 selectable visual styles (`full_photo` default, `cozy_split`, `minimal`)
 * with pure-Kotlin `BitmapShader` rounded-corner photo rendering (zero `clipToOutline`
 * launcher crashes) and type-safe `prefs.all` readers (zero `ClassCastException`).
 */
class RidhotasaWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        try {
            for (appWidgetId in appWidgetIds) {
                renderWidget(context, appWidgetManager, appWidgetId)
            }
            WidgetSyncWorker.enqueueOneShot(context)
        } catch (t: Throwable) {
            Log.e(TAG, "onUpdate failed safely", t)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        try {
            renderWidget(context, appWidgetManager, appWidgetId)
        } catch (t: Throwable) {
            Log.e(TAG, "onAppWidgetOptionsChanged failed safely", t)
        }
    }

    companion object {
        private const val TAG = "RidhotasaWidget"
        const val PREFS_NAME = "HomeWidgetPreferences"

        fun updateAllWidgets(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, RidhotasaWidgetProvider::class.java)
                )
                for (id in ids) {
                    renderWidget(context, manager, id)
                }
            } catch (t: Throwable) {
                Log.e(TAG, "updateAllWidgets failed safely", t)
            }
        }

        private fun safeString(all: Map<String, *>, key: String, default: String): String =
            when (val v = all[key]) {
                is String -> v
                null -> default
                else -> v.toString()
            }

        private fun safeInt(all: Map<String, *>, key: String, default: Int): Int =
            when (val v = all[key]) {
                is Int -> v
                is Long -> v.toInt()
                is Number -> v.toInt()
                is String -> v.toIntOrNull() ?: default
                else -> default
            }

        private fun safeLong(all: Map<String, *>, key: String, default: Long): Long =
            when (val v = all[key]) {
                is Long -> v
                is Int -> v.toLong()
                is Number -> v.toLong()
                is String -> v.toLongOrNull() ?: default
                else -> default
            }

        private fun safeBool(all: Map<String, *>, key: String, default: Boolean): Boolean =
            when (val v = all[key]) {
                is Boolean -> v
                is String -> v.equals("true", ignoreCase = true)
                is Number -> v.toInt() != 0
                else -> default
            }

        private fun renderWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val all = prefs.all

                val style = safeString(all, "widget_style", "full_photo")
                val partnerName = safeString(all, "partner_name", "ridhotasa").ifBlank { "ridhotasa" }
                val statusPreset = safeString(all, "status_preset", "online")
                val statusText = safeString(all, "status_text", "")
                val inVoiceRoom = safeBool(all, "in_voice_room", false)
                val pinnedNote = safeString(all, "pinned_note", "")
                val dayCount = safeInt(all, "day_count", 0)
                val nextMeetupAt = safeLong(all, "next_meetup_at", 0L)
                val nextMeetupLabel = safeString(all, "next_meetup_label", "")
                val locketCaption = safeString(all, "locket_caption", "")
                val locketPhotoPath = safeString(all, "locket_photo_path", "")
                val secondaryPhotoPath = safeString(all, "locket_secondary_photo_path", "")
                val moodEmoji = safeString(all, "partner_mood_emoji", "")
                val moodLabel = safeString(all, "partner_mood_label", "")
                val streakCurrent = safeInt(all, "streak_current", 0)
                val streakBothToday = safeBool(all, "streak_both_today", false)

                val layoutId = when (style) {
                    "cozy_split" -> R.layout.ridhotasa_widget_layout
                    "minimal" -> R.layout.ridhotasa_widget_minimal
                    else -> R.layout.ridhotasa_widget_full
                }

                val views = RemoteViews(context.packageName, layoutId)
                val hourNow = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
                val dayBadge = when {
                    streakCurrent > 0 && !streakBothToday && hourNow >= 20 -> "⏳ 🔥 $streakCurrent"
                    streakCurrent > 0 -> "🔥 $streakCurrent"
                    dayCount > 0 -> "Hari ke-$dayCount"
                    else -> "ridhotasa"
                }
                val liveStatus = when {
                    inVoiceRoom -> "🎙️ Di Ruang Berdua · Ketuk gabung"
                    moodEmoji.isNotBlank() && moodLabel.isNotBlank() -> "$moodEmoji $moodLabel"
                    statusText.isNotBlank() -> "${presetEmoji(statusPreset)} $statusText"
                    else -> presetLabel(statusPreset)
                }
                val noteLine = when {
                    inVoiceRoom && style == "full_photo" -> "🎙️ $partnerName di Ruang Berdua · Ketuk gabung"
                    locketCaption.isNotBlank() -> "“$locketCaption”"
                    pinnedNote.isNotBlank() -> pinnedNote
                    else -> "Ruang teduh cuma buat kita berdua"
                }
                val meetupHint = formatMeetupCountdown(nextMeetupAt, nextMeetupLabel)

                views.setTextViewText(R.id.widget_day_badge, dayBadge)
                views.setTextViewText(R.id.widget_love_note, noteLine)
                views.setTextViewText(R.id.widget_meetup_hint, meetupHint)

                when (style) {
                    "cozy_split" -> {
                        views.setTextViewText(R.id.widget_partner_name, partnerName)
                        views.setTextViewText(R.id.widget_status_line, liveStatus)
                        views.setTextViewText(
                            R.id.widget_polaroid_tag,
                            if (moodEmoji.isNotBlank()) "$moodEmoji $partnerName" else partnerName
                        )
                        val bmp = decodeAndCompositeBeReal(
                            locketPhotoPath,
                            secondaryPhotoPath,
                            320,
                            320,
                            24f,
                            topOffsetPx = 14f
                        )
                        if (bmp != null) {
                            views.setImageViewBitmap(R.id.widget_locket_image, bmp)
                            views.setViewVisibility(R.id.widget_locket_image, View.VISIBLE)
                            views.setViewVisibility(R.id.widget_locket_placeholder, View.GONE)
                        } else {
                            views.setViewVisibility(R.id.widget_locket_image, View.GONE)
                            views.setViewVisibility(R.id.widget_locket_placeholder, View.VISIBLE)
                        }
                    }
                    "minimal" -> {
                        views.setTextViewText(R.id.widget_partner_name, partnerName)
                        views.setTextViewText(R.id.widget_status_line, liveStatus)
                    }
                    else -> {
                        // full_photo (Default — 1:1 square Locket default, dynamically adapts if resized)
                        val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
                        val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180).coerceAtLeast(110)
                        val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 180).coerceAtLeast(110)
                        val ratio = (minW.toFloat() / minH.toFloat()).coerceIn(0.65f, 2.2f)
                        val bmpW: Int
                        val bmpH: Int
                        if (ratio >= 1f) {
                            bmpW = 512
                            bmpH = (512f / ratio).toInt().coerceIn(240, 512)
                        } else {
                            bmpH = 512
                            bmpW = (512f * ratio).toInt().coerceIn(240, 512)
                        }
                        val isCompactSquare = ratio < 1.35f
                        val pillText = if (isCompactSquare) {
                            if (moodEmoji.isNotBlank()) "$moodEmoji $partnerName" else "${presetEmoji(statusPreset)} $partnerName"
                        } else if (moodEmoji.isNotBlank()) {
                            "${presetEmoji(statusPreset)} $partnerName · $moodEmoji $moodLabel"
                        } else {
                            "${presetEmoji(statusPreset)} $partnerName · ${statusText.ifBlank { shortPreset(statusPreset) }}"
                        }
                        views.setTextViewText(R.id.widget_status_pill, pillText)

                        val bmp = decodeAndCompositeBeReal(
                            locketPhotoPath,
                            secondaryPhotoPath,
                            bmpW,
                            bmpH,
                            48f,
                            topOffsetPx = (bmpH * 0.16f).coerceIn(58f, 88f)
                        )
                        if (bmp != null) {
                            views.setImageViewBitmap(R.id.widget_locket_image, bmp)
                            views.setViewVisibility(R.id.widget_locket_image, View.VISIBLE)
                            views.setViewVisibility(R.id.widget_locket_placeholder, View.GONE)
                        } else {
                            views.setViewVisibility(R.id.widget_locket_image, View.GONE)
                            views.setViewVisibility(R.id.widget_locket_placeholder, View.VISIBLE)
                        }
                    }
                }

                // Card tap opens Ruang Berdua directly if partner is inside, else Memori & Locket (v1.4.0).
                val targetUri = if (inVoiceRoom) {
                    Uri.parse("ridhotasa://open/room")
                } else {
                    Uri.parse("ridhotasa://open/memories")
                }
                val openIntent = Intent(context, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = targetUri
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("action", if (inVoiceRoom) "open_room" else "open_memories")
                }
                val openPi = PendingIntent.getActivity(
                    context,
                    4001 + appWidgetId,
                    openIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_root, openPi)

                // Quick-Snap 📸 button launches straight into Locket Camera / Photo Editor!
                val snapIntent = Intent(context, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse("ridhotasa://open/locket")
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                    putExtra("action", "open_locket")
                }
                val snapPi = PendingIntent.getActivity(
                    context,
                    4301 + appWidgetId,
                    snapIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_snap_button, snapPi)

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
            } catch (t: Throwable) {
                Log.e(TAG, "renderWidget($appWidgetId) failed safely", t)
            }
        }

        private fun presetEmoji(preset: String): String = when (preset) {
            "online" -> "●"
            "busy" -> "💻"
            "nobar" -> "🍿"
            "sleep" -> "🌙"
            else -> "○"
        }

        private fun shortPreset(preset: String): String = when (preset) {
            "online" -> "Online"
            "busy" -> "Sibuk"
            "nobar" -> "Nobar"
            "sleep" -> "Tidur"
            else -> "Off"
        }

        private fun presetLabel(preset: String): String = when (preset) {
            "online" -> "● Lagi santai"
            "busy" -> "💻 Lagi sibuk"
            "nobar" -> "🍿 Siap nobar"
            "sleep" -> "🌙 Tidur dulu"
            else -> "○ Lagi off"
        }

        private fun formatMeetupCountdown(nextMeetupAtMs: Long, label: String): String {
            if (nextMeetupAtMs <= 0L) return ""
            val diffMs = nextMeetupAtMs - System.currentTimeMillis()
            val suffix = if (label.isNotBlank()) " · $label" else ""
            if (diffMs <= 0L) return "Hari ini ketemu!$suffix"
            val days = ceil(diffMs / 86_400_000.0).toLong()
            return "H-$days$suffix"
        }

        /**
         * Decodes primary Locket photo into a rounded-corner ARGB_8888 bitmap and,
         * when a BeReal secondary selfie photo exists, composites a crisp rounded
         * inset (~30% width, 3:4 portrait, light border) directly onto the Canvas.
         */
        private fun decodeAndCompositeBeReal(
            primaryPath: String,
            secondaryPath: String,
            targetW: Int,
            targetH: Int,
            cornerRadiusPx: Float,
            topOffsetPx: Float
        ): Bitmap? {
            val base = decodeAndRoundBitmap(primaryPath, targetW, targetH, cornerRadiusPx)
                ?: return null
            if (secondaryPath.isBlank()) return base

            val insetW = (targetW * 0.30f).toInt().coerceAtLeast(72)
            val insetH = (insetW * 4f / 3f).toInt().coerceAtMost((targetH * 0.48f).toInt())
            val insetRadius = (insetW * 0.16f).coerceIn(12f, 22f)
            val secondaryBmp = decodeAndRoundBitmap(secondaryPath, insetW, insetH, insetRadius)
                ?: return base

            return try {
                val canvas = Canvas(base)
                val left = (targetW * 0.045f)
                val top = topOffsetPx.coerceAtMost(targetH - insetH - 16f)
                val borderW = (targetW * 0.008f).coerceIn(3f, 5f)

                val borderRect = RectF(
                    left - borderW,
                    top - borderW,
                    left + insetW + borderW,
                    top + insetH + borderW
                )
                val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.argb(120, 0, 0, 0)
                }
                canvas.drawRoundRect(
                    RectF(
                        borderRect.left,
                        borderRect.top + 3f,
                        borderRect.right,
                        borderRect.bottom + 3f
                    ),
                    insetRadius + borderW,
                    insetRadius + borderW,
                    shadowPaint
                )

                val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.parseColor("#FFFDF9")
                }
                canvas.drawRoundRect(
                    borderRect,
                    insetRadius + borderW,
                    insetRadius + borderW,
                    borderPaint
                )

                canvas.drawBitmap(secondaryBmp, left, top, null)
                secondaryBmp.recycle()
                base
            } catch (_: Throwable) {
                secondaryBmp.recycle()
                base
            }
        }

        private fun decodeAndRoundBitmap(
            path: String,
            targetW: Int,
            targetH: Int,
            cornerRadiusPx: Float
        ): Bitmap? {
            if (path.isBlank()) return null
            val file = File(path)
            if (!file.exists() || !file.canRead()) return null
            return try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

                var sampleSize = 1
                while (bounds.outHeight / sampleSize > targetH * 2 ||
                    bounds.outWidth / sampleSize > targetW * 2
                ) {
                    sampleSize *= 2
                }
                val opts = BitmapFactory.Options().apply {
                    inSampleSize = sampleSize
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                val src = BitmapFactory.decodeFile(file.absolutePath, opts) ?: return null
                val rounded = roundCornerBitmap(src, targetW, targetH, cornerRadiusPx)
                if (rounded !== src) {
                    src.recycle()
                }
                rounded
            } catch (_: Throwable) {
                null
            }
        }

        private fun roundCornerBitmap(
            src: Bitmap,
            targetW: Int,
            targetH: Int,
            cornerRadiusPx: Float
        ): Bitmap {
            val out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val shader = BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)

            val scale = max(
                targetW.toFloat() / src.width.toFloat(),
                targetH.toFloat() / src.height.toFloat()
            )
            val dx = (targetW - src.width * scale) * 0.5f
            val dy = (targetH - src.height * scale) * 0.5f
            val matrix = Matrix().apply {
                setScale(scale, scale)
                postTranslate(dx, dy)
            }
            shader.setLocalMatrix(matrix)

            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                this.shader = shader
            }
            canvas.drawRoundRect(
                RectF(0f, 0f, targetW.toFloat(), targetH.toFloat()),
                cornerRadiusPx,
                cornerRadiusPx,
                paint
            )
            return out
        }
    }
}
