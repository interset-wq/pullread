package com.intersetwq.pullread

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.ArrayDeque
import java.util.UUID
import java.util.concurrent.Executors

/// Receives one shared/opened Markdown, plain text, notebook or HTML file and copies it
/// into the app cache so Dart can validate and open it as a temporary reader.
class LooseFileInbox(private val activity: MainActivity) {
    companion object {
        const val CHANNEL = "pullread/loose_file"
        const val MAX_BYTES = 20L * 1024L * 1024L
    }

    private data class PendingShare(
        val uri: Uri? = null,
        val error: String? = null,
        val mimeType: String? = null,
    )

    private class TooLargeException : Exception()

    private val pending = ArrayDeque<PendingShare>()
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingFile" -> deliverNext(result)
                else -> result.notImplemented()
            }
        }
    }

    fun handleIntent(intent: Intent?) {
        if (intent == null) return
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        val action = intent.action
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return
        val uris = extractUris(intent)
        if (uris.isEmpty()) return
        if (uris.size > 1) {
            pending.add(PendingShare(error = "multiple"))
        } else {
            pending.add(PendingShare(uri = uris[0], mimeType = intent.type))
        }
        notifyDart()
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        mainHandler.removeCallbacksAndMessages(null)
        executor.shutdownNow()
    }

    @Suppress("DEPRECATION")
    private fun extractUris(intent: Intent): List<Uri> {
        when (intent.action) {
            Intent.ACTION_VIEW -> return listOfNotNull(intent.data)
            Intent.ACTION_SEND -> {
                val extra = intent.extras?.get(Intent.EXTRA_STREAM)
                if (extra is Uri) return listOf(extra)
                if (extra is Collection<*>) return extra.filterIsInstance<Uri>()
                val clip = intent.clipData
                if (clip != null && clip.itemCount > 0) {
                    val out = mutableListOf<Uri>()
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i).uri?.let { out.add(it) }
                    }
                    return out
                }
            }
        }
        return emptyList()
    }

    private fun notifyDart() {
        val ch = channel ?: return
        mainHandler.post {
            try {
                ch.invokeMethod("fileAvailable", null)
            } catch (_: Exception) {
                // The pending item remains queued until Dart drains it.
            }
        }
    }

    private fun deliverNext(result: MethodChannel.Result) {
        val item = pending.pollFirst()
        if (item == null) {
            result.success(null)
            return
        }
        val error = item.error
        if (error != null) {
            result.success(mapOf("error" to error))
            return
        }
        val uri = item.uri
        if (uri == null) {
            result.success(
                mapOf("error" to "read_failed", "message" to "Missing file URI")
            )
            return
        }
        executor.execute {
            val outcome = try {
                copyToCache(uri, item.mimeType)
            } catch (_: TooLargeException) {
                mapOf("error" to "too_large")
            } catch (e: Exception) {
                mapOf(
                    "error" to "read_failed",
                    "message" to (e.message ?: e.toString()),
                )
            }
            mainHandler.post { result.success(outcome) }
        }
    }

    private fun copyToCache(uri: Uri, intentMime: String?): Map<String, Any?> {
        val resolver = activity.contentResolver
        val (queriedName, queriedSize) = queryMetadata(uri)
        if (queriedSize != null && queriedSize > MAX_BYTES) throw TooLargeException()
        val name =
            queriedName?.takeIf { it.isNotBlank() }
                ?: uri.lastPathSegment
                    ?.substringAfterLast('/')
                    ?.substringAfterLast(':')
                    ?.takeIf { it.isNotBlank() }
                ?: "shared"
        val mime =
            intentMime?.takeIf { it.isNotBlank() && it != "*/*" }
                ?: resolver.getType(uri)
                ?: ""
        val dir = File(activity.cacheDir, "loose_incoming")
        if (!dir.exists() && !dir.mkdirs()) {
            throw IllegalStateException("Could not create temporary storage")
        }
        val target = File(dir, UUID.randomUUID().toString())
        var total = 0L
        try {
            val input =
                resolver.openInputStream(uri)
                    ?: throw IllegalStateException("Could not open shared file")
            input.use { ins ->
                FileOutputStream(target).use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = ins.read(buffer)
                        if (read < 0) break
                        total += read.toLong()
                        if (total > MAX_BYTES) throw TooLargeException()
                        out.write(buffer, 0, read)
                    }
                }
            }
        } catch (e: Exception) {
            target.delete()
            throw e
        }
        return mapOf(
            "path" to target.absolutePath,
            "name" to name,
            "mimeType" to mime,
            "size" to total,
        )
    }

    private fun queryMetadata(uri: Uri): Pair<String?, Long?> {
        var name: String? = null
        var size: Long? = null
        try {
            activity.contentResolver
                .query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                    null,
                    null,
                    null,
                )
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (nameIndex >= 0 && !cursor.isNull(nameIndex)) {
                            name = cursor.getString(nameIndex)
                        }
                        val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                        if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                            size = cursor.getLong(sizeIndex)
                        }
                    }
                }
        } catch (_: Exception) {
            // Some content providers reject queries; fall back to URI metadata.
        }
        return Pair(name, size)
    }
}
