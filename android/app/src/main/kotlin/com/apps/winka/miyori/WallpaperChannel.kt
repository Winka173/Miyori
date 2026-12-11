package com.apps.winka.miyori

import android.app.Activity
import android.app.WallpaperManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * `miyori/wallpaper`: sets a finished Couple Wallpaper PNG as the home and/or
 * lock screen wallpaper. Only files inside the app's private data directory
 * are accepted. Uses the normal SET_WALLPAPER permission; nothing is read
 * from the current wallpaper.
 */
object WallpaperChannel {
    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "miyori/wallpaper").setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> {
                    val manager = WallpaperManager.getInstance(activity)
                    result.success(manager.isWallpaperSupported && manager.isSetWallpaperAllowed)
                }
                "set" -> set(activity, call.argument<String>("path"), call.argument<String>("target"), result)
                else -> result.notImplemented()
            }
        }
    }

    private fun set(activity: Activity, path: String?, target: String?, result: MethodChannel.Result) {
        val source = path?.let { File(it).canonicalFile }
        val root = File(activity.applicationInfo.dataDir).canonicalPath + File.separator
        if (source == null || source.extension.lowercase() != "png" ||
            !source.path.startsWith(root) || !source.isFile) {
            result.error("invalid_image", "The wallpaper is unavailable.", null)
            return
        }
        val which = when (target) {
            "home" -> WallpaperManager.FLAG_SYSTEM
            "lock" -> WallpaperManager.FLAG_LOCK
            "both" -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
            else -> {
                result.error("invalid_target", "Choose the home or lock screen.", null)
                return
            }
        }
        val manager = WallpaperManager.getInstance(activity)
        if (!manager.isWallpaperSupported || !manager.isSetWallpaperAllowed) {
            result.success(false)
            return
        }
        Thread {
            val saved = runCatching {
                source.inputStream().use { manager.setStream(it, null, true, which) }
            }
            activity.runOnUiThread {
                if (saved.isSuccess) result.success(true)
                else result.error("set_failed", "The wallpaper could not be set.", null)
            }
        }.start()
    }
}
