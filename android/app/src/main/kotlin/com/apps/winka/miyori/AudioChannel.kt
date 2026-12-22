package com.apps.winka.miyori

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * `miyori/audio`: borrows audio focus while a voice note, a video or the
 * recorder runs. The gain is transient, so a music app pauses and goes on by
 * itself when Miyori gives the focus back.
 */
class AudioChannel private constructor(context: Context, messenger: BinaryMessenger) :
    AudioManager.OnAudioFocusChangeListener {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val channel = MethodChannel(messenger, "miyori/audio")
    private var request: AudioFocusRequest? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    take()
                    result.success(null)
                }
                "give" -> {
                    give()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun take() {
        give()
        if (Build.VERSION.SDK_INT >= 26) {
            request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setOnAudioFocusChangeListener(this)
                .build()
                .also(audio::requestAudioFocus)
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(
                this,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
            )
        }
    }

    private fun give() {
        if (Build.VERSION.SDK_INT >= 26) {
            request?.let(audio::abandonAudioFocusRequest)
            request = null
        } else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(this)
        }
    }

    override fun onAudioFocusChange(change: Int) {
        if (change == AudioManager.AUDIOFOCUS_LOSS ||
            change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
        ) {
            channel.invokeMethod("lost", null)
        }
    }

    companion object {
        fun register(context: Context, messenger: BinaryMessenger) {
            AudioChannel(context.applicationContext, messenger)
        }
    }
}
