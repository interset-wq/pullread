package com.intersetwq.pullread

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "app_icon"
    private val feedbackChannelName = "app_feedback"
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
            pool.play(tapSoundId, 0.85f, 0.85f, 1, 0, 1f)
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
        soundPool?.release()
        soundPool = null
        super.onDestroy()
    }

    /// 启用选中的 alias、停用其余；重启 launcher 后桌面图标生效。
    private fun setLauncherAlias(selected: String) {
        val pm = applicationContext.packageManager
        for ((key, suffix) in aliases) {
            val component = ComponentName(applicationContext, packageName + suffix)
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
