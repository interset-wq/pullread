package com.intersetwq.pullread

import android.app.Activity
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PdfBridge
import android.print.PrintAttributes
import android.view.View
import android.view.ViewGroup
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONTokener
import java.io.File

/**
 * Renders a local print page in a hidden WebView and writes A4 pages through
 * Android's Chromium print adapter. The Dart side owns the tokenised loopback
 * server and only passes loopback URLs; the output file is a temporary cache
 * copy shared after the export completes.
 */
class PdfExporter(private val activity: Activity) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var webView: WebView? = null
    private var timeoutRunnable: Runnable? = null
    private var outputFd: ParcelFileDescriptor? = null
    private var outputFile: File? = null
    private var documentTitle: String = "PullRead"
    private var pendingResult: MethodChannel.Result? = null
    private var finished = true

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "exportPdf") {
            result.notImplemented()
            return
        }
        val url = call.argument<String>("url") ?: ""
        val outputPath = call.argument<String>("outputPath") ?: ""
        val title = call.argument<String>("title") ?: "PullRead"
        val timeoutMs = call.argument<Number>("timeoutMs")?.toLong() ?: 60000L
        val uri = Uri.parse(url)
        val host = uri.host
        if (uri.scheme != "http" || (host != "127.0.0.1" && host != "localhost")) {
            result.error("bad_args", "Only local print pages can be exported", null)
            return
        }
        if (outputPath.isEmpty()) {
            result.error("bad_args", "outputPath is required", null)
            return
        }
        val timeout = timeoutMs.coerceIn(5000L, 180000L)
        mainHandler.post {
            if (!finished) {
                result.error("busy", "Another PDF export is already running", null)
                return@post
            }
            try {
                startExport(uri, File(outputPath), title, timeout, result)
            } catch (e: Exception) {
                result.error("failed", e.message ?: "Could not start PDF export", null)
            }
        }
    }

    private fun startExport(
        uri: Uri,
        file: File,
        title: String,
        timeoutMs: Long,
        result: MethodChannel.Result,
    ) {
        finished = false
        pendingResult = result
        outputFile = file
        documentTitle = title.trim().ifEmpty { "PullRead" }
        file.parentFile?.mkdirs()
        if (file.exists()) file.delete()

        val web = WebView(activity)
        webView = web
        web.setBackgroundColor(Color.WHITE)
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.loadsImagesAutomatically = true
        web.settings.allowFileAccess = false
        web.settings.allowContentAccess = false
        web.settings.javaScriptCanOpenWindowsAutomatically = false
        web.isFocusable = false
        web.isFocusableInTouchMode = false
        web.isClickable = false
        web.isLongClickable = false
        web.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        web.alpha = 0f
        val origin = "${uri.scheme}://${uri.host}:${uri.port}"
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val target = request?.url?.toString() ?: return true
                return !target.startsWith(origin)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                if (!finished) schedulePoll()
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?,
            ) {
                if (request?.isForMainFrame == true) {
                    fail("Failed to load print document: ${error?.description ?: "error"}")
                }
            }
        }

        val root = activity.findViewById<ViewGroup>(android.R.id.content)
        if (root != null) {
            root.addView(
                web,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        }
        val timeout = Runnable { fail("PDF export timed out") }
        timeoutRunnable = timeout
        mainHandler.postDelayed(timeout, timeoutMs)
        web.resumeTimers()
        web.loadUrl(uri.toString())
    }

    private fun schedulePoll() {
        if (finished) return
        val web = webView ?: return
        mainHandler.postDelayed({
            if (finished) return@postDelayed
            val script =
                "(function(){try{" +
                    "if(window.__pullreadPdfError){return 'ERR:'+window.__pullreadPdfError;}" +
                    "if(window.__pullreadPdfReady===true){return 'OK';}" +
                    "return 'WAIT';}catch(e){return 'ERR:'+e;}})()"
            web.evaluateJavascript(script) { raw ->
                if (finished) return@evaluateJavascript
                val value = decodeJsString(raw)
                when {
                    value == "OK" -> mainHandler.postDelayed(
                        { if (!finished) printToPdf(web) },
                        250L,
                    )
                    value.startsWith("ERR:") -> fail(
                        "Print page failed: ${value.removePrefix("ERR:")}",
                    )
                    else -> schedulePoll()
                }
            }
        }, 180L)
    }

    private fun decodeJsString(raw: String?): String {
        if (raw == null || raw == "null") return ""
        return try {
            JSONTokener(raw).nextValue() as? String ?: raw
        } catch (e: Exception) {
            raw.trim('"')
        }
    }

    private fun printToPdf(web: WebView) {
        if (finished) return
        val file = outputFile ?: return
        val adapter = web.createPrintDocumentAdapter(documentTitle)
        val attributes =
            PrintAttributes.Builder()
                .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                .setResolution(PrintAttributes.Resolution("pdf", "pdf", 72, 72))
                // Chromium applies the @page margin from print.css (13 mm
                // sides, 14 mm top/bottom); asking for native margins too
                // would either be ignored or double the inset.
                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                .build()
        val fd =
            try {
                ParcelFileDescriptor.open(
                    file,
                    ParcelFileDescriptor.MODE_CREATE or
                        ParcelFileDescriptor.MODE_TRUNCATE or
                        ParcelFileDescriptor.MODE_WRITE_ONLY,
                )
            } catch (e: Exception) {
                fail("Could not create PDF file: ${e.message}")
                return
            }
        outputFd = fd
        adapter.onStart()
        PdfBridge.print(
            adapter,
            attributes,
            fd,
            object : PdfBridge.Result {
                override fun onSuccess() {
                    mainHandler.post { if (!finished) succeed() }
                }

                override fun onError(message: String?) {
                    mainHandler.post {
                        if (!finished) fail("Failed to write PDF: ${message ?: "unknown error"}")
                    }
                }
            },
        )
    }

    private fun succeed() {
        if (finished) return
        val bytes = outputFile?.length() ?: 0L
        val result = pendingResult
        finish(deleteFile = false)
        result?.success(mapOf("ok" to true, "bytes" to bytes))
    }

    private fun fail(message: String) {
        if (finished) return
        val result = pendingResult
        finish(deleteFile = true)
        result?.error("failed", message, null)
    }

    private fun finish(deleteFile: Boolean) {
        finished = true
        pendingResult = null
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
        try {
            outputFd?.close()
        } catch (_: Exception) {
            // Best-effort close; the result file is shared only on success.
        }
        outputFd = null
        val web = webView
        webView = null
        if (web != null) {
            try {
                web.stopLoading()
                val parent = web.parent
                if (parent is ViewGroup) parent.removeView(web)
                web.destroy()
            } catch (_: Exception) {
                // Ignore WebView teardown races on activity destroy.
            }
        }
        val file = outputFile
        outputFile = null
        if (deleteFile && file != null && file.exists()) {
            file.delete()
        }
    }

    fun dispose() {
        if (!finished) {
            fail("PDF export was cancelled")
        }
    }
}
