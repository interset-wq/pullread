package com.intersetwq.pullread

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/// Native text-to-speech service backing the reader's read-aloud bar.
///
/// The utterance queue lives in a mediaPlayback foreground service (with a
/// partial wake lock and notification pause/resume/stop actions) so narration
/// continues while the screen is off or the app is backgrounded. Dart sends
/// the extracted text segments once and receives progress/state callbacks.
class ReadAloudService : Service() {
    private var tts: TextToSpeech? = null
    private var initialized = false
    private var pendingStart = false
    private var segments: List<String> = emptyList()
    private var currentIndex = 0
    private var rate = 1.0f
    private var language = ""
    private var state = "stopped"
    private var labels = ReadAloudLabels()
    private var wakeLock: PowerManager.WakeLock? = null
    private var foregroundStarted = false
    private var generation = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: return START_NOT_STICKY
        when (action) {
            ACTION_START -> handleStart(intent)
            ACTION_PAUSE -> handlePause()
            ACTION_RESUME -> handleResume()
            ACTION_SET_RATE -> handleSetRate(intent)
            ACTION_STOP -> {
                stopPlayback(emitStopped = true)
                return START_NOT_STICKY
            }
            else -> return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    private fun handleStart(intent: Intent) {
        val incoming =
            intent.getStringArrayListExtra(EXTRA_SEGMENTS)
                ?.filter { it.isNotBlank() }
                ?: emptyList()
        labels =
            ReadAloudLabels(
                title = intent.getStringExtra(EXTRA_TITLE) ?: "",
                notificationTitle = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE) ?: "",
                pausedLabel = intent.getStringExtra(EXTRA_PAUSED_LABEL) ?: "",
                pauseLabel = intent.getStringExtra(EXTRA_PAUSE_LABEL) ?: "",
                resumeLabel = intent.getStringExtra(EXTRA_RESUME_LABEL) ?: "",
                stopLabel = intent.getStringExtra(EXTRA_STOP_LABEL) ?: "",
                channelName = intent.getStringExtra(EXTRA_CHANNEL_NAME) ?: "",
            )
        state = "playing"
        // The system started this service with startForegroundService() and
        // requires startForeground() within a few seconds. Binding the TTS
        // engine can block the main thread on some ROMs, so enter the
        // foreground before touching TextToSpeech or validating segments.
        if (!startForegroundNotification()) return
        if (incoming.isEmpty()) {
            stopPlayback(emitStopped = false)
            return
        }
        generation += 1
        tts?.stop()
        segments = incoming
        currentIndex =
            intent.getIntExtra(EXTRA_START_INDEX, 0)
                .coerceIn(0, segments.lastIndex)
        rate = intent.getDoubleExtra(EXTRA_RATE, 1.0).toFloat().coerceIn(0.5f, 2.0f)
        language = intent.getStringExtra(EXTRA_LANGUAGE) ?: ""
        if (tts == null) {
            initTts()
        } else {
            configureTts()
        }
        if (initialized) {
            speakCurrent()
        } else {
            pendingStart = true
        }
    }

    private fun handlePause() {
        if (state != "playing") return
        state = "paused"
        pendingStart = false
        generation += 1
        tts?.stop()
        releaseWakeLock()
        updateNotification()
        emit("onState", mapOf("state" to "paused"))
    }

    private fun handleResume() {
        if (state != "paused") return
        state = "playing"
        generation += 1
        updateNotification()
        if (initialized) {
            speakCurrent()
        } else {
            pendingStart = true
        }
    }

    private fun handleSetRate(intent: Intent) {
        val next =
            intent.getDoubleExtra(EXTRA_RATE, rate.toDouble()).toFloat().coerceIn(0.5f, 2.0f)
        if (next == rate) return
        rate = next
        generation += 1
        tts?.setSpeechRate(rate)
        if (state == "playing" && initialized) {
            tts?.stop()
            speakCurrent()
        }
    }

