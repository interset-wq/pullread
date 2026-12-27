package com.intersetwq.pullread

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Handles downloading/installing PullRead updates on Android.
///
/// Dart streams the APK into `<cache>/updates/`; this bridge only verifies
/// that the path belongs to that directory and launches the system installer
/// through the app's existing FileProvider.
class UpdateInstaller(private val activity: MainActivity) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(canInstall())
            "openInstallSettings" -> result.success(openInstallSettings())
            "installApk" -> installApk(call.argument<String>("path"), result)
            else -> result.notImplemented()
        }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            activity.packageManager.canRequestPackageInstalls()

    private fun openInstallSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent =
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}"),
                )
            activity.startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun installApk(path: String?, result: MethodChannel.Result) {
        if (path.isNullOrBlank()) {
            result.error("bad_args", "path is required", null)
            return
        }
        if (!canInstall()) {
            result.success("permission_required")
            return
        }
        val root = File(activity.cacheDir, "updates").canonicalFile
        val apk = File(path).canonicalFile
        val withinCache =
            apk.path == root.path || apk.path.startsWith(root.path + File.separator)
        if (!withinCache || !apk.isFile || !apk.name.endsWith(".apk", ignoreCase = true)) {
            result.error("bad_args", "APK path is not a downloaded update", null)
            return
        }
        try {
            val uri =
                FileProvider.getUriForFile(
                    activity,
                    "${activity.packageName}.artifact_provider",
                    apk,
                )
            val intent =
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    clipData = ClipData.newUri(activity.contentResolver, apk.name, uri)
                }
            activity.startActivity(intent)
            result.success("started")
        } catch (e: ActivityNotFoundException) {
            result.error("no_handler", e.message ?: "No package installer available", null)
        } catch (e: Exception) {
            result.error("failed", e.message ?: e.toString(), null)
        }
    }
}
