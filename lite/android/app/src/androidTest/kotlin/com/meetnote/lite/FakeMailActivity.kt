package com.meetnote.lite

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import java.io.File

/**
 * Stand-in mail app used by the emulator check: writes down the address,
 * subject and text MeetNote Lite filled in, then closes. Sends nothing.
 */
class FakeMailActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val i = intent
        val text = buildString {
            appendLine("action=${i.action}")
            appendLine("data=${i.dataString}")
            appendLine("to=${i.getStringArrayExtra(Intent.EXTRA_EMAIL)?.joinToString(",")}")
            appendLine("subject=${i.getStringExtra(Intent.EXTRA_SUBJECT)}")
            appendLine("body<<")
            appendLine(i.getStringExtra(Intent.EXTRA_TEXT) ?: "")
            appendLine(">>")
        }
        File(filesDir, "mail.txt").writeText(text)
        finish()
    }
}