    private fun initTts() {
        val engine =
            TextToSpeech(applicationContext) { status ->
                if (status != TextToSpeech.SUCCESS) {
                    fail("Text-to-speech is unavailable on this device")
                } else {
                    initialized = true
                    configureTts()
                    if (pendingStart || state == "playing") {
                        pendingStart = false
                        speakCurrent()
                    }
                }
            }
        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
        )
        engine.setOnUtteranceProgressListener(
            object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {
                    val (gen, index) = parseUtterance(utteranceId) ?: return
                    if (gen != generation || state != "playing" || index != currentIndex) return
                    acquireWakeLock()
                    updateNotification()
                    emit("onProgress", mapOf("index" to index))
                    emit("onState", mapOf("state" to "playing"))
                }

                override fun onDone(utteranceId: String?) {
                    val (gen, index) = parseUtterance(utteranceId) ?: return
                    if (gen != generation || state != "playing" || index != currentIndex) return
                    if (currentIndex + 1 < segments.size) {
                        currentIndex += 1
                        speakCurrent()
                    } else {
                        complete()
                    }
                }

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    if (state != "playing") return
                    fail("Text-to-speech failed")
                }

                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                    // Pause/restart paths update state before stopping TTS.
                }
            },
        )
        tts = engine
    }

    private fun configureTts() {
        val engine = tts ?: return
        engine.setSpeechRate(rate)
        val target =
            if (language.isNotBlank()) Locale.forLanguageTag(language) else Locale.getDefault()
        val result = engine.setLanguage(target)
        if (result == TextToSpeech.LANG_MISSING_DATA ||
            result == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            engine.setLanguage(Locale.getDefault())
        }
    }

    private fun speakCurrent() {
        if (!initialized) {
            pendingStart = true
            return
        }
        val engine = tts ?: return
        if (currentIndex !in segments.indices) {
            complete()
            return
        }
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f) }
        val utteranceId = "seg:$generation:$currentIndex"
        val status =
            try {
                engine.speak(segments[currentIndex], TextToSpeech.QUEUE_FLUSH, params, utteranceId)
            } catch (e: Exception) {
                fail(e.message ?: "Text-to-speech failed")
                return
            }
        if (status != TextToSpeech.SUCCESS) {
            fail("Text-to-speech failed to start")
        }
    }

    private fun complete() {
        val wasActive = state != "stopped"
        state = "stopped"
        releaseWakeLock()
        if (wasActive) emit("onState", mapOf("state" to "completed"))
        cleanup()
    }

    private fun fail(message: String) {
        state = "stopped"
        releaseWakeLock()
        emit("onError", mapOf("message" to message))
        cleanup()
    }

    private fun stopPlayback(emitStopped: Boolean) {
        val wasActive = state != "stopped"
        state = "stopped"
        tts?.stop()
        releaseWakeLock()
        if (emitStopped && wasActive) emit("onState", mapOf("state" to "stopped"))
        cleanup()
    }

    private fun cleanup() {
        pendingStart = false
        foregroundStarted = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun startForegroundNotification(): Boolean {
        if (foregroundStarted) return true
        val notification = buildNotification()
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            foregroundStarted = true
            true
        } catch (e: Exception) {
            fail("Could not start background read-aloud: ${e.message ?: "denied"}")
            false
        }
    }

    private fun updateNotification() {
        if (!foregroundStarted) return
        ensureChannel(applicationContext, labels.channelName)
        try {
            getSystemService(NotificationManager::class.java)
                .notify(NOTIFICATION_ID, buildNotification())
        } catch (e: Exception) {
            // Notification updates are best-effort.
        }
    }

    private fun buildNotification(): Notification {
        ensureChannel(applicationContext, labels.channelName)
        val title = labels.notificationTitle.ifEmpty { labels.title.ifEmpty { "PullRead" } }
        val paused = state == "paused"
        val builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(applicationContext, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(applicationContext).setPriority(Notification.PRIORITY_LOW)
            }
        builder
            .setSmallIcon(R.drawable.ic_stat_read_aloud)
            .setColor(0xFF1F6F54.toInt())
            .setContentTitle(title)
            .setContentText(
                if (paused) labels.pausedLabel.ifEmpty { "Paused" }
                else labels.title.ifEmpty { "Reading aloud" },
            )
            .setContentIntent(openAppIntent(applicationContext))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val toggleAction = if (paused) ACTION_RESUME else ACTION_PAUSE
        val toggleLabel =
            if (paused) labels.resumeLabel.ifEmpty { "Resume" }
            else labels.pauseLabel.ifEmpty { "Pause" }
        val toggleIcon =
            if (paused) android.R.drawable.ic_media_play
            else android.R.drawable.ic_media_pause
        builder.addAction(
            Notification.Action.Builder(
                Icon.createWithResource(applicationContext, toggleIcon),
                toggleLabel,
                servicePendingIntent(applicationContext, toggleAction, 11),
            ).build(),
        )
        builder.addAction(
            Notification.Action.Builder(
                Icon.createWithResource(
                    applicationContext,
                    android.R.drawable.ic_menu_close_clear_cancel,
                ),
                labels.stopLabel.ifEmpty { "Stop" },
                servicePendingIntent(applicationContext, ACTION_STOP, 12),
            ).build(),
        )
        return builder.build()
    }

    private fun acquireWakeLock() {
        if (wakeLock == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock =
                pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "pullread:read_aloud").apply {
                    setReferenceCounted(false)
                }
        }
        if (wakeLock?.isHeld != true) {
            try {
                wakeLock?.acquire()
            } catch (e: Exception) {
                // Ignore wake lock denial; audio may still continue.
            }
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (e: Exception) {
            // Ignore.
        }
    }

    override fun onDestroy() {
        state = "stopped"
        pendingStart = false
        releaseWakeLock()
        tts?.stop()
        tts?.shutdown()
        tts = null
        initialized = false
        if (foregroundStarted) {
            foregroundStarted = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
        super.onDestroy()
    }

    data class ReadAloudLabels(
        val title: String = "",
        val notificationTitle: String = "",
        val pausedLabel: String = "",
        val pauseLabel: String = "",
        val resumeLabel: String = "",
        val stopLabel: String = "",
        val channelName: String = "",
    )

    companion object {
        const val CHANNEL_ID = "pullread_read_aloud"
        const val NOTIFICATION_ID = 4201
        private const val ACTION_START = "com.intersetwq.pullread.action.TTS_START"
        private const val ACTION_PAUSE = "com.intersetwq.pullread.action.TTS_PAUSE"
        private const val ACTION_RESUME = "com.intersetwq.pullread.action.TTS_RESUME"
        private const val ACTION_STOP = "com.intersetwq.pullread.action.TTS_STOP"
        private const val ACTION_SET_RATE = "com.intersetwq.pullread.action.TTS_SET_RATE"
        private const val EXTRA_SEGMENTS = "segments"
        private const val EXTRA_START_INDEX = "startIndex"
        private const val EXTRA_RATE = "rate"
        private const val EXTRA_LANGUAGE = "language"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_NOTIFICATION_TITLE = "notificationTitle"
        private const val EXTRA_PAUSED_LABEL = "pausedLabel"
        private const val EXTRA_PAUSE_LABEL = "pauseLabel"
        private const val EXTRA_RESUME_LABEL = "resumeLabel"
        private const val EXTRA_STOP_LABEL = "stopLabel"
        private const val EXTRA_CHANNEL_NAME = "channelName"

        /// Callback installed by [ReadAloudBridge] while the Flutter engine lives.
        var events: ((String, Map<String, Any?>?) -> Unit)? = null

        fun start(
            context: Context,
            segments: List<String>,
            startIndex: Int,
            rate: Double,
            language: String,
            labels: ReadAloudLabels,
        ) {
            val app = context.applicationContext
            val intent =
                Intent(app, ReadAloudService::class.java).apply {
                    action = ACTION_START
                    putStringArrayListExtra(EXTRA_SEGMENTS, ArrayList(segments))
                    putExtra(EXTRA_START_INDEX, startIndex)
                    putExtra(EXTRA_RATE, rate)
                    putExtra(EXTRA_LANGUAGE, language)
                    putExtra(EXTRA_TITLE, labels.title)
                    putExtra(EXTRA_NOTIFICATION_TITLE, labels.notificationTitle)
                    putExtra(EXTRA_PAUSED_LABEL, labels.pausedLabel)
                    putExtra(EXTRA_PAUSE_LABEL, labels.pauseLabel)
                    putExtra(EXTRA_RESUME_LABEL, labels.resumeLabel)
                    putExtra(EXTRA_STOP_LABEL, labels.stopLabel)
                    putExtra(EXTRA_CHANNEL_NAME, labels.channelName)
                }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent)
            } else {
                app.startService(intent)
            }
        }

        fun pause(context: Context) {
            dispatch(context, ACTION_PAUSE)
        }

        fun resume(context: Context) {
            dispatch(context, ACTION_RESUME)
        }

        fun setRate(context: Context, rate: Double) {
            val intent =
                Intent(context.applicationContext, ReadAloudService::class.java).apply {
                    action = ACTION_SET_RATE
                    putExtra(EXTRA_RATE, rate)
                }
            try {
                context.applicationContext.startService(intent)
            } catch (e: Exception) {
                // Service is not running; nothing to update.
            }
        }

        fun stop(context: Context, notify: Boolean = true) {
            val app = context.applicationContext
            if (!notify) {
                try {
                    app.stopService(Intent(app, ReadAloudService::class.java))
                } catch (e: Exception) {
                    // Service already stopped.
                }
                return
            }
            val intent =
                Intent(app, ReadAloudService::class.java).apply {
                    action = ACTION_STOP
                }
            try {
                app.startService(intent)
            } catch (e: Exception) {
                // Service already stopped.
            }
        }

        private fun dispatch(context: Context, action: String) {
            val intent =
                Intent(context.applicationContext, ReadAloudService::class.java).apply {
                    this.action = action
                }
            try {
                context.applicationContext.startService(intent)
            } catch (e: Exception) {
                // Service is not running.
            }
        }

        private fun emit(method: String, args: Map<String, Any?>?) {
            try {
                events?.invoke(method, args)
            } catch (e: Exception) {
                // Flutter engine destroyed; ignore.
            }
        }

        private fun parseUtterance(utteranceId: String?): Pair<Int, Int>? {
            val parts = utteranceId?.split(':') ?: return null
            if (parts.size != 3 || parts[0] != "seg") return null
            val generation = parts[1].toIntOrNull() ?: return null
            val index = parts[2].toIntOrNull() ?: return null
            return generation to index
        }

        private fun ensureChannel(context: Context, rawName: String) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) != null) return
            val name = rawName.ifEmpty { "Read aloud" }
            val channel =
                NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_LOW).apply {
                    description = name
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            nm.createNotificationChannel(channel)
        }

        private fun openAppIntent(context: Context): PendingIntent {
            val intent =
                Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
            return PendingIntent.getActivity(
                context,
                21,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun servicePendingIntent(
            context: Context,
            action: String,
            requestCode: Int,
        ): PendingIntent {
            val intent =
                Intent(context, ReadAloudService::class.java).apply {
                    this.action = action
                }
            return PendingIntent.getService(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}

