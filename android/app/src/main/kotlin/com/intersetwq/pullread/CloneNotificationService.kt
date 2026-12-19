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

/// 后台克隆通知：前台服务常驻状态栏，通知栏显示进度条与「取消」按钮；
/// 完成/失败后改为可点击返回应用的普通通知。克隆本身仍在 Flutter 后台
/// isolate 执行，这里只负责系统通知与取消失能转发。
object CloneNotifications {
    const val CHANNEL_ID = "pullread_clone"
    const val PROGRESS_NOTIFICATION_ID = 4101
    const val RESULT_NOTIFICATION_ID = 4102
    const val ACTION_START = "com.intersetwq.pullread.action.CLONE_START"
    const val ACTION_CANCEL = "com.intersetwq.pullread.action.CLONE_CANCEL"

    private var active = false
    private var repo = ""
    private var detail = ""
    private var fraction = -1.0
    private var cancellable = true
    private var cancelling = false

    /// 通知栏取消按钮回调（由 MainActivity 注册，转发到 Dart 取消令牌）。
    var onCancel: (() -> Unit)? = null

    fun isActive(): Boolean = active

    fun start(context: Context, repoName: String, initialDetail: String, allowCancel: Boolean) {
        val app = context.applicationContext
        repo = repoName
        detail = initialDetail
        fraction = -1.0
        cancellable = allowCancel
        cancelling = false
        active = true
        ensureChannel(app)
        app.getSystemService(NotificationManager::class.java).cancel(RESULT_NOTIFICATION_ID)
        val intent =
            Intent(app, CloneNotificationService::class.java).apply {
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
        repoName: String,
        newDetail: String,
        newFraction: Double,
        allowCancel: Boolean,
    ) {
        if (!active || repo != repoName) return
        detail = newDetail
        fraction = newFraction
        cancellable = allowCancel && !cancelling
        if (!cancelling) notifyProgress(context.applicationContext)
    }

    fun finish(context: Context, repoName: String, kind: String, message: String?) {
        if (!active) return
        if (repoName.isNotEmpty() && repo != repoName) return
        val finishedRepo = repo
        active = false
        cancelling = false
        cancellable = false
        val app = context.applicationContext
        app.stopService(Intent(app, CloneNotificationService::class.java))
        val nm = app.getSystemService(NotificationManager::class.java)
        nm.cancel(PROGRESS_NOTIFICATION_ID)
        when (kind) {
            "success" ->
                showResult(
                    app,
                    nm,
                    "已克隆 $finishedRepo",
                    "点击打开 PullRead 查看",
                )
            "failed" ->
                showResult(
                    app,
                    nm,
                    "克隆 $finishedRepo 失败",
                    message?.takeIf { it.isNotBlank() } ?: "请打开应用重试",
                )
            else -> Unit // 取消：只移除进度通知
        }
    }

    /// Activity/Flutter 引擎销毁时调用：克隆 isolate 已无法继续，清掉进度通知，
    /// 避免前台服务常驻不消失；残留半成品目录由下次 clone 的 _prepareTarget 清理。
    fun abort(context: Context) {
        if (!active) return
        active = false
        cancelling = false
        val app = context.applicationContext
        app.stopService(Intent(app, CloneNotificationService::class.java))
        app.getSystemService(NotificationManager::class.java).cancel(PROGRESS_NOTIFICATION_ID)
    }

    fun requestCancel(context: Context) {
        if (!active || !cancellable || cancelling) return
        cancelling = true
        cancellable = false
        detail = "正在取消…"
        fraction = -1.0
        notifyProgress(context.applicationContext)
        try {
            onCancel?.invoke()
        } catch (e: Exception) {
            // 宿主引擎已销毁或通道不可用：忽略
        }
    }

    fun buildProgressNotification(context: Context): Notification {
        val builder = newBuilder(context)
        builder
            .setSmallIcon(R.drawable.ic_stat_clone)
            .setColor(0xFF1F6F54.toInt())
            .setContentTitle("正在克隆 $repo")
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
                Intent(context, CloneCancelReceiver::class.java).apply {
                    action = ACTION_CANCEL
                }
            val cancelPending =
                PendingIntent.getBroadcast(
                    context,
                    2,
                    cancelIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            val cancelIcon =
                Icon.createWithResource(
                    context,
                    android.R.drawable.ic_menu_close_clear_cancel,
                )
            builder.addAction(
                Notification.Action.Builder(cancelIcon, "取消", cancelPending).build(),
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
                .setSmallIcon(R.drawable.ic_stat_clone)
                .setColor(0xFF1F6F54.toInt())
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(openAppIntent(context, requestCode = 3))
                .setAutoCancel(true)
                .setOnlyAlertOnce(true)
                .setCategory(Notification.CATEGORY_STATUS)
        nm.notify(RESULT_NOTIFICATION_ID, builder.build())
    }

    private fun openAppIntent(context: Context, requestCode: Int = 1): PendingIntent {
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
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel =
            NotificationChannel(
                CHANNEL_ID,
                "克隆进度",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "显示仓库后台克隆进度与取消操作"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        nm.createNotificationChannel(channel)
    }
}

class CloneNotificationService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != CloneNotifications.ACTION_START ||
            !CloneNotifications.isActive()
        ) {
            stopSelf()
            return START_NOT_STICKY
        }
        val notification = CloneNotifications.buildProgressNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    CloneNotifications.PROGRESS_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(CloneNotifications.PROGRESS_NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // 系统限制前台服务提升时静默降级：取消前台常驻，克隆本身不受影响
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

class CloneCancelReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == CloneNotifications.ACTION_CANCEL) {
            CloneNotifications.requestCancel(context)
        }
    }
}
