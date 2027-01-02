package com.intersetwq.pullread

import android.Manifest
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.ActionMode
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "app_icon"
    private val feedbackChannelName = "app_feedback"
    private val cloneChannelName = "app_clone"
    private val artifactChannelName = "pullread/artifact"
    private val pdfChannelName = "pullread/pdf"
    private val pdfTaskChannelName = "pullread/pdf_task"
    private val updaterChannelName = "pullread/updater"
    private val looseFileInbox = LooseFileInbox(this)
    private val selectionMenu = SelectionMenuBridge()
    private var pdfExporter: PdfExporter? = null
    private var readAloudBridge: ReadAloudBridge? = null
    private var soundPool: SoundPool? = null
    private var tapSoundId = 0
    private var vibrator: Vibrator? = null

    /// alias 后缀 → 组件名。与 AndroidManifest 中五个 activity-alias 一一对应：
    /// book=摊开书（默认），page=页即箭，arrow=抽页成箭，converge=汇页箭，tray=页堆箭。
    private val aliases = mapOf(
        "book" to ".MainActivityBook",
        "page" to ".MainActivityPage",
        "arrow" to ".MainActivityArrow",
        "converge" to ".MainActivityConverge",
        "tray" to ".MainActivityTray",
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        looseFileInbox.attach(flutterEngine.dartExecutor.binaryMessenger)
        initTapFeedback()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, feedbackChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "tap" -> {
                        playTapFeedback()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        val cloneChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, cloneChannelName)
        cloneChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val repo = call.argument<String>("repo") ?: ""
                    val detail = call.argument<String>("detail") ?: "连接中…"
                    val cancellable = call.argument<Boolean>("cancellable") ?: true
                    if (repo.isEmpty()) {
                        result.error("bad_args", "repo is required", null)
                        return@setMethodCallHandler
                    }
                    requestNotificationPermissionIfNeeded()
                    try {
                        CloneNotifications.start(applicationContext, repo, detail, cancellable)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("failed", e.message, null)
                    }
                }
                "update" -> {
                    val repo = call.argument<String>("repo") ?: ""
                    val detail = call.argument<String>("detail") ?: ""
                    val fraction = call.argument<Double>("fraction") ?: -1.0
                    val cancellable = call.argument<Boolean>("cancellable") ?: true
                    CloneNotifications.update(
                        applicationContext,
                        repo,
                        detail,
                        fraction,
                        cancellable,
                    )
                    result.success(true)
                }
                "finish" -> {
                    val repo = call.argument<String>("repo") ?: ""
                    val kind = call.argument<String>("kind") ?: "failed"
                    val message = call.argument<String>("message")
                    CloneNotifications.finish(applicationContext, repo, kind, message)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        CloneNotifications.onCancel = {
            try {
                cloneChannel.invokeMethod("cancel", null)
            } catch (e: Exception) {
                // Flutter 引擎/channel 已销毁：忽略
            }
        }
        val artifactViewer = ArtifactViewer(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, artifactChannelName)
            .setMethodCallHandler { call, result -> artifactViewer.handle(call, result) }
        val pdfChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pdfChannelName)
        val exporter = PdfExporter(this) { progress ->
            try {
                pdfChannel.invokeMethod("onProgress", progress)
            } catch (e: Exception) {
                // Flutter 引擎销毁或页面离开：进度事件忽略即可
            }
        }
        pdfExporter = exporter
        pdfChannel.setMethodCallHandler { call, result -> exporter.handle(call, result) }
        PdfTaskNotifications.onCancel = { exporter.cancelActive() }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pdfTaskChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        requestNotificationPermissionIfNeeded()
                        try {
                            PdfTaskNotifications.start(
                                applicationContext,
                                call.argument<String>("channelName") ?: "",
                                call.argument<String>("cancelLabel") ?: "",
                                call.argument<String>("cancellingDetail") ?: "",
                                call.argument<String>("notificationTitle") ?: "",
                                call.argument<String>("detail") ?: "",
                                call.argument<Boolean>("cancellable") ?: true,
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("failed", e.message, null)
                        }
                    }
                    "update" -> {
                        PdfTaskNotifications.update(
                            applicationContext,
                            call.argument<String>("notificationTitle") ?: "",
                            call.argument<String>("detail") ?: "",
                            call.argument<Number>("fraction")?.toDouble() ?: -1.0,
                            call.argument<Boolean>("cancellable") ?: true,
                        )
                        result.success(true)
                    }
                    "finish" -> {
                        PdfTaskNotifications.finish(
                            applicationContext,
                            call.argument<String>("kind") ?: "",
                            call.argument<String>("resultTitle"),
                            call.argument<String>("resultText"),
                        )
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        val updateInstaller = UpdateInstaller(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result -> updateInstaller.handle(call, result) }
        val readAloud = ReadAloudBridge(this) { requestNotificationPermissionIfNeeded() }
        readAloudBridge = readAloud
        readAloud.attach(flutterEngine.dartExecutor.binaryMessenger)
        selectionMenu.attach(flutterEngine.dartExecutor.binaryMessenger)
        NativeIntegrationBridge(applicationContext)
            .attach(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val key = call.argument<String>("icon")
                        if (key == null || !aliases.containsKey(key)) {
                            result.error("bad_icon", "unknown icon key: $key", null)
                            return@setMethodCallHandler
                        }
                        try {
                            setLauncherAlias(key)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("failed", e.message, null)
                        }
                    }
                    "getInfo" -> {
                        try {
                            val pm = applicationContext.packageManager
                            val info = pm.getPackageInfo(packageName, 0)
                            result.success(
                                mapOf(
                                    "packageName" to packageName,
                                    "versionName" to info.versionName,
                                    "versionCode" to info.longVersionCode,
                                )
                            )
                        } catch (e: Exception) {
                            result.error("failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            looseFileInbox.handleIntent(intent)
            NativeIntegrationBridge.storePending(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        looseFileInbox.handleIntent(intent)
        NativeIntegrationBridge.dispatchWarm(intent)
    }

    override fun onActionModeStarted(mode: ActionMode) {
        super.onActionModeStarted(mode)
        if (selectionMenu.attachToMode(mode)) {
            mode.invalidate()
        }
    }

    override fun onActionModeFinished(mode: ActionMode) {
        selectionMenu.onModeFinished(mode)
        super.onActionModeFinished(mode)
    }

    /// Android 13+ 需要运行时通知权限才能显示进度/完成通知；拒绝或未授权时
    /// 克隆照常进行，应用内横幅仍可查看进度。
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4101)
    }

    private fun initTapFeedback() {
        val attrs =
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        val pool =
            SoundPool.Builder()
                .setMaxStreams(4)
                .setAudioAttributes(attrs)
                .build()
        soundPool = pool
        tapSoundId = pool.load(this, R.raw.feedback_tap, 1)
        vibrator =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager = getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager
                manager.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(VIBRATOR_SERVICE) as Vibrator
            }
    }

    /// 点击反馈：SoundPool 播放随包提示音 + Vibrator 直接短振；不读取系统
    /// 「点击音效 / 触感反馈」开关，静音模式或音量为 0 时仍可振动。
    private fun playTapFeedback() {
        val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
        val silent =
            audioManager.ringerMode == AudioManager.RINGER_MODE_SILENT ||
                audioManager.getStreamVolume(AudioManager.STREAM_SYSTEM) == 0
        val pool = soundPool
        if (!silent && pool != null && tapSoundId != 0) {
            pool.play(tapSoundId, 1.0f, 1.0f, 1, 0, 1f)
        }
        val vib = vibrator ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib.vibrate(VibrationEffect.createOneShot(32L, 200))
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(32L)
            }
        } catch (e: Exception) {
            // 个别 ROM 无振动马达或权限受限时静默忽略
        }
    }

    override fun onDestroy() {
        // Flutter 引擎随 Activity 销毁，克隆 isolate 无法继续；清掉前台通知，
        // 避免系统状态栏留下无法结束的克隆进度。
        CloneNotifications.abort(applicationContext)
        PdfTaskNotifications.abort(applicationContext)
        PdfTaskNotifications.onCancel = null
        if (isFinishing) ReadAloudService.stop(applicationContext, notify = false)
        readAloudBridge?.dispose()
        readAloudBridge = null
        pdfExporter?.dispose()
        pdfExporter = null
        looseFileInbox.dispose()
        selectionMenu.dispose()
        soundPool?.release()
        soundPool = null
        super.onDestroy()
    }

    /// 启用选中的 alias、停用其余；重启 launcher 后桌面图标生效。
    private fun setLauncherAlias(selected: String) {
        val pm = applicationContext.packageManager
        // Alias component names are resolved against the Kotlin namespace, not
        // the runtime applicationId (which differs for the universal APK).
        val aliasNamespace = MainActivity::class.java.name.substringBeforeLast('.')
        for ((key, suffix) in aliases) {
            val component = ComponentName(applicationContext, aliasNamespace + suffix)
            val state =
                if (key == selected) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            pm.setComponentEnabledSetting(
                component,
                state,
                PackageManager.DONT_KILL_APP,
            )
        }
    }
}
