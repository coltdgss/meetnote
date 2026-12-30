package com.meetnote.meetnote

import android.content.Context
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.IntegrityTokenRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Gets Google Play's signed statement about this copy of the app and this
 * device, for lib/services/app_check.dart (commercial edition). Only the
 * server can read it. Answers null when Google Play gives none.
 */
class AppCheck(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "meetnote/app_check").setMethodCallHandler { call, result ->
            val nonce = call.arguments as? String
            if (call.method == "proof" && nonce != null) proof(nonce, result) else result.notImplemented()
        }
    }

    private fun proof(nonce: String, result: MethodChannel.Result) {
        IntegrityManagerFactory.create(context)
            .requestIntegrityToken(IntegrityTokenRequest.builder().setNonce(nonce).build())
            .addOnSuccessListener { result.success(it.token()) }
            .addOnFailureListener { result.success(null) }
    }
}
