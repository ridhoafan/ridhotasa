package com.ridhotasa.ridhotasa

import android.Manifest
import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Rational
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var audioRouteHelper: AudioRouteHelper? = null
    private var videoCallPipEnabled: Boolean = false
    private var pendingBeRealResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        captureLaunchIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureLaunchIntent(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (videoCallPipEnabled && !isInPictureInPictureMode) {
            tryEnterPipMode()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        NativeEventDispatcher.emit(
            mapOf(
                "event" to "pip_mode_changed",
                "in_pip" to isInPictureInPictureMode
            )
        )
    }

    private fun buildPipParams(autoEnter: Boolean = videoCallPipEnabled): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun tryEnterPipMode(): Boolean {
        return try {
            if (!packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
                return false
            }
            enterPictureInPictureMode(buildPipParams())
        } catch (_: Throwable) {
            false
        }
    }

    private fun captureLaunchIntent(intent: Intent?) {
        if (intent == null) return
        try {
            val action = intent.getStringExtra("action")
            val uriString = intent.data?.toString()
            if (action == null && uriString == null) return

            val payload = mutableMapOf<String, Any>()
            if (action != null) payload["action"] = action
            if (uriString != null) payload["uri"] = uriString
            intent.getStringExtra("call_id")?.let { payload["call_id"] = it }
            intent.getStringExtra("partner_name")?.let { payload["partner_name"] = it }
            intent.getStringExtra("mode")?.let { payload["mode"] = it }
            intent.getStringExtra("channel_id")?.let { payload["channel_id"] = it }

            if (action == "accept_call") {
                NotificationHelper.dismissIncomingCall(this)
                NativeEventDispatcher.emit(
                    mapOf(
                        "event" to "call_action_accept",
                        "call_id" to (payload["call_id"] ?: ""),
                        "mode" to (payload["mode"] ?: "voice")
                    )
                )
            } else if (action == "open_room" || uriString?.contains("open/room") == true) {
                NativeEventDispatcher.emit(mapOf("event" to "call_action_open_room"))
            } else if (action == "open_memories" || uriString?.contains("open/memories") == true) {
                NativeEventDispatcher.emit(mapOf("event" to "widget_action_open_memories"))
            } else if (action == "open_locket" || uriString?.contains("open/locket") == true) {
                NativeEventDispatcher.emit(mapOf("event" to "widget_action_open_locket"))
            } else if (action == "open_bereal" || uriString?.contains("open/bereal") == true) {
                NativeEventDispatcher.emit(mapOf("event" to "notif_action_open_bereal"))
            } else if (action == "open_chat") {
                NativeEventDispatcher.emit(
                    mapOf(
                        "event" to "notif_action_open_chat",
                        "channel_id" to (payload["channel_id"] ?: "obrolan")
                    )
                )
            }

            NativeEventDispatcher.setPendingLaunch(payload)
        } catch (_: Throwable) {
            // Never crash on malformed external/widget launch intents.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audioRouteHelper = AudioRouteHelper(applicationContext)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            EVENT_CHANNEL
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                NativeEventDispatcher.attach(events)
            }

            override fun onCancel(arguments: Any?) {
                NativeEventDispatcher.attach(null)
            }
        })

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            METHOD_CHANNEL
        ).setMethodCallHandler { call, result ->
            handleMethodCall(call, result)
        }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startCallForegroundService", "updateCallForegroundService" -> {
                val intent = Intent(this, CallForegroundService::class.java).apply {
                    action = if (call.method == "startCallForegroundService") {
                        CallForegroundService.ACTION_START
                    } else {
                        CallForegroundService.ACTION_UPDATE
                    }
                    putExtra(
                        CallForegroundService.EXTRA_PARTNER_NAME,
                        call.argument<String>("partner_name") ?: "Ruang Berdua"
                    )
                    putExtra(
                        CallForegroundService.EXTRA_IS_MUTED,
                        call.argument<Boolean>("is_muted") ?: false
                    )
                    putExtra(
                        CallForegroundService.EXTRA_SLEEP_MODE,
                        call.argument<Boolean>("sleep_mode") ?: false
                    )
                }
                ContextCompat.startForegroundService(this, intent)
                result.success(true)
            }

            "stopCallForegroundService" -> {
                val intent = Intent(this, CallForegroundService::class.java).apply {
                    action = CallForegroundService.ACTION_STOP
                }
                startService(intent)
                result.success(true)
            }

            "showIncomingCallNotification" -> {
                NotificationHelper.showIncomingCall(
                    this,
                    call.argument<String>("call_id") ?: "",
                    call.argument<String>("partner_name") ?: "Pasanganmu",
                    call.argument<String>("mode") ?: "voice",
                    call.argument<String>("ringtone_preset")
                )
                result.success(true)
            }

            "dismissIncomingCallNotification" -> {
                NotificationHelper.dismissIncomingCall(this)
                result.success(true)
            }

            "configureNotifications" -> {
                NotificationHelper.savePreferences(
                    this,
                    call.argument<String>("chat_sound_preset"),
                    call.argument<String>("ringtone_preset"),
                    call.argument<Boolean>("vibration_enabled")
                )
                result.success(true)
            }

            "setRealtimeKeepAliveEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                try {
                    val intent = Intent(this, RealtimeKeepAliveService::class.java).apply {
                        action = if (enabled) {
                            RealtimeKeepAliveService.ACTION_START
                        } else {
                            RealtimeKeepAliveService.ACTION_STOP
                        }
                    }
                    if (enabled) {
                        ContextCompat.startForegroundService(this, intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                } catch (_: Throwable) {
                    result.success(false)
                }
            }

            "showChatNotification" -> {
                NotificationHelper.showChatMessage(
                    this,
                    call.argument<String>("channel_id") ?: "obrolan",
                    call.argument<String>("channel_name") ?: "obrolan",
                    call.argument<String>("sender_name") ?: "Pasanganmu",
                    call.argument<String>("body") ?: "Pesan baru",
                    call.argument<String>("sound_preset"),
                    call.argument<Boolean>("vibrate")
                )
                result.success(true)
            }

            "clearChatNotifications" -> {
                NotificationHelper.clearChatNotifications(
                    this,
                    call.argument<String>("channel_id") ?: "obrolan"
                )
                result.success(true)
            }

            "showKangenNotification" -> {
                NotificationHelper.showKangen(
                    this,
                    call.argument<String>("sender_name") ?: "Pasanganmu",
                    call.argument<String>("message") ?: "Kangen nih~",
                    call.argument<Boolean>("vibrate")
                )
                result.success(true)
            }

            "showLocketNotification" -> {
                NotificationHelper.showLocketPhoto(
                    this,
                    call.argument<String>("sender_name") ?: "Pasanganmu",
                    call.argument<String>("caption") ?: "",
                    call.argument<String>("thumb_path"),
                    call.argument<Boolean>("vibrate")
                )
                result.success(true)
            }

            "showBeRealPromptNotification" -> {
                NotificationHelper.showBeRealPrompt(
                    this,
                    call.argument<String>("sender_name") ?: "Pasanganmu",
                    call.argument<String>("message") ?: "Waktunya BeReal berdua! Foto sekarang yuk",
                    call.argument<Boolean>("vibrate")
                )
                result.success(true)
            }

            "openBeRealCamera" -> {
                if (pendingBeRealResult != null) {
                    result.error("BUSY", "BeReal camera already open", null)
                    return
                }
                pendingBeRealResult = result
                val intent = Intent(this, BeRealCameraActivity::class.java)
                @Suppress("DEPRECATION")
                startActivityForResult(intent, REQ_BEREAL_CAMERA)
            }

            "setSleepWakeLock" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                val intent = Intent(this, CallForegroundService::class.java).apply {
                    action = CallForegroundService.ACTION_SET_WAKELOCK
                    putExtra(CallForegroundService.EXTRA_WAKELOCK_ENABLED, enabled)
                }
                startService(intent)
                result.success(true)
            }

            "startScreenShareService" -> {
                val intent = Intent(this, ScreenShareForegroundService::class.java).apply {
                    action = ScreenShareForegroundService.ACTION_START
                    putExtra(
                        ScreenShareForegroundService.EXTRA_TITLE,
                        call.argument<String>("title") ?: "Lagi berbagi layar di ridhotasa"
                    )
                    putExtra(
                        ScreenShareForegroundService.EXTRA_TEXT,
                        call.argument<String>("text") ?: "Ketuk untuk kembali ke Nobar"
                    )
                }
                ContextCompat.startForegroundService(this, intent)
                result.success(true)
            }

            "stopScreenShareService" -> {
                val intent = Intent(this, ScreenShareForegroundService::class.java).apply {
                    action = ScreenShareForegroundService.ACTION_STOP
                }
                startService(intent)
                result.success(true)
            }

            "setAudioCommunicationMode" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                audioRouteHelper?.setCommunicationMode(enabled)
                result.success(true)
            }

            "listAudioRoutes" -> {
                result.success(audioRouteHelper?.listAudioRoutes() ?: emptyMap<String, Any>())
            }

            "selectAudioOutput" -> {
                val id = call.argument<String>("id")
                val kind = call.argument<String>("kind")
                result.success(audioRouteHelper?.selectAudioOutput(id, kind) ?: false)
            }

            "isFcmConfigured" -> {
                val hasRes = resources.getIdentifier("google_app_id", "string", packageName) != 0
                result.success(BuildConfig.FCM_ENABLED && hasRes)
            }

            "getAndroidSurvivalStatus" -> {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val notifGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.POST_NOTIFICATIONS
                    ) == PackageManager.PERMISSION_GRANTED
                } else {
                    true
                }
                val fsiAllowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    nm.canUseFullScreenIntent()
                } else {
                    true
                }
                result.success(
                    mapOf(
                        "notifications_granted" to notifGranted,
                        "battery_optimization_ignored" to pm.isIgnoringBatteryOptimizations(packageName),
                        "full_screen_intent_allowed" to fsiAllowed,
                        "can_install_packages" to packageManager.canRequestPackageInstalls()
                    )
                )
            }

            "requestIgnoreBatteryOptimizations" -> {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                result.success(true)
            }

            "openFullScreenIntentSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                        data = Uri.parse("package:$packageName")
                    }
                    startActivity(intent)
                }
                result.success(true)
            }

            "canRequestPackageInstalls" -> {
                result.success(packageManager.canRequestPackageInstalls())
            }

            "openUnknownAppSourcesSettings" -> {
                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                result.success(true)
            }

            "installApkFromCache" -> {
                val apkPath = call.argument<String>("apk_path")
                if (apkPath.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                val file = File(apkPath)
                if (!file.exists()) {
                    result.success(false)
                    return
                }
                try {
                    val uri = FileProvider.getUriForFile(
                        this,
                        "$packageName.fileprovider",
                        file
                    )
                    val installIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(installIntent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("INSTALL_FAILED", e.message, null)
                }
            }

            "configureWidgetBackgroundSync" -> {
                val baseUrl = call.argument<String>("base_url") ?: ""
                val token = call.argument<String>("access_token") ?: ""
                getSharedPreferences(WidgetSyncWorker.CREDS_PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putString(WidgetSyncWorker.KEY_BASE_URL, baseUrl)
                    .putString(WidgetSyncWorker.KEY_ACCESS_TOKEN, token)
                    .apply()
                WidgetSyncWorker.schedulePeriodic(applicationContext)
                result.success(true)
            }

            "clearWidgetBackgroundSync" -> {
                getSharedPreferences(WidgetSyncWorker.CREDS_PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .clear()
                    .apply()
                WidgetSyncWorker.cancelAll(applicationContext)
                result.success(true)
            }

            "consumeInitialLaunchIntent" -> {
                result.success(NativeEventDispatcher.consumePendingLaunch())
            }

            "setVideoCallPipEnabled" -> {
                videoCallPipEnabled = call.argument<Boolean>("enabled") ?: false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    try {
                        if (packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) {
                            setPictureInPictureParams(buildPipParams(videoCallPipEnabled))
                        }
                    } catch (_: Throwable) {}
                }
                result.success(true)
            }

            "enterPipMode" -> {
                result.success(tryEnterPipMode())
            }

            "moveToBackground" -> {
                moveTaskToBack(true)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_BEREAL_CAMERA) {
            val cb = pendingBeRealResult
            pendingBeRealResult = null
            if (cb != null) {
                if (resultCode == RESULT_OK && data != null) {
                    cb.success(
                        mapOf(
                            "primary_path" to (data.getStringExtra(BeRealCameraActivity.EXTRA_PRIMARY_PATH) ?: ""),
                            "secondary_path" to (data.getStringExtra(BeRealCameraActivity.EXTRA_SECONDARY_PATH) ?: ""),
                            "swapped" to data.getBooleanExtra(BeRealCameraActivity.EXTRA_SWAPPED, false)
                        )
                    )
                } else {
                    cb.success(null)
                }
            }
        }
    }

    override fun onDestroy() {
        audioRouteHelper?.dispose()
        audioRouteHelper = null
        super.onDestroy()
    }

    companion object {
        private const val METHOD_CHANNEL = "com.ridhotasa.ridhotasa/native"
        private const val EVENT_CHANNEL = "com.ridhotasa.ridhotasa/native_events"
        private const val REQ_BEREAL_CAMERA = 4910
    }
}
