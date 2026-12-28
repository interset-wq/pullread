package com.intersetwq.pullread

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Native side of PullRead's system integrations:
 * - launcher long-press shortcuts (Android 7.1+ dynamic shortcuts)
 * - home screen widget payload updates
 * - shortcut/widget action delivery to the Flutter shell
 */
class NativeIntegrationBridge(private val context: Context) {
    companion object {
        const val CHANNEL = "pullread/native"
        const val ACTION_SHORTCUT = "com.intersetwq.pullread.action.NATIVE_SHORTCUT"
        const val EXTRA_SHORTCUT_ID = "pullread_shortcut_id"

        @Volatile
        private var pendingAction: String? = null

        @Volatile
        private var channel: MethodChannel? = null

        private val mainHandler = Handler(Looper.getMainLooper())

        private fun extractAction(intent: Intent?): String? {
            if (intent == null || intent.action != ACTION_SHORTCUT) return null
            return intent.getStringExtra(EXTRA_SHORTCUT_ID)?.takeIf { it.isNotBlank() }
        }

        /** Cold start: keep the action until Flutter's HomePage consumes it. */
        fun storePending(intent: Intent?) {
            val action = extractAction(intent) ?: return
            pendingAction = action
        }

        /** Warm start (singleTop activity): deliver directly to Flutter. */
        fun dispatchWarm(intent: Intent?) {
            val action = extractAction(intent) ?: return
            pendingAction = action
            val activeChannel = channel ?: return
            mainHandler.post {
                try {
                    activeChannel.invokeMethod(
                        "onAction",
                        action,
                        object : MethodChannel.Result {
                            override fun success(result: Any?) {
                                if (pendingAction == action) pendingAction = null
                            }

                            override fun error(
                                errorCode: String,
                                errorMessage: String?,
                                errorDetails: Any?,
                            ) {
                                // Keep pendingAction so the next app start can retry.
                            }

                            override fun notImplemented() {
                                // Keep pendingAction so the next app start can retry.
                            }
                        },
                    )
                } catch (_: Exception) {
                    // Flutter engine not ready: pendingAction is consumed on next start.
                }
            }
        }
    }

    fun attach(messenger: BinaryMessenger) {
        val methodChannel = MethodChannel(messenger, CHANNEL)
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingAction" -> {
                    val action = pendingAction
                    pendingAction = null
                    result.success(action)
                }
                "setShortcuts" -> {
                    try {
                        val raw = call.argument<List<*>>("shortcuts") ?: emptyList<Any?>()
                        setShortcuts(raw)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("failed", e.message, null)
                    }
                }
                "updateWidget" -> {
                    try {
                        updateWidget(call.arguments as? Map<String, Any?> ?: emptyMap())
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setShortcuts(items: List<*>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val maxCount = manager.maxShortcutCountPerActivity.coerceAtLeast(1)
        val shortcuts = items.mapNotNull { rawItem ->
            val item = rawItem as? Map<*, *> ?: return@mapNotNull null
            val id = item["id"] as? String ?: return@mapNotNull null
            val label = (item["label"] as? String)?.trim().orEmpty()
            if (id.isBlank() || label.isEmpty()) return@mapNotNull null
            val description = (item["description"] as? String)?.trim().orEmpty()
            val intent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_SHORTCUT
                putExtra(EXTRA_SHORTCUT_ID, id)
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            ShortcutInfo.Builder(context, id)
                .setShortLabel(label)
                .setLongLabel(if (description.isEmpty()) label else description)
                .setIcon(Icon.createWithResource(context, shortcutIcon(id)))
                .setIntent(intent)
                .build()
        }.take(maxCount)
        manager.setDynamicShortcuts(shortcuts)
    }

    private fun shortcutIcon(id: String): Int = when (id) {
        "continue" -> R.drawable.ic_shortcut_continue
        "bookshelf" -> R.drawable.ic_shortcut_bookshelf
        "search" -> R.drawable.ic_shortcut_search
        "updates" -> R.drawable.ic_shortcut_updates
        else -> R.drawable.ic_shortcut_continue
    }

    private fun updateWidget(args: Map<String, Any?>) {
        val prefs = context.getSharedPreferences(PullReadWidgetProvider.PREFS, Context.MODE_PRIVATE)
        val progress = (args["progress"] as? Number)?.toDouble() ?: -1.0
        prefs.edit()
            .putString("header", args["header"] as? String ?: "")
            .putString("title", args["title"] as? String ?: "")
            .putString("subtitle", args["subtitle"] as? String ?: "")
            .putFloat("progress", progress.toFloat())
            .putString("action", args["action"] as? String ?: "continue")
            .putString("coverBase", args["coverBase"] as? String ?: "")
            .putString("coverSecond", args["coverSecond"] as? String ?: "")
            .putString("coverAccent", args["coverAccent"] as? String ?: "")
            .putString("coverInitial", args["coverInitial"] as? String ?: "")
            .putString("cta", args["cta"] as? String ?: "")
            .apply()
        PullReadWidgetProvider.updateAll(context)
    }
}
