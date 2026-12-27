package com.intersetwq.pullread

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder

/// 后台 PDF 导出通知：复用前台服务常驻状态栏，通知栏显示导出进度与
/// 「取消」按钮；完成/失败后改为可点击返回应用的普通通知。PDF 渲染仍在
/// Android WebView 主线程约束下进行，这里只负责进程保活、通知与取消失能。
object PdfTaskNotifications {
    const val CHANNEL_ID = "pullread_pdf"
    const val PROGRESS_NOTIFICATION_ID = 4201
    const val RESULT_NOTIFICATION_ID = 4202
    const val ACTION_START = "com.intersetwq.pullread.action.PDF_START"
    const val ACTION_CANCEL = "com.intersetwq.pullread.action.PDF_CANCEL"

    private var active = false
    private var notificationTitle = ""
    private var channelName = "PDF export"
    private var detail = ""
    private var fraction = -1.0
    private var cancellable = true
    private var cancelling = false
    private var cancelLabel = "Cancel"
    private var cancellingDetail = "Cancelling…"

    /// 通知栏取消按钮回调（由 MainActivity 注册，直接取消原生导出任务）。
    var onCancel: (() -> Unit)? = null

    fun isActive(): Boolean = active

    fun start(
        context: Context,
        channelName: String,
        cancelLabel: String,
        cancellingDetail: String,
        notificationTitle: String,
        detail: String,
        cancellable: Boolean,
    ) {
        val app = context.applicationContext
        this.channelName = channelName.ifBlank { "PDF export" }
        this.cancelLabel = cancelLabel.ifBlank { "Cancel" }
        this.cancellingDetail = cancellingDetail.ifBlank { "Cancelling…" }
        this.notificationTitle = notificationTitle
        this.detail = detail
        this.fraction = -1.0
        this.cancellable = cancellable
        this.cancelling = false
        active = true
        ensureChannel(app)
        app.getSystemService(NotificationManager::class.java).cancel(RESULT_NOTIFICATION_ID)
        val intent =
            Intent(app, PdfTaskNotificationService::class.java).apply {
                action = ACTION_START
            }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent)
            } else {
                app.startService(intent)
            }
        } catch (e: Exception) {
            active = false
            throw e
        }
    }

    fun update(
        context: Context,
        notificationTitle: String,
        detail: String,
        fraction: Double,
        cancellable: Boolean,
    ) {
        if (!active) return
        this.notificationTitle = notificationTitle
        this.detail = detail
        this.fraction = fraction
        this.cancellable = cancellable && !cancelling
        if (!cancelling) notifyProgress(context.applicationContext)
    }

    fun finish(
        context: Context,
        kind: String,
        resultTitle: String?,
        resultText: String?,
    ) {
        if (!active) return
        active = false
        cancelling = false
        cancellable = false
        val app = context.applicationContext
        app.stopService(Intent(app, PdfTaskNotificationService::class.java))
        val nm = app.getSystemService(NotificationManager::class.java)
        nm.cancel(PROGRESS_NOTIFICATION_ID)
        when (kind) {
            "success" ->
                showResult(
                    app,
                    nm,
                    resultTitle?.takeIf { it.isNotBlank() } ?: "PDF ready",
                    resultText?.takeIf { it.isNotBlank() } ?: "Tap to open PullRead",
                )
            "failed" ->
                showResult(
                    app,
                    nm,
                    resultTitle?.takeIf { it.isNotBlank() } ?: "PDF export failed",
                    resultText?.takeIf { it.isNotBlank() } ?: "Open the app to try again",
                )
            else -> Unit // 取消：只移除进度通知
        }
    }

    /// Activity/Flutter 引擎销毁时清理进度通知，避免前台服务常驻不消失。
    fun abort(context: Context) {
        if (!active) return
        active = false
        cancelling = false
        val app = context.applicationContext
        app.stopService(Intent(app, PdfTaskNotificationService::class.java))
        app.getSystemService(NotificationManager::class.java).cancel(PROGRESS_NOTIFICATION_ID)
    }

    fun requestCancel(context: Context) {
        if (!active || !cancellable || cancelling) return
        cancelling = true
        cancellable = false
        detail = cancellingDetail
        fraction = -1.0
        notifyProgress(context.applicationContext)
        try {
            onCancel?.invoke()
        } catch (e: Exception) {
            // 宿主引擎销毁或通道不可用：由导出结果回传失败并收尾
        }
    }

    fun buildProgressNotification(context: Context): Notification {
        val builder = newBuilder(context)
        builder
            .setSmallIcon(R.drawable.ic_stat_pdf)
            .setColor(0xFF1F6F54.toInt())
            .setContentTitle(notificationTitle)
            .setContentText(detail)
            .setStyle(Notification.BigTextStyle().bigText(detail))
            .setContentIntent(openAppIntent(context))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setProgress(
                1000,
                if (fraction >= 0.0) (fraction.coerceIn(0.0, 1.0) * 1000).toInt() else 0,
                fraction < 0.0,
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (cancellable && !cancelling) {
            val cancelIntent =
                Intent(context, PdfTaskCancelReceiver::class.java).apply {
                    action = ACTION_CANCEL
                }
            val cancelPending =
                PendingIntent.getBroadcast(
                    context,
                    4,
                    cancelIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            val cancelIcon =
                Icon.createWithResource(
                    context,
                    android.R.drawable.ic_menu_close_clear_cancel,
                )
            builder.addAction(
                Notification.Action.Builder(cancelIcon, cancelLabel, cancelPending).build(),
            )
        }
        return builder.build()
    }

    private fun notifyProgress(context: Context) {
        ensureChannel(context)
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.notify(PROGRESS_NOTIFICATION_ID, buildProgressNotification(context))
    }

    private fun showResult(
        context: Context,
        nm: NotificationManager,
        title: String,
        text: String,
    ) {
        ensureChannel(context)
        val builder =
            newBuilder(context)
                .setSmallIcon(R.drawable.ic_stat_pdf)
                .setColor(0xFF1F6F54.toInt())
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(openAppIntent(context, requestCode = 5))
                .setAutoCancel(true)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_STATUS)
        nm.notify(RESULT_NOTIFICATION_ID, builder.build())
    }

    private fun openAppIntent(context: Context, requestCode: Int = 4): PendingIntent {
        val intent =
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun newBuilder(context: Context): Notification.Builder {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
        }
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(NotificationManager::class.java)
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel =
            NotificationChannel(
                CHANNEL_ID,
                channelName,
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = channelName
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        nm.createNotificationChannel(channel)
    }
}

class PdfTaskNotificationService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != PdfTaskNotifications.ACTION_START ||
            !PdfTaskNotifications.isActive()
        ) {
            stopSelf()
            return START_NOT_STICKY
        }
        val notification = PdfTaskNotifications.buildProgressNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    PdfTaskNotifications.PROGRESS_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(PdfTaskNotifications.PROGRESS_NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // 系统限制前台服务提升时静默降级：PDF 导出本身不受影响
            stopSelf()
            return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }
}

class PdfTaskCancelReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == PdfTaskNotifications.ACTION_CANCEL) {
            PdfTaskNotifications.requestCancel(context)
        }
    }
}
