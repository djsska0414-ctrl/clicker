package com.clicker.clicker

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private val stopAction: () -> Unit = {
        runOnUiThread { channel.invokeMethod("onStopRequested", null) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "com.clicker/background_playback"
        )
        ClickerPlaybackService.onStopAction = stopAction
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppDataDir" -> {
                    result.success(applicationContext.filesDir.absolutePath)
                    return@setMethodCallHandler
                }
                "startService", "updateService" -> {
                    val title = call.argument<String>("title")
                    val bpm = call.argument<Number>("bpm")?.toDouble()
                    if (title == null || bpm == null || !bpm.isFinite()) {
                        result.error("INVALID_ARGUMENT", "곡명과 BPM이 필요합니다.", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(this, ClickerPlaybackService::class.java)
                        .putExtra(ClickerPlaybackService.EXTRA_TITLE, title)
                        .putExtra(ClickerPlaybackService.EXTRA_BPM, bpm)
                    if (call.method == "startService") {
                        requestNotificationPermission()
                        ContextCompat.startForegroundService(this, intent)
                    } else {
                        startService(intent.setAction(ClickerPlaybackService.ACTION_UPDATE))
                    }
                }
                "stopService" -> stopService(Intent(this, ClickerPlaybackService::class.java))
                "setKeepScreenOn" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    when (call.argument<Boolean>("enabled")) {
                        true -> window.addFlags(flag)
                        false -> window.clearFlags(flag)
                        null -> {
                            result.error("INVALID_ARGUMENT", "화면 유지 여부가 필요합니다.", null)
                            return@setMethodCallHandler
                        }
                    }
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            result.success(null)
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (ClickerPlaybackService.onStopAction === stopAction) {
            ClickerPlaybackService.onStopAction = null
        }
        channel.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
