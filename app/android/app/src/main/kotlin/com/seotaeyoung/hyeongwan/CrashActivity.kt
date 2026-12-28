package com.seotaeyoung.hyeongwan

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.io.File

/** 지난번 비정상 종료 원인을 보여주는 화면 (Flutter 없이 동작) */
class CrashActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val files = listOf(File(filesDir, "exitinfo.txt"), File(filesDir, "crash.txt"))
        val text = files.filter { it.exists() }.joinToString("\n\n----------\n\n") { it.readText() }.ifEmpty { "기록 없음" }
        val pad = (16 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad * 2, pad, pad) }
        root.addView(TextView(this).apply { textSize = 18f; setText("앱이 비정상 종료됐어요. 아래 내용을 복사해서 Claude에게 보내 주세요.") })
        root.addView(Button(this).apply {
            setText("내용 복사")
            setOnClickListener {
                (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("crash", text))
                Toast.makeText(this@CrashActivity, "복사했어요", Toast.LENGTH_SHORT).show()
            }
        })
        root.addView(Button(this).apply {
            setText("기록 지우고 다시 실행")
            setOnClickListener { files.forEach { it.delete() }; startActivity(Intent(this@CrashActivity, MainActivity::class.java)); finish() }
        })
        root.addView(ScrollView(this).apply { addView(TextView(this@CrashActivity).apply { textSize = 11f; setTextIsSelectable(true); setText(text) }) })
        setContentView(root)
    }
}
