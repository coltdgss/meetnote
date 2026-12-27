package com.meetnote.meetnote

import android.content.Context
import android.os.Build
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Asks Google Play whether it has a newer version of this app, for
 * lib/services/play_update.dart. Only a copy that Google Play installed can
 * be asked about; any other copy answers "elsewhere" and asks nothing.
 */
class PlayUpdate(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "meetnote/play_update").setMethodCallHandler { call, result ->
            if (call.method == "check") check(result) else result.notImplemented()
        }
    }

    private fun check(result: MethodChannel.Result) {
        if (installer() != PLAY_STORE) {
            result.success("elsewhere")
            return
        }
        AppUpdateManagerFactory.create(context).appUpdateInfo
            .addOnSuccessListener {
                result.success(
                    when (it.updateAvailability()) {
                        UpdateAvailability.UPDATE_AVAILABLE,
                        UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS,
                        -> "available"
                        UpdateAvailability.UPDATE_NOT_AVAILABLE -> "latest"
                        else -> "failed"
                    },
                )
            }
            .addOnFailureListener { result.success("failed") }
    }

    private fun installer(): String? =
        runCatching {
            val pm = context.packageManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                pm.getInstallSourceInfo(context.packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                pm.getInstallerPackageName(context.packageName)
            }
        }.getOrNull()

    private companion object {
        const val PLAY_STORE = "com.android.vending"
    }
}
