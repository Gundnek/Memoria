package cn.yooss.moodiary_native

import android.content.Context
import android.content.Intent
import android.util.Log

class AssistantKeepAlive(private val context: Context) : AssistantKeepAliveApi {
    override fun setKeepAlive(enabled: Boolean, notificationText: String, channelName: String) {
        val intent = Intent(context, AssistantKeepAliveService::class.java)
            .putExtra(AssistantKeepAliveService.EXTRA_TEXT, notificationText)
            .putExtra(AssistantKeepAliveService.EXTRA_CHANNEL_NAME, channelName)
        try {
            if (enabled) {
                context.startForegroundService(intent)
            } else {
                context.stopService(intent)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to toggle the assistant keep-alive foreground service", e)
            throw e
        }
    }

    private companion object {
        const val TAG = "AssistantKeepAlive"
    }
}
