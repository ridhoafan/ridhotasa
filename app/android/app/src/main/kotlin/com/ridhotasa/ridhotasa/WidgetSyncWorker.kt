package com.ridhotasa.ridhotasa

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Lightweight native Kotlin WorkManager worker that refreshes the 4x2 LDR + Locket
 * widget directly from `GET /api/ldr/widget-snapshot` without booting a Flutter isolate.
 */
class WidgetSyncWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val creds = applicationContext.getSharedPreferences(CREDS_PREFS, Context.MODE_PRIVATE)
        val baseUrl = creds.getString(KEY_BASE_URL, "")?.trimEnd('/') ?: ""
        val token = creds.getString(KEY_ACCESS_TOKEN, "") ?: ""
        if (baseUrl.isBlank() || token.isBlank()) {
            return@withContext Result.success()
        }

        try {
            val conn = (URL("$baseUrl/api/ldr/widget-snapshot").openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("Accept", "application/json")
            }
            if (conn.responseCode != 200) {
                conn.disconnect()
                return@withContext Result.retry()
            }
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            conn.disconnect()

            val json = JSONObject(body)
            val partner = json.optJSONObject("partner")
            val locket = json.optJSONObject("locket_photo")
            val streak = json.optJSONObject("locket_streak")
            val streakCurrent = streak?.optInt("current_days", 0) ?: 0
            val streakBothToday =
                (streak?.optBoolean("user1_sent_today", false) == true) &&
                    (streak?.optBoolean("user2_sent_today", false) == true)

            var localPhotoPath = ""
            var localSecondaryPath = ""
            if (locket != null) {
                val photoUrl = locket.optString("thumb_url").ifBlank { locket.optString("url") }
                if (photoUrl.isNotBlank()) {
                    val fullUrl = if (photoUrl.startsWith("http")) photoUrl else "$baseUrl$photoUrl"
                    localPhotoPath = downloadLocketThumbnail(fullUrl, token, "locket_latest.jpg") ?: ""
                }
                val secUrl = locket.optString("secondary_thumb_url")
                    .ifBlank { locket.optString("secondary_url") }
                if (secUrl.isNotBlank()) {
                    val fullSecUrl = if (secUrl.startsWith("http")) secUrl else "$baseUrl$secUrl"
                    localSecondaryPath =
                        downloadLocketThumbnail(fullSecUrl, token, "locket_secondary_latest.jpg") ?: ""
                }
            }

            val widgetPrefs = applicationContext.getSharedPreferences(
                RidhotasaWidgetProvider.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            widgetPrefs.edit().apply {
                putString("partner_name", partner?.optString("display_name", "ridhotasa") ?: "ridhotasa")
                putString("status_preset", partner?.optString("status_preset", "offline") ?: "offline")
                putString("status_text", partner?.optString("status_text", "") ?: "")
                putString("partner_mood_emoji", partner?.optString("mood_emoji", "") ?: "")
                putString("partner_mood_label", partner?.optString("mood_label", "") ?: "")
                putBoolean("in_voice_room", json.optBoolean("in_voice_room", false))
                putString("pinned_note", json.optString("pinned_note", ""))
                putInt("day_count", json.optInt("day_count", 0))
                putLong("next_meetup_at", json.optLong("next_meetup_at", 0L))
                putString("next_meetup_label", json.optString("next_meetup_label", ""))
                putString("locket_caption", locket?.optString("caption", "") ?: "")
                if (localPhotoPath.isNotBlank()) {
                    putString("locket_photo_path", localPhotoPath)
                }
                putString("locket_secondary_photo_path", localSecondaryPath)
                putInt("streak_current", streakCurrent)
                putBoolean("streak_both_today", streakBothToday)
                apply()
            }

            RidhotasaWidgetProvider.updateAllWidgets(applicationContext)
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }

    private fun downloadLocketThumbnail(
        url: String,
        token: String,
        fileName: String = "locket_latest.jpg"
    ): String? {
        return try {
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 15_000
                setRequestProperty("Authorization", "Bearer $token")
            }
            if (conn.responseCode != 200) {
                conn.disconnect()
                return null
            }
            val dir = File(applicationContext.filesDir, "widget")
            if (!dir.exists()) dir.mkdirs()
            val out = File(dir, fileName)
            conn.inputStream.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
            conn.disconnect()
            out.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        const val CREDS_PREFS = "ridhotasa_widget_creds"
        const val KEY_BASE_URL = "base_url"
        const val KEY_ACCESS_TOKEN = "access_token"

        private const val PERIODIC_WORK_NAME = "ridhotasa_widget_periodic_sync"
        private const val ONESHOT_WORK_NAME = "ridhotasa_widget_oneshot_sync"

        fun schedulePeriodic(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .setRequiresBatteryNotLow(true)
                .build()
            val request = PeriodicWorkRequestBuilder<WidgetSyncWorker>(30, TimeUnit.MINUTES)
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                PERIODIC_WORK_NAME,
                ExistingPeriodicWorkPolicy.UPDATE,
                request
            )
        }

        fun enqueueOneShot(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val request = OneTimeWorkRequestBuilder<WidgetSyncWorker>()
                .setConstraints(constraints)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(
                ONESHOT_WORK_NAME,
                ExistingWorkPolicy.REPLACE,
                request
            )
        }

        fun cancelAll(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(PERIODIC_WORK_NAME)
            WorkManager.getInstance(context).cancelUniqueWork(ONESHOT_WORK_NAME)
        }
    }
}
