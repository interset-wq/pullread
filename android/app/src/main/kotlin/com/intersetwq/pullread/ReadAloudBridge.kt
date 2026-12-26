package com.intersetwq.pullread

import android.app.Activity
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// `pullread/tts` method-channel bridge: forwards Dart read-aloud commands to
/// [ReadAloudService] and routes native progress/state events back to Dart.
class ReadAloudBridge(
    private val activity: Activity,
    private val onStartRequested: () -> Unit = {},
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        this.channel = channel
        ReadAloudService.events = { method, args ->
            mainHandler.post {
                try {
                    channel.invokeMethod(method, args)
                } catch (e: Exception) {
                    // Flutter engine detached: ignore.
                }
            }
        }
        channel.setMethodCallHandler(::handle)
    }

    fun dispose() {
        ReadAloudService.events = null
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> {
                    val rawSegments = call.argument<List<*>>("segments") ?: emptyList<Any?>()
                    val segments =
                        rawSegments.mapNotNull { it as? String }.filter { it.isNotBlank() }
                    if (segments.isEmpty()) {
                        result.error("bad_args", "segments must not be empty", null)
                        return
                    }
                    onStartRequested()
                    val labels =
                        ReadAloudService.ReadAloudLabels(
                            title = call.argument<String>("title") ?: "",
                            notificationTitle =
                                call.argument<String>("notificationTitle") ?: "",
                            pausedLabel = call.argument<String>("pausedLabel") ?: "",
                            pauseLabel = call.argument<String>("pauseLabel") ?: "",
                            resumeLabel = call.argument<String>("resumeLabel") ?: "",
                            stopLabel = call.argument<String>("stopLabel") ?: "",
                            channelName = call.argument<String>("channelName") ?: "",
                        )
                    val startIndex = call.argument<Int>("startIndex") ?: 0
                    val rate = (call.argument<Number>("rate") ?: 1.0).toDouble()
                    val language = call.argument<String>("language") ?: ""
                    ReadAloudService.start(
                        activity,
                        segments,
                        startIndex.coerceIn(0, segments.lastIndex),
                        rate.coerceIn(0.5, 2.0),
                        language,
                        labels,
                    )
                    result.success(true)
                }
                "pause" -> {
                    ReadAloudService.pause(activity)
                    result.success(true)
                }
                "resume" -> {
                    ReadAloudService.resume(activity)
                    result.success(true)
                }
                "stop" -> {
                    ReadAloudService.stop(activity)
                    result.success(true)
                }
                "setRate" -> {
                    val rate = (call.argument<Number>("rate") ?: 1.0).toDouble()
                    ReadAloudService.setRate(activity, rate.coerceIn(0.5, 2.0))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("failed", e.message ?: "Read aloud failed", null)
        }
    }

    companion object {
        const val CHANNEL = "pullread/tts"
    }
}
