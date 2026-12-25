package com.clicker.clicker

import android.Manifest
import android.app.Application
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.annotation.MainThread
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.lang.ref.WeakReference

class ClickerApplication : Application() {
    companion object {
        const val SHARED_ENGINE_ID = "clicker_shared_engine"
    }

    private var currentActivity: WeakReference<MainActivity>? = null
    private var keepScreenOn: Boolean = false

    override fun onCreate() {
        super.onCreate()
        ensureSharedEngine()
    }

    @MainThread
    fun ensureSharedEngine() {
        if (FlutterEngineCache.getInstance().get(SHARED_ENGINE_ID) != null) return

        // 자동 등록을 끄고 Dart가 시작되기 전에 플러그인과 재생 채널을 한 번만 등록한다.
        val engine = FlutterEngine(this, null, false)
        GeneratedPluginRegistrant.registerWith(engine)
        registerPlaybackChannel(engine)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(SHARED_ENGINE_ID, engine)
    }

    fun attachActivity(activity: MainActivity) {
        currentActivity = WeakReference(activity)
        applyKeepScreenOn(activity)
    }

    fun detachActivity(activity: MainActivity) {
        // 이전 화면이 늦게 종료되더라도 새 화면의 참조를 유지한다.
        if (currentActivity?.get() === activity) currentActivity = null
    }

    private fun applyKeepScreenOn(activity: MainActivity) {
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (keepScreenOn) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
    }

    private fun registerPlaybackChannel(engine: FlutterEngine) {
        val context = applicationContext
        val channel = MethodChannel(
            engine.dartExecutor.binaryMessenger, "com.clicker/background_playback"
        )
        // 최근 앱 목록에서 화면을 닫아도 알림의 정지 요청을 같은 엔진에 전달한다.
        ClickerPlaybackService.onStopAction = {
            Handler(Looper.getMainLooper()).post { channel.invokeMethod("onStopRequested", null) }
        }
        channel.setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "getAppDataDir" -> {
                    result.success(context.filesDir.absolutePath)
                    return@setMethodCallHandler
                }
                "startService", "updateService" -> {
                    val title = arguments?.get("title") as? String
                    val bpm = (arguments?.get("bpm") as? Number)?.toDouble()
                    if (title == null || bpm == null || !bpm.isFinite()) {
                        result.error("INVALID_ARGUMENT", "곡명과 BPM이 필요합니다.", null)
                        return@setMethodCallHandler
                    }
                    val intent = Intent(context, ClickerPlaybackService::class.java)
                        .putExtra(ClickerPlaybackService.EXTRA_TITLE, title)
                        .putExtra(ClickerPlaybackService.EXTRA_BPM, bpm)
                    if (call.method == "startService") {
                        currentActivity?.get()?.let(::requestNotificationPermission)
                        ContextCompat.startForegroundService(context, intent)
                    } else {
                        context.startService(intent.setAction(ClickerPlaybackService.ACTION_UPDATE))
                    }
                }
                "stopService" -> context.stopService(Intent(context, ClickerPlaybackService::class.java))
                "setKeepScreenOn" -> {
                    val enabled = arguments?.get("enabled") as? Boolean
                    if (enabled == null) {
                        result.error("INVALID_ARGUMENT", "화면 유지 여부가 필요합니다.", null)
                        return@setMethodCallHandler
                    }
                    keepScreenOn = enabled
                    currentActivity?.get()?.let(::applyKeepScreenOn)
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            result.success(null)
        }
    }

    private fun requestNotificationPermission(activity: MainActivity) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                activity, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001
            )
        }
    }
}
