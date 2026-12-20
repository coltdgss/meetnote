package com.meetnote.meetnote

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent

/**
 * "Record during calls" helper. It reads nothing on the screen and does
 * nothing by itself.
 *
 * Android gives the microphone to the call app during a phone call or a
 * Zalo, Zoom, Meet, Lark... call, and silences every other recorder. The one
 * exception it makes for ordinary apps is an app with an enabled
 * accessibility service, which may keep recording with the voice-recognition
 * source (AOSP AudioPolicyService, "isA11yOnTop"). Turning this service on
 * is how the user lets MeetNote keep hearing the room, and the other side of
 * the call on the loudspeaker, while a call runs.
 */
class CallHelperService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    companion object {
        /** Whether the user has turned the helper on in Accessibility settings. */
        fun isEnabled(context: Context): Boolean {
            val me = ComponentName(context, CallHelperService::class.java)
            val list = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            return list.split(':').any {
                ComponentName.unflattenFromString(it) == me
            }
        }
    }
}
