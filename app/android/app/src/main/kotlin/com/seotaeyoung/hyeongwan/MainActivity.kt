package com.seotaeyoung.hyeongwan

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var openTarget: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        openTarget = intent?.getStringExtra(NotifyWorker.EXTRA_OPEN)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "door/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "openTarget" -> { result.success(openTarget); openTarget = null }
                "schedule" -> { NotifyWorker.schedule(this); result.success(true) }
                "checkNow" -> {
                    WorkManager.getInstance(this).enqueue(OneTimeWorkRequestBuilder<NotifyWorker>().build())
                    result.success(true)
                }
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(NotifyWorker.EXTRA_OPEN)?.let { openTarget = it }
    }
}
