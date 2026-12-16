// Copyright (c) 2026 Mostiiima / NYK555 (ported for NinebotDash)
// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Voice architecture ported from Mostiiima/NinebotDash-VoiceiOS (GPL-3.0).

package com.zyfzsi.ninebotdash.service

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnounceDensity
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnouncement
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnouncementPlanner
import java.util.ArrayDeque
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong

/**
 * Speaks the turn-by-turn lines produced by [VoiceAnnouncementPlanner] on Android.
 *
 * Mirrors iOS `VoiceNavigationManager`:
 * - Thread-safe planner access (background render thread `consume` vs UI/network lifecycle calls).
 * - Bounded 3-item priority queue with high-priority preemption.
 * - Utterance-ID-tracked transient ducking (`AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`) with 300 ms
 *   release debounce so back-to-back cues never flap music volume and interrupted utterances never
 *   prematurely release the active utterance's focus.
 */
class NavigationVoiceCoach(
    context: Context,
    private val onLog: ((String) -> Unit)? = null
) : TextToSpeech.OnInitListener {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val utteranceSeq = AtomicLong(0)
    private val plannerLock = Any()

    private var tts = TextToSpeech(appContext, this)
    @Volatile
    private var ready = false
    @Volatile
    private var initStatus: Int? = null
    private var pendingSampleOnReady = false
    private var isShutDown = false

    @Volatile
    var isEnabled: Boolean = false
        set(value) {
            field = value
            if (!value) clearQueue()
        }

    /** 0.3…1.0 relative to the media stream volume; hardware volume keys stay honored. */
    @Volatile
    var volume: Float = 0.8f
        set(value) {
            field = value.coerceIn(0.3f, 1.0f)
        }

    /**
     * Normalized rate matching iOS's `0.42…0.60` scale (where `0.50` == 1.0x normal speed).
     * Mapped via `rate * 2.0` (`0.84x…1.20x`) when applied to Android `TextToSpeech.setSpeechRate`.
     */
    @Volatile
    var speechRate: Float = 0.51f
        set(value) {
            field = value.coerceIn(0.42f, 0.60f)
            val androidRate = toAndroidTtsRate(field)
            if (ready) {
                mainHandler.post { runCatching { tts.setSpeechRate(androidRate) } }
            }
        }

    @Volatile
    var density: VoiceAnnounceDensity = VoiceAnnounceDensity.STANDARD
        set(value) {
            field = value
            synchronized(plannerLock) {
                planner.density = value
            }
        }

    private val planner = VoiceAnnouncementPlanner(density)
    private var sessionActive = false
    private var lastArrivalKey: String? = null

    // Accessed strictly on mainHandler:
    private val pendingQueue = ArrayDeque<VoiceAnnouncement>()
    private var currentSpeech: VoiceAnnouncement? = null
    private var activeUtteranceId: String? = null
    private var focusRequest: AudioFocusRequest? = null
    private val releaseFocusRunnable = Runnable { abandonAudioFocusNow() }

    companion object {
        private const val MAX_QUEUE_DEPTH = 3
        private const val FOCUS_RELEASE_DEBOUNCE_MS = 300L

        internal fun toAndroidTtsRate(normalizedRate: Float): Float =
            (normalizedRate * 2.0f).coerceIn(0.84f, 1.20f)
    }

    override fun onInit(status: Int) {
        mainHandler.post {
            if (isShutDown) return@post
            initStatus = status
            if (status != TextToSpeech.SUCCESS) {
                ready = false
                pendingSampleOnReady = false
                onLog?.invoke("系统 TTS 引擎初始化失败 (status=$status)，请检查系统「文字转语音」引擎设置")
                return@post
            }
            ready = true
            val engineName = runCatching { tts.defaultEngine }.getOrNull().orEmpty().ifBlank { "default" }
            var langCode = TextToSpeech.LANG_AVAILABLE
            runCatching {
                langCode = tts.setLanguage(Locale.SIMPLIFIED_CHINESE)
                tts.setSpeechRate(toAndroidTtsRate(speechRate))
                tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) = Unit
                    override fun onDone(utteranceId: String?) {
                        mainHandler.post { onUtteranceFinished(utteranceId) }
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {
                        onLog?.invoke("TTS 播报出错 (id=${utteranceId ?: "unknown"})")
                        mainHandler.post { onUtteranceFinished(utteranceId) }
                    }

                    override fun onError(utteranceId: String?, errorCode: Int) {
                        onLog?.invoke("TTS 播报出错 (code=$errorCode)")
                        mainHandler.post { onUtteranceFinished(utteranceId) }
                    }
                })
            }
            if (langCode == TextToSpeech.LANG_MISSING_DATA || langCode == TextToSpeech.LANG_NOT_SUPPORTED) {
                onLog?.invoke("系统 TTS 引擎已就绪 ($engineName)，但中文语音包不可用 (code=$langCode)")
            } else {
                onLog?.invoke("系统 TTS 引擎已就绪 ($engineName)")
            }
            if (pendingSampleOnReady && isEnabled && ready) {
                pendingSampleOnReady = false
                enqueueOnMain(VoiceAnnouncementPlanner.sample())
            }
        }
    }

    /** Begins a voice session for a newly planned (or re-planned) route. */
    fun beginSession(destination: String, totalMeters: Double, isReroute: Boolean) {
        synchronized(plannerLock) {
            sessionActive = true
            lastArrivalKey = null
            planner.beginRoute()
        }
        if (!isEnabled) return
        val announcement = if (isReroute) {
            VoiceAnnouncementPlanner.rerouteSucceeded(destination)
        } else {
            VoiceAnnouncementPlanner.planningSucceeded(destination, totalMeters)
        }
        postEnqueue(announcement)
    }

    fun endSession(keepSpeaking: Boolean = false) {
        synchronized(plannerLock) {
            sessionActive = false
            lastArrivalKey = null
            planner.endRoute()
        }
        if (keepSpeaking) {
            mainHandler.post {
                pendingQueue.clear()
                if (activeUtteranceId == null) {
                    scheduleFocusRelease()
                }
            }
        } else {
            clearQueue()
        }
    }

    /** Feeds one HUD sample; the planner decides whether anything is due. */
    fun consume(hud: NavigationHUDState) {
        if (!isEnabled || hud.isDemoRoute) return
        val announcement = synchronized(plannerLock) {
            if (!sessionActive) return
            planner.plan(hud, System.currentTimeMillis() / 1000.0)
        } ?: return
        postEnqueue(announcement)
    }

    /** Announces arrival, keeping the line audible even as the session ends. */
    fun announceArrival(destination: String) {
        if (!isEnabled) return
        val shouldSpeak = synchronized(plannerLock) {
            if (!sessionActive) return
            val key = "${planner.epoch}|$destination"
            if (lastArrivalKey == key) return
            lastArrivalKey = key
            true
        }
        if (shouldSpeak) {
            postEnqueue(VoiceAnnouncementPlanner.arrived())
        }
    }

    /** Short preview used by the settings screen's "试听播报" button. */
    fun playSample() {
        if (!isEnabled) return
        mainHandler.post {
            if (!isEnabled) return@post
            if (ready) {
                enqueueOnMain(VoiceAnnouncementPlanner.sample())
                return@post
            }
            val status = initStatus
            if (status == null) {
                pendingSampleOnReady = true
                onLog?.invoke("TTS 引擎正在初始化，就绪后自动试听播报…")
            } else {
                pendingSampleOnReady = true
                initStatus = null
                onLog?.invoke("TTS 引擎此前初始化失败 (status=$status)，正在重新初始化并试听…")
                runCatching { tts.shutdown() }
                tts = TextToSpeech(appContext, this)
            }
        }
    }

    fun shutdown() {
        isEnabled = false
        ready = false
        mainHandler.post {
            isShutDown = true
            mainHandler.removeCallbacks(releaseFocusRunnable)
            pendingSampleOnReady = false
            pendingQueue.clear()
            currentSpeech = null
            activeUtteranceId = null
            abandonAudioFocusNow()
            runCatching { tts.stop() }
            runCatching { tts.shutdown() }
        }
    }

    private fun postEnqueue(announcement: VoiceAnnouncement) {
        mainHandler.post {
            if (!isEnabled || !ready) return@post
            enqueueOnMain(announcement)
        }
    }

    private fun enqueueOnMain(announcement: VoiceAnnouncement) {
        val text = announcement.text.trim()
        if (text.isEmpty()) return
        val item = announcement.copy(text = text)

        val current = currentSpeech
        if (current != null && item.isPriority && !current.isPriority) {
            pendingQueue.removeAll { !it.isPriority }
            startSpeechOnMain(item)
            return
        }
        if (activeUtteranceId == null) {
            startSpeechOnMain(item)
            return
        }
        if (pendingQueue.size >= MAX_QUEUE_DEPTH) {
            if (item.isPriority) {
                pendingQueue.removeAll { !it.isPriority }
            }
            while (pendingQueue.size >= MAX_QUEUE_DEPTH) {
                pendingQueue.removeFirst()
            }
        }
        pendingQueue.addLast(item)
    }

    private fun startSpeechOnMain(item: VoiceAnnouncement) {
        mainHandler.removeCallbacks(releaseFocusRunnable)
        if (!ensureAudioFocus()) return
        val id = "ninebot-nav-voice-${utteranceSeq.incrementAndGet()}"
        currentSpeech = item
        activeUtteranceId = id
        val params = Bundle().apply {
            putString(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_MUSIC.toString())
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume)
        }
        val ok = runCatching {
            tts.setSpeechRate(toAndroidTtsRate(speechRate))
            tts.speak(item.text, TextToSpeech.QUEUE_FLUSH, params, id) == TextToSpeech.SUCCESS
        }.getOrDefault(false)
        if (!ok) {
            currentSpeech = null
            activeUtteranceId = null
            scheduleFocusRelease()
        }
    }

    private fun onUtteranceFinished(utteranceId: String?) {
        if (utteranceId == null || utteranceId != activeUtteranceId) return
        currentSpeech = null
        activeUtteranceId = null
        val next = pendingQueue.pollFirst()
        if (next != null && isEnabled && ready) {
            startSpeechOnMain(next)
            return
        }
        scheduleFocusRelease()
    }

    private fun clearQueue() {
        mainHandler.post {
            pendingQueue.clear()
            currentSpeech = null
            activeUtteranceId = null
            runCatching { tts.stop() }
            scheduleFocusRelease()
        }
    }

    private fun ensureAudioFocus(): Boolean {
        if (focusRequest != null) return true
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attrs)
            .setOnAudioFocusChangeListener { }
            .build()
        val granted = runCatching {
            audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }.getOrDefault(false)
        if (granted) {
            focusRequest = request
        }
        return granted
    }

    private fun scheduleFocusRelease() {
        mainHandler.removeCallbacks(releaseFocusRunnable)
        mainHandler.postDelayed(releaseFocusRunnable, FOCUS_RELEASE_DEBOUNCE_MS)
    }

    private fun abandonAudioFocusNow() {
        focusRequest?.let { request ->
            runCatching { audioManager.abandonAudioFocusRequest(request) }
        }
        focusRequest = null
    }
}
