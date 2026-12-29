package com.intersetwq.pullread

import android.view.ActionMode
import android.view.Menu
import android.view.MenuItem
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Adds PullRead's annotation actions to Android's native text-selection
 * ActionMode. The WebView keeps its system menu (Copy/Share/Select all and
 * any OEM/translation/AI items); PullRead's own actions live in the same
 * toolbar instead of drawing a second floating bar underneath it.
 */
class SelectionMenuBridge {
    private var channel: MethodChannel? = null
    private var enabled = false
    private var highlightLabel = "Highlight"
    private var noteLabel = "Note"
    private var explainLabel = ""
    private var activeMode: ActionMode? = null

    fun attach(messenger: BinaryMessenger) {
        val methodChannel = MethodChannel(messenger, CHANNEL)
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> {
                    enabled = call.argument<Boolean>("enabled") ?: false
                    call.argument<String>("highlight")?.takeIf { it.isNotBlank() }?.let {
                        highlightLabel = it
                    }
                    call.argument<String>("note")?.takeIf { it.isNotBlank() }?.let {
                        noteLabel = it
                    }
                    explainLabel = call.argument<String>("explain")?.trim() ?: ""
                    if (!enabled) finishActiveMode()
                    result.success(true)
                }
                "finish" -> {
                    finishActiveMode()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        finishActiveMode()
    }

    fun attachToMode(mode: ActionMode): Boolean {
        if (!enabled) return false
        activeMode = mode
        return inject(mode, mode.menu)
    }

    fun onModeFinished(mode: ActionMode) {
        if (activeMode === mode) activeMode = null
    }

    private fun inject(mode: ActionMode, menu: Menu): Boolean {
        if (!enabled) return false
        activeMode = mode
        var changed = false
        if (explainLabel.isNotEmpty() && menu.findItem(MENU_ID_EXPLAIN) == null) {
            val item = menu.add(Menu.NONE, MENU_ID_EXPLAIN, 0, explainLabel)
            item.setShowAsAction(
                MenuItem.SHOW_AS_ACTION_ALWAYS or MenuItem.SHOW_AS_ACTION_WITH_TEXT,
            )
            item.setOnMenuItemClickListener {
                onAction("explain")
            }
            changed = true
        }
        if (menu.findItem(MENU_ID_HIGHLIGHT) == null) {
            val item = menu.add(Menu.NONE, MENU_ID_HIGHLIGHT, 0, highlightLabel)
            item.setShowAsAction(
                MenuItem.SHOW_AS_ACTION_ALWAYS or MenuItem.SHOW_AS_ACTION_WITH_TEXT,
            )
            item.setOnMenuItemClickListener {
                onAction("highlight")
            }
            changed = true
        }
        if (menu.findItem(MENU_ID_NOTE) == null) {
            val item = menu.add(Menu.NONE, MENU_ID_NOTE, 1, noteLabel)
            item.setShowAsAction(
                MenuItem.SHOW_AS_ACTION_ALWAYS or MenuItem.SHOW_AS_ACTION_WITH_TEXT,
            )
            item.setOnMenuItemClickListener {
                onAction("annotate")
            }
            changed = true
        }
        return changed
    }

    internal fun onAction(action: String): Boolean {
        if (!enabled) return false
        channel?.invokeMethod("action", action)
        return true
    }

    private fun finishActiveMode() {
        val mode = activeMode
        activeMode = null
        if (mode != null) {
            try {
                mode.finish()
            } catch (_: Exception) {
                // The system may already have dismissed the action mode.
            }
        }
    }

    companion object {
        private const val CHANNEL = "pullread/selection"
        private const val MENU_ID_EXPLAIN = 0x50520003
        private const val MENU_ID_HIGHLIGHT = 0x50520001
        private const val MENU_ID_NOTE = 0x50520002
    }
}
