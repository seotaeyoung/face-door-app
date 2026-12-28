package com.seotaeyoung.hyeongwan

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/** 15분마다 소형 PC의 /api/notify 를 확인해서 알림을 띄운다. (Firebase 없이 동작) */
class NotifyWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {

    companion object {
        const val EXTRA_OPEN = "open_target"
        private const val CHANNEL = "door"
        private const val WORK = "door-notify"

        fun schedule(ctx: Context) {
            val req = PeriodicWorkRequestBuilder<NotifyWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(ctx).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req)
        }
    }

    override fun doWork(): Result {
        // Flutter shared_preferences 가 쓰는 파일에서 설정 읽기
        val prefs = applicationContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val base = prefs.getString("flutter.server_url", null) ?: return Result.success()
        val token = prefs.getString("flutter.api_token", null) ?: return Result.success()
        if (token.isEmpty()) return Result.success()

        return try {
            val body = request("$base/api/notify", token, "GET") ?: return Result.success()
            val items = JSONObject(body).optJSONArray("items") ?: return Result.success()
            if (items.length() == 0) return Result.success()
            val shown = prefs.getStringSet("native.shown_ids", emptySet())!!.toMutableSet()
            var newCount = 0
            for (i in 0 until items.length()) {
                val it = items.getJSONObject(i)
                val id = it.optString("id")
                if (id in shown) continue
                notify(id.hashCode(), it.optString("title"), it.optString("body"), it.optString("open", "door"))
                shown.add(id); newCount++
            }
            // 최근 것만 기억
            prefs.edit().putStringSet("native.shown_ids", shown.toList().takeLast(50).toSet()).apply()
            if (newCount > 0) request("$base/api/notify/ack", token, "POST")
            Result.success()
        } catch (e: Exception) {
            Result.success() // Tailscale 꺼짐 등: 다음 주기에 다시 시도
        }
    }

    private fun request(url: String, token: String, method: String): String? {
        val c = URL(url).openConnection() as HttpURLConnection
        c.requestMethod = method
        c.connectTimeout = 8000
        c.readTimeout = 8000
        c.setRequestProperty("X-Token", token)
        if (method == "POST") {
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write("{}".toByteArray()) }
        }
        return try {
            if (c.responseCode == 200) c.inputStream.bufferedReader().readText() else null
        } finally {
            c.disconnect()
        }
    }

    private fun notify(id: Int, title: String, text: String, open: String) {
        val ctx = applicationContext
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "현관 알림", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val intent = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN, open)
        }
        val pi = PendingIntent.getActivity(ctx, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_door)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        try {
            NotificationManagerCompat.from(ctx).notify(id, n)
        } catch (_: SecurityException) {
            // 알림 권한이 없으면 조용히 넘어감
        }
    }
}
