package com.dimitrisky.scooter_key

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.view.HapticFeedbackConstants
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Low-latency mechanical click/drag audio synthesizer (damped resonances
 * modeled after Glass Bench Magnetic) paired with continuous slide haptics.
 */
internal class TactileFeedback(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val sampleRate = 44100
    private val masterGain = 0.58
    private val motor = activity.getSystemService(Vibrator::class.java)
    private val audioManager = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val executor = Executors.newSingleThreadExecutor()

    // Android playback capture excludes the system touch-sound usage. Keep
    // these short effects on the media stream, separate from vibration.
    private val soundAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    private var lastTick = -1
    private var vibrating = false
    private val activeTracks = ArrayDeque<AudioTrack>(6)

    private data class Note(
        val hz: Double,
        val target: Double,
        val vol: Double,
        val decay: Double,
        val delay: Double = 0.0,
        val bend: Double = 0.009,
        val attack: Double = 0.001,
    )

    private val stagePcm by lazy {
        render(
            Note(375.0, 260.0, 0.60, 0.0056),
            Note(1410.0, 1357.0, 0.29, 0.0045),
            Note(3410.0, 2300.0, 0.053, 0.002),
        )
    }

    private val touchPcm by lazy {
        render(
            Note(225.0, 129.0, 0.72, 0.007, 0.0, 0.013),
            Note(575.0, 450.0, 0.092, 0.004),
        )
    }

    private val snapPcm by lazy {
        render(
            Note(1180.0, 815.0, 0.58, 0.0057, 0.0, 0.004),
            Note(2750.0, 2680.0, 0.123, 0.0041),
        )
    }

    private val landPcm by lazy {
        render(
            Note(251.0, 180.0, 0.69, 0.011, 0.0, 0.018),
            Note(519.0, 465.0, 0.33, 0.010),
            Note(3110.0, 2605.0, 0.094, 0.003),
        )
    }

    private val winPcm by lazy {
        render(
            Note(660.0, 659.25, 0.56, 0.108, 0.0, 0.08, 0.005),
            Note(989.0, 987.77, 0.48, 0.123, 0.055, 0.08, 0.005),
            Note(1320.0, 1318.51, 0.42, 0.151, 0.111, 0.08, 0.005),
        )
    }

    private val motorCues = setOf(
        "lock", "unlock", "deep_lock", "deep_unlock",
        "chime_lock", "chime_unlock", "magnet_lock", "magnet_unlock",
        "vault_lock", "vault_unlock", "shutter_lock", "shutter_unlock",
        "airlock_lock", "airlock_unlock", "marimba_lock", "marimba_unlock",
        "drop_lock", "drop_unlock", "fob_lock", "fob_unlock",
    )
    private val motorCache = HashMap<String, ShortArray>()

    // The bundled cues are canonical PCM16 mono WAVs from tool/motor_sounds.py.
    private fun motorPcm(name: String): ShortArray {
        val key = FlutterInjector.instance().flutterLoader()
            .getLookupKeyForAsset("assets/sounds/$name.wav")
        val wav = activity.assets.open(key).use { it.readBytes() }
        val samples = ByteBuffer.wrap(wav).order(ByteOrder.LITTLE_ENDIAN)
        require(samples.getInt(24) == sampleRate && samples.getInt(40) == wav.size - 44)
        samples.position(44)
        return ShortArray(samples.remaining() / 2).also { samples.asShortBuffer().get(it) }
    }

    private val tickCache = arrayOfNulls<ShortArray>(21)

    private fun tickPcm(step: Int): ShortArray {
        val clamped = step.coerceIn(0, 20)
        tickCache[clamped]?.let { return it }
        val hz = 1850.0 + clamped * 26.0
        val pcm = render(
            Note(397.0, 282.0, 0.51, 0.0034),
            Note(hz + 52.0, hz, 0.246, 0.0026),
            Note(5210.0, 4980.0, 0.134, 0.0021),
        )
        tickCache[clamped] = pcm
        return pcm
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "sound" -> {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?>
                val kind = args?.get("kind") as? String ?: "stage"
                val step = (args?.get("step") as? Number)?.toInt() ?: 0
                playSound(kind, step)
            }
            "slide" -> updateHaptic((call.arguments as? Number)?.toDouble() ?: 0.0)
            "confirmUnlock" -> updateHaptic(1.0, confirm = true)
            "stop" -> stopHaptic()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun playSound(kind: String, step: Int) {
        if (audioManager?.ringerMode == AudioManager.RINGER_MODE_SILENT) return
        executor.execute {
            val pcm = when (kind) {
                "touch" -> touchPcm
                "tick" -> tickPcm(step)
                "snap" -> snapPcm
                "land" -> landPcm
                "win" -> winPcm
                in motorCues -> runCatching { motorCache.getOrPut(kind) { motorPcm(kind) } }
                    .getOrNull() ?: return@execute
                else -> stagePcm
            }
            playPcm(pcm)
        }
    }

    private fun playPcm(pcm: ShortArray) {
        try {
            val byteLen = pcm.size * 2
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .build()
            val track = AudioTrack.Builder()
                .setAudioAttributes(soundAttributes)
                .setAudioFormat(format)
                .setBufferSizeInBytes(byteLen)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            track.write(pcm, 0, pcm.size)
            track.play()

            // Keep a small ring of active tracks so overlapping ticks ring cleanly.
            while (activeTracks.size >= 5) {
                val oldest = activeTracks.removeFirst()
                try {
                    oldest.stop()
                } catch (_: Throwable) {}
                oldest.release()
            }
            activeTracks.addLast(track)
        } catch (_: Throwable) {
            /* Ignore audio subsystem errors on devices without output */
        }
    }

    private fun render(vararg notes: Note): ShortArray {
        val totalSeconds = notes.maxOf { it.delay + it.attack + it.decay * 8.0 }
        // Leave a silent tail on the shortest clicks. A static track that
        // ends in one or two mixer periods can disappear from playback capture.
        // The attack still starts at sample zero.
        val totalSamples = max(sampleRate / 10, (totalSeconds * sampleRate).roundToInt())
        val mix = DoubleArray(totalSamples)
        for (n in notes) {
            val startIdx = (n.delay * sampleRate).roundToInt()
            val noteSamples = ((n.attack + n.decay * 8.0) * sampleRate).roundToInt()
            var phase = 0.0
            val ratio = n.target / n.hz
            for (i in 0 until noteSamples) {
                val idx = startIdx + i
                if (idx >= totalSamples) break
                val t = i.toDouble() / sampleRate
                val freq = if (t < n.bend && n.bend > 0.0) {
                    n.hz * ratio.pow(t / n.bend)
                } else {
                    n.target
                }
                val env = if (t < n.attack && n.attack > 0.0) {
                    n.vol * (t / n.attack)
                } else {
                    n.vol * exp(-(t - n.attack) / n.decay)
                }
                mix[idx] += sin(phase) * env * masterGain
                phase += 2.0 * PI * freq / sampleRate
            }
        }
        return ShortArray(totalSamples) { i ->
            val v = min(1.0, max(-1.0, mix[i]))
            (v * Short.MAX_VALUE).roundToInt().toShort()
        }
    }

    private fun updateHaptic(progress: Double, confirm: Boolean = false) {
        val view = activity.window.decorView
        if (!view.isHapticFeedbackEnabled || motor == null) return
        if (Build.VERSION.SDK_INT < 26 || !motor.hasAmplitudeControl()) {
            val tick = (progress * 12).toInt()
            if (confirm) view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            else if (tick != lastTick) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            lastTick = tick
            return
        }
        if (Build.VERSION.SDK_INT < 33 && Settings.System.getInt(
                activity.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1
            ) == 0
        ) return

        val strength = (28 + 170 * progress * progress).toInt().coerceIn(1, 255)
        val effect = if (confirm) {
            VibrationEffect.createWaveform(
                longArrayOf(22, 24, 27, 24, 42, 16),
                intArrayOf(72, 138, 194, 0, 255, 92),
                -1
            )
        } else {
            VibrationEffect.createWaveform(
                longArrayOf(50, 20, 15),
                intArrayOf(strength, max(1, strength / 2), max(1, strength / 4)),
                -1
            )
        }
        if (Build.VERSION.SDK_INT >= 33) {
            motor.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            @Suppress("DEPRECATION")
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            @Suppress("DEPRECATION")
            motor.vibrate(effect, attrs)
        }
        vibrating = !confirm
    }

    private fun stopHaptic() {
        if (vibrating) motor?.cancel()
        lastTick = -1
        vibrating = false
    }

    fun dispose() {
        stopHaptic()
        executor.execute {
            while (activeTracks.isNotEmpty()) {
                val track = activeTracks.removeFirst()
                try {
                    track.stop()
                } catch (_: Throwable) {}
                track.release()
            }
        }
        executor.shutdown()
    }
}
