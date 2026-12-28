package com.seotaeyoung.hyeongwan

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Intent
import android.os.Build
import android.os.Bundle
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 앱 아이콘으로 실행하면 먼저 여기로(Flutter 없이 동작).
 *  안드로이드가 기록한 지난번 비정상 종료(자바·네이티브 모두)가 있으면 원인 화면, 없으면 본 화면. */
class LauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try { collectExitInfo() } catch (_: Throwable) {}
        val crashed = File(filesDir, "crash.txt").exists() || File(filesDir, "exitinfo.txt").exists()
        startActivity(Intent(this, if (crashed) CrashActivity::class.java else MainActivity::class.java))
        finish()
    }

    private fun collectExitInfo() {
        if (Build.VERSION.SDK_INT < 30) return
        val am = getSystemService(ActivityManager::class.java)
        val prefs = getSharedPreferences("diag", MODE_PRIVATE)
        val seen = prefs.getLong("seen", 0L)
        val bad = setOf(ApplicationExitInfo.REASON_CRASH, ApplicationExitInfo.REASON_CRASH_NATIVE,
            ApplicationExitInfo.REASON_ANR, ApplicationExitInfo.REASON_INITIALIZATION_FAILURE)
        val e = am.getHistoricalProcessExitReasons(packageName, 0, 5)
            .firstOrNull { it.reason in bad && it.timestamp > seen } ?: return
        prefs.edit().putLong("seen", e.timestamp).apply()
        val reason = when (e.reason) {
            ApplicationExitInfo.REASON_CRASH -> "CRASH (자바/코틀린)"
            ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE (네이티브)"
            ApplicationExitInfo.REASON_ANR -> "ANR (응답 없음)"
            else -> "INITIALIZATION_FAILURE"
        }
        val trace = try {
            e.traceInputStream?.use { s ->
                val bytes = s.readBytes()
                // 네이티브 tombstone(바이너리)에서 읽을 수 있는 글자만 추림
                val sb = StringBuilder(); val cur = StringBuilder()
                for (b in bytes) {
                    val c = b.toInt() and 0xff
                    if (c in 32..126) cur.append(c.toChar()) else { if (cur.length >= 5) sb.append(cur).append('\n'); cur.setLength(0) }
                    if (sb.length > 12000) break
                }
                sb.toString()
            } ?: "(추가 기록 없음)"
        } catch (t: Throwable) { "(기록 읽기 실패: $t)" }
        val time = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.KOREA).format(Date(e.timestamp))
        File(filesDir, "exitinfo.txt").writeText(
            "앱 버전: ${packageManager.getPackageInfo(packageName, 0).versionName}\n" +
            "기기: ${Build.MANUFACTURER} ${Build.MODEL} / Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})\n" +
            "CPU: ${Build.SUPPORTED_ABIS.joinToString()}\n" +
            "종료 시각: $time\n종료 이유: $reason\n설명: ${e.description}\n\n$trace")
    }
}
