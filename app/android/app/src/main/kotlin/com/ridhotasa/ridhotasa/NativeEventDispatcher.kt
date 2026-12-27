package com.ridhotasa.ridhotasa

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Thread-safe bridge emitting native Android events (CallStyle notification actions,
 * audio route changes, MediaProjection OS stop) back to Flutter's EventChannel.
 */
object NativeEventDispatcher {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var pendingLaunchPayload: Map<String, Any>? = null

    fun attach(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun emit(event: Map<String, Any>) {
        mainHandler.post {
            eventSink?.success(event)
        }
    }

    fun setPendingLaunch(payload: Map<String, Any>) {
        pendingLaunchPayload = payload
    }

    fun consumePendingLaunch(): Map<String, Any>? {
        val current = pendingLaunchPayload
        pendingLaunchPayload = null
        return current
    }
}
