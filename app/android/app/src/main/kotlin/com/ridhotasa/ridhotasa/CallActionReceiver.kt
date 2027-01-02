package com.ridhotasa.ridhotasa

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Handles CallStyle notification button taps (Mute, Hangup, Decline) without
 * requiring an Activity launch.
 */
class CallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_MUTE_TOGGLE -> {
                NativeEventDispatcher.emit(mapOf("event" to "call_action_mute"))
            }
            ACTION_HANGUP -> {
                val stopIntent = Intent(context, CallForegroundService::class.java).apply {
                    action = CallForegroundService.ACTION_STOP
                }
                context.startService(stopIntent)
                NativeEventDispatcher.emit(mapOf("event" to "call_action_hangup"))
            }
            ACTION_DECLINE -> {
                NotificationHelper.dismissIncomingCall(context)
                CallForegroundService.dismissIncomingCallNotification(context)
                val callId = intent.getStringExtra("call_id") ?: ""
                NativeEventDispatcher.emit(
                    mapOf(
                        "event" to "call_action_decline",
                        "call_id" to callId
                    )
                )
            }
        }
    }

    companion object {
        const val ACTION_MUTE_TOGGLE = "com.ridhotasa.ridhotasa.action.CALL_MUTE_TOGGLE"
        const val ACTION_HANGUP = "com.ridhotasa.ridhotasa.action.CALL_HANGUP"
        const val ACTION_DECLINE = "com.ridhotasa.ridhotasa.action.CALL_DECLINE"
    }
}
