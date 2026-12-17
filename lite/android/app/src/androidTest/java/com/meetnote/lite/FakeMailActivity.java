package com.meetnote.lite;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/**
 * Stand-in mail app used by the emulator check: writes down the address,
 * subject and text MeetNote Lite filled in, then closes. Sends nothing.
 * Plain Java: the test APK carries no Kotlin library of its own.
 */
public class FakeMailActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Intent i = getIntent();
        String[] to = i.getStringArrayExtra(Intent.EXTRA_EMAIL);
        String body = i.getStringExtra(Intent.EXTRA_TEXT);
        StringBuilder text = new StringBuilder()
                .append("action=").append(i.getAction()).append('\n')
                .append("data=").append(i.getDataString()).append('\n')
                .append("to=").append(to == null ? "null" : String.join(",", to)).append('\n')
                .append("subject=").append(i.getStringExtra(Intent.EXTRA_SUBJECT)).append('\n')
                .append("body<<\n").append(body == null ? "" : body).append("\n>>\n");
        try (FileOutputStream out = new FileOutputStream(new File(getFilesDir(), "mail.txt"))) {
            out.write(text.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Exception e) {
            // Nothing written: the check reports it.
        }
        finish();
    }
}
