package com.ridhotasa.ridhotasa

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import java.util.concurrent.Executors

/**
 * Deterministic Android audio route controller for VoIP & Sleep-Call sessions.
 * Uses API 31+ `setCommunicationDevice` / `OnCommunicationDeviceChangedListener`
 * with clean API 26–30 Bluetooth SCO + speakerphone fallback.
 */
class AudioRouteHelper(private val context: Context) {
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var focusRequest: AudioFocusRequest? = null
    private var commListener: Any? = null
    private val callbackExecutor = Executors.newSingleThreadExecutor()

    fun setCommunicationMode(enabled: Boolean) {
        if (enabled) {
            requestVoiceAudioFocus()
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            registerCommunicationListener()
        } else {
            unregisterCommunicationListener()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            } else {
                @Suppress("DEPRECATION")
                audioManager.stopBluetoothSco()
                @Suppress("DEPRECATION")
                audioManager.isBluetoothScoOn = false
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = false
            }
            audioManager.mode = AudioManager.MODE_NORMAL
            abandonVoiceAudioFocus()
        }
    }

    fun listAudioRoutes(): Map<String, Any> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val devices = audioManager.availableCommunicationDevices
            val active = audioManager.communicationDevice
            val mapped = devices.mapNotNull { info ->
                val kind = mapDeviceKind(info.type) ?: return@mapNotNull null
                val label = info.productName?.toString()?.takeIf { it.isNotBlank() }
                    ?: defaultLabel(kind)
                mapOf(
                    "id" to info.id.toString(),
                    "kind" to kind,
                    "label" to label
                )
            }
            val activeId = active?.id?.toString() ?: mapped.firstOrNull()?.get("id") ?: "speaker"
            return mapOf(
                "devices" to mapped,
                "active_id" to activeId
            )
        }

        // API 26–30 fallback
        val list = mutableListOf(
            mapOf("id" to "speaker", "kind" to "speaker", "label" to "Speaker"),
            mapOf("id" to "earpiece", "kind" to "earpiece", "label" to "Earpiece")
        )
        val outDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        if (outDevices.any { isBluetoothType(it.type) }) {
            list.add(mapOf("id" to "bluetooth", "kind" to "bluetooth", "label" to "Bluetooth"))
        }
        if (outDevices.any { isWiredType(it.type) }) {
            list.add(mapOf("id" to "wired", "kind" to "wired", "label" to "Headset"))
        }
        @Suppress("DEPRECATION")
        val activeId = when {
            audioManager.isBluetoothScoOn -> "bluetooth"
            audioManager.isSpeakerphoneOn -> "speaker"
            else -> "earpiece"
        }
        return mapOf("devices" to list, "active_id" to activeId)
    }

    fun selectAudioOutput(id: String?, kind: String?): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val devices = audioManager.availableCommunicationDevices
            val target = devices.firstOrNull { it.id.toString() == id }
                ?: devices.firstOrNull { mapDeviceKind(it.type) == kind }
                ?: return false
            val ok = audioManager.setCommunicationDevice(target)
            if (ok) {
                NativeEventDispatcher.emit(mapOf("event" to "audio_route_changed"))
            }
            return ok
        }

        @Suppress("DEPRECATION")
        when (kind) {
            "bluetooth" -> {
                audioManager.isSpeakerphoneOn = false
                audioManager.startBluetoothSco()
                audioManager.isBluetoothScoOn = true
            }
            "speaker" -> {
                audioManager.stopBluetoothSco()
                audioManager.isBluetoothScoOn = false
                audioManager.isSpeakerphoneOn = true
            }
            else -> {
                audioManager.stopBluetoothSco()
                audioManager.isBluetoothScoOn = false
                audioManager.isSpeakerphoneOn = false
            }
        }
        NativeEventDispatcher.emit(mapOf("event" to "audio_route_changed"))
        return true
    }

    private fun requestVoiceAudioFocus() {
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attrs)
            .setAcceptsDelayedFocusGain(true)
            .setOnAudioFocusChangeListener {}
            .build()
        focusRequest = req
        audioManager.requestAudioFocus(req)
    }

    private fun abandonVoiceAudioFocus() {
        focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        focusRequest = null
    }

    private fun registerCommunicationListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && commListener == null) {
            val listener = AudioManager.OnCommunicationDeviceChangedListener {
                NativeEventDispatcher.emit(mapOf("event" to "audio_route_changed"))
            }
            commListener = listener
            audioManager.addOnCommunicationDeviceChangedListener(callbackExecutor, listener)
        }
    }

    private fun unregisterCommunicationListener() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val listener = commListener as? AudioManager.OnCommunicationDeviceChangedListener
            if (listener != null) {
                audioManager.removeOnCommunicationDeviceChangedListener(listener)
                commListener = null
            }
        }
    }

    private fun mapDeviceKind(type: Int): String? = when {
        type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
        type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "earpiece"
        isBluetoothType(type) -> "bluetooth"
        isWiredType(type) -> "wired"
        else -> null
    }

    private fun isBluetoothType(type: Int): Boolean {
        if (type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO || type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (type == AudioDeviceInfo.TYPE_BLE_HEADSET || type == AudioDeviceInfo.TYPE_BLE_SPEAKER)
        ) {
            return true
        }
        return false
    }

    private fun isWiredType(type: Int): Boolean =
        type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_DEVICE

    private fun defaultLabel(kind: String): String = when (kind) {
        "speaker" -> "Speaker"
        "earpiece" -> "Earpiece"
        "bluetooth" -> "Bluetooth"
        "wired" -> "Headset"
        else -> "Audio"
    }

    fun dispose() {
        unregisterCommunicationListener()
        callbackExecutor.shutdownNow()
    }
}
