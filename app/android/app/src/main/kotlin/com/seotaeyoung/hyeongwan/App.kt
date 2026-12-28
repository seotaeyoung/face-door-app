package com.seotaeyoung.hyeongwan

import android.app.Application
import android.content.Context
import android.os.Build
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/** 앱이 비정상 종료되면 원인을 파일로 남겨, 다음 실행 때 화면에 보여준다. */
class App : Application() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            try {
                val sw = StringWriter()
                e.printStackTrace(PrintWriter(sw))
                val info = "기기: ${Build.MANUFACTURER} ${Build.MODEL} / Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})\n" +
                        "CPU: ${Build.SUPPORTED_ABIS.joinToString()}\n스레드: ${t.name}\n\n$sw"
                File(base.filesDir, "crash.txt").writeText(info)
            } catch (_: Throwable) {}
            prev?.uncaughtException(t, e)
        }
    }
}
