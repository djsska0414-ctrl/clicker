package com.clicker.clicker

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun getCachedEngineId(): String = ClickerApplication.SHARED_ENGINE_ID

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // 플러터가 화면을 생성하면서 캐시를 조회하기 전에 공용 엔진을 준비한다.
        (application as? ClickerApplication)?.ensureSharedEngine()
        super.onCreate(savedInstanceState)
        (application as? ClickerApplication)?.attachActivity(this)
    }

    override fun onResume() {
        super.onResume()
        (application as? ClickerApplication)?.attachActivity(this)
    }

    override fun onDestroy() {
        (application as? ClickerApplication)?.detachActivity(this)
        super.onDestroy()
    }
}
