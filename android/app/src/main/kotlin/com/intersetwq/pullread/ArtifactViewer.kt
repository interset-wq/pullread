package com.intersetwq.pullread

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Hand binary artifacts off to installed system viewers through a read-only
/// FileProvider copy in the app cache. Repository files are never modified.
class ArtifactViewer(private val activity: MainActivity) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "open") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("bad_args", "path is required", null)
            return
        }
        val fileName = call.argument<String>("fileName")
        val mimeType =
            call.argument<String>("mimeType")?.takeIf { it.isNotBlank() }
                ?: "application/octet-stream"

        Thread {
            try {
                val source = File(path)
                if (!source.isFile) {
                    val message = "File does not exist"
                    activity.runOnUiThread {
                        result.error("failed", message, null)
                    }
                    return@Thread
                }
                val target = copyToPreviewCache(source, fileName)
                val uri =
                    FileProvider.getUriForFile(
                        activity,
                        "${activity.packageName}.artifact_provider",
                        target,
                    )
                activity.runOnUiThread {
                    val intent =
                        Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, mimeType)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            clipData = ClipData.newUri(activity.contentResolver, target.name, uri)
                        }
                    try {
                        activity.startActivity(intent)
                        result.success(true)
                    } catch (e: ActivityNotFoundException) {
                        result.error("no_handler", e.message ?: "No app can open this file", null)
                    } catch (e: SecurityException) {
                        result.error("failed", e.message ?: "Permission denied", null)
                    } catch (e: Exception) {
                        result.error("failed", e.message ?: e.toString(), null)
                    }
                }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    result.error("failed", e.message ?: e.toString(), null)
                }
            }
        }.start()
    }

    private fun copyToPreviewCache(source: File, fileName: String?): File {
        val root = File(activity.cacheDir, "artifact_preview")
        if (!root.exists() && !root.mkdirs()) {
            throw IllegalStateException("Could not create preview cache")
        }
        val dir = File(root, System.currentTimeMillis().toString())
        if (!dir.mkdirs()) {
            throw IllegalStateException("Could not create preview cache")
        }
        // Best-effort cleanup of previous cache copies after creating the new one.
        root.listFiles()?.forEach { entry ->
            if (entry != dir) entry.deleteRecursively()
        }
        val safeName = sanitizeName(fileName, source.name)
        val target = File(dir, safeName)
        source.inputStream().use { input ->
            target.outputStream().use { output ->
                input.copyTo(output, DEFAULT_BUFFER_SIZE)
            }
        }
        return target
    }

    private fun sanitizeName(raw: String?, fallback: String): String {
        val candidate = raw?.trim().orEmpty().ifEmpty { fallback }
        val base =
            candidate
                .substringAfterLast('/')
                .substringAfterLast('\\')
                .replace("\u0000", "")
                .trim()
        return if (base.isEmpty() || base == "." || base == "..") "artifact.bin" else base
    }
}
