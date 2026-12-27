package com.intersetwq.pullread

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PdfBridge
import android.print.PrintAttributes
import android.view.KeyEvent
import android.view.MotionEvent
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
 *
 * The job runs without a wall-clock timeout (long books can take minutes and
 * report progress per chapter) and can be cancelled from the in-app banner or
 * the foreground notification. The hidden WebView is passive so it never
 * intercepts touches while the user keeps using the app.
 */
class PdfExporter(
    private val activity: Activity,
    private val onProgress: (Map<String, Any>) -> Unit = {},
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var webView: WebView? = null
    private var outputFd: ParcelFileDescriptor? = null
    private var outputFile: File? = null
    private var documentTitle: String = "PullRead"
    private var pendingResult: MethodChannel.Result? = null
    private var finished = true
    private var lastProgressKey: String? = null

    private class PassiveWebView(context: Context) : WebView(context) {
        override fun dispatchTouchEvent(ev: MotionEvent?): Boolean = false

        override fun dispatchGenericMotionEvent(ev: MotionEvent?): Boolean = false

        override fun dispatchKeyEvent(event: KeyEvent?): Boolean = false
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "exportPdf" -> handleExport(call, result)
            "cancel" -> {
                mainHandler.post {
                    val active = !finished
                    if (active) {
                        fail("PDF export was cancelled", "cancelled")
                    }
                    result.success(active)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun handleExport(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url") ?: ""
        val outputPath = call.argument<String>("outputPath") ?: ""
        val title = call.argument<String>("title") ?: "PullRead"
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
        mainHandler.post {
            if (!finished) {
                result.error("busy", "Another PDF export is already running", null)
                return@post
            }
            try {
                startExport(uri, File(outputPath), title, result)
            } catch (e: Exception) {
                result.error("failed", e.message ?: "Could not start PDF export", null)
            }
        }
    }

    private fun startExport(
        uri: Uri,
        file: File,
        title: String,
        result: MethodChannel.Result,
    ) {
        finished = false
        lastProgressKey = null
        pendingResult = result
        outputFile = file
        documentTitle = title.trim().ifEmpty { "PullRead" }
        file.parentFile?.mkdirs()
        if (file.exists()) file.delete()

        val web = PassiveWebView(activity)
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
                    "var p=window.__pullreadPdfProgress||{};" +
                    "var state=window.__pullreadPdfReady===true?'OK':'WAIT';" +
                    "return state+'|'+(p.stage||'')+'|'+(p.done||0)+'|'+(p.total||0);" +
                    "}catch(e){return 'ERR:'+e;}})()"
            web.evaluateJavascript(script) { raw ->
                if (finished) return@evaluateJavascript
                val value = decodeJsString(raw)
                when {
                    value.startsWith("ERR:") -> fail(
                        "Print page failed: ${value.removePrefix("ERR:")}",
                    )
                    else -> handlePollResult(web, value)
                }
            }
        }, 180L)
    }

    private fun handlePollResult(web: WebView, value: String) {
        val parts = value.split("|")
        val state = parts.getOrNull(0).orEmpty()
        val stage = parts.getOrNull(1).orEmpty()
        val done = parts.getOrNull(2)?.toIntOrNull() ?: 0
        val total = parts.getOrNull(3)?.toIntOrNull() ?: 0
        if (stage.isNotEmpty() || total > 0) {
            reportProgress(stage, done, total)
        }
        if (state == "OK") {
            reportProgress("print", 0, 0)
            mainHandler.postDelayed(
                { if (!finished) printToPdf(web) },
                250L,
            )
        } else {
            schedulePoll()
        }
    }

    private fun reportProgress(stage: String, done: Int, total: Int) {
        val key = "$stage|$done|$total"
        if (key == lastProgressKey) return
        lastProgressKey = key
        onProgress(mapOf("stage" to stage, "done" to done, "total" to total))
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
        reportProgress("print", 0, 0)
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

    private fun fail(message: String, code: String = "failed") {
        if (finished) return
        val result = pendingResult
        finish(deleteFile = true)
        result?.error(code, message, null)
    }

    /// Cancels the active export from the notification cancel action.
    fun cancelActive() {
        mainHandler.post {
            if (!finished) {
                fail("PDF export was cancelled", "cancelled")
            }
        }
    }

    private fun finish(deleteFile: Boolean) {
        finished = true
        lastProgressKey = null
        pendingResult = null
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
            fail("PDF export was cancelled", "cancelled")
        }
    }
}
