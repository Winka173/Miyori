package com.apps.winka.miyori

import android.Manifest
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.Surface
import android.view.SurfaceHolder
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import android.util.Base64
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.KeyFactory
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import org.json.JSONObject

@UnstableApi
class MainActivity : FlutterFragmentActivity() {
    private var videoExporter: Transformer? = null
    private var documentExport: Pair<File, MethodChannel.Result>? = null
    private val saveDocumentRequest = 7561
    private var shareChannel: MethodChannel? = null
    private var shareGeneration = 0
    private var shareError = false
    private var initialViewLink: String? = null
    private var refreshSurface: SurfaceHolder? = null
    private var refreshRate = 0f
    private val refreshRequest = Runnable { requestHighRefreshRate() }
    private val refreshCallback = object : SurfaceHolder.Callback {
        override fun surfaceCreated(holder: SurfaceHolder) = hintFrameRate(holder)
        override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) =
            hintFrameRate(holder)
        override fun surfaceDestroyed(holder: SurfaceHolder) = Unit
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (savedInstanceState == null && intent?.action == Intent.ACTION_VIEW &&
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0) {
            initialViewLink = intent.dataString
        }
        super.onCreate(savedInstanceState)
        applyPrivacy(getSharedPreferences("miyori_privacy", Context.MODE_PRIVATE)
            .getBoolean("appLock", false))
        scheduleRefreshRequest()
    }

    override fun onResume() {
        super.onResume()
        scheduleRefreshRequest()
        window.decorView.post { clearFocusHighlight(window.decorView) }
    }

    override fun onDestroy() {
        window.decorView.removeCallbacks(refreshRequest)
        refreshSurface?.removeCallback(refreshCallback)
        refreshSurface = null
        super.onDestroy()
    }

    private fun scheduleRefreshRequest() {
        window.decorView.removeCallbacks(refreshRequest)
        window.decorView.post(refreshRequest)
    }

    @Suppress("DEPRECATION")
    private fun requestHighRefreshRate() {
        if (Build.VERSION.SDK_INT < 23 || isDestroyed) return
        runCatching {
            val screen = (if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay)
                ?: return
            val current = screen.mode
            val best = screen.supportedModes.filter {
                it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight
            }.maxByOrNull { it.refreshRate } ?: return
            val attrs = window.attributes
            if (attrs.preferredDisplayModeId != best.modeId) {
                attrs.preferredDisplayModeId = best.modeId
                window.attributes = attrs
            }
            if (Build.VERSION.SDK_INT >= 30) {
                refreshRate = best.refreshRate
                val holder = flutterSurface(window.decorView)?.holder
                if (holder !== refreshSurface) {
                    refreshSurface?.removeCallback(refreshCallback)
                    refreshSurface = holder
                    holder?.addCallback(refreshCallback)
                }
                holder?.let(::hintFrameRate)
            }
        }
    }

    /**
     * Android greys the whole Flutter view when a key gives it the focus;
     * Miyori draws its own ring around the control instead.
     */
    private fun clearFocusHighlight(view: View) {
        if (Build.VERSION.SDK_INT < 26) return
        view.defaultFocusHighlightEnabled = false
        if (view is ViewGroup) {
            for (index in 0 until view.childCount) clearFocusHighlight(view.getChildAt(index))
        }
    }

    private fun flutterSurface(view: View): FlutterSurfaceView? {
        if (view is FlutterSurfaceView) return view
        if (view is ViewGroup) {
            for (index in 0 until view.childCount) {
                flutterSurface(view.getChildAt(index))?.let { return it }
            }
        }
        return null
    }

    private fun hintFrameRate(holder: SurfaceHolder) {
        if (Build.VERSION.SDK_INT < 30) return
        runCatching {
            val surface = holder.surface
            if (surface.isValid) {
                surface.setFrameRate(refreshRate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
            }
        }
    }

    private fun applyPrivacy(enabled: Boolean) {
        if (enabled) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    // Widgets size their own text, so a new font size needs a redraw.
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        WidgetClock.refresh(this)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        configureShare(engine)
        WallpaperChannel.register(this, engine.dartExecutor.binaryMessenger)
        AudioChannel.register(this, engine.dartExecutor.binaryMessenger)
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/display")
            .setMethodCallHandler { call, result ->
                if (call.method == "requestHighRefreshRate") {
                    scheduleRefreshRequest()
                    result.success(null)
                } else result.notImplemented()
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/links")
            .setMethodCallHandler { call, result ->
                if (call.method == "takeLaunchLink") {
                    val link = initialViewLink
                    initialViewLink = null
                    result.success(link)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/privacy")
            .setMethodCallHandler { call, result ->
                if (call.method != "protect" || call.arguments !is Boolean) {
                    result.notImplemented()
                } else {
                    val enabled = call.arguments as Boolean
                    getSharedPreferences("miyori_privacy", Context.MODE_PRIVATE)
                        .edit().putBoolean("appLock", enabled).apply()
                    applyPrivacy(enabled)
                    result.success(null)
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/launcher")
            .setMethodCallHandler { call, result ->
                if (call.method == "shortcutLimit") {
                    result.success(if (Build.VERSION.SDK_INT >= 25)
                        getSystemService(ShortcutManager::class.java)?.maxShortcutCountPerActivity ?: 0 else 0)
                } else if (call.method == "notificationSettings") {
                    val page = if (Build.VERSION.SDK_INT >= 26)
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    startActivity(page)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/documents")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> saveDocument(call.argument<String>("path"), DocumentType.Package, result)
                    "saveCloudExport" -> saveDocument(call.argument<String>("path"), DocumentType.Cloud, result)
                    "saveExpenses" -> saveDocument(call.argument<String>("path"), DocumentType.Expenses, result)
                    "savePdf" -> saveDocument(call.argument<String>("path"), DocumentType.Pdf, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/billing")
            .setMethodCallHandler { call, result ->
                if (call.method != "verifyPlay") {
                    result.notImplemented()
                } else {
                    val data = call.argument<String>("data").orEmpty()
                    val signature = call.argument<String>("signature").orEmpty()
                    val product = call.argument<String>("product").orEmpty()
                    val publicKey = call.argument<String>("publicKey").orEmpty()
                    result.success(verifyPlay(data, signature, product, publicKey))
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/widgets")
            .setMethodCallHandler { call, result ->
                if (call.method == "pin") {
                    val manager = AppWidgetManager.getInstance(this)
                    val provider = MiyoriWidget.providers.firstOrNull { it.section == call.argument<String>("section") }
                    val accepted = provider != null && Build.VERSION.SDK_INT >= 26 &&
                        manager.isRequestPinAppWidgetSupported &&
                        manager.requestPinAppWidget(ComponentName(this, provider.javaClass), null, null)
                    result.success(accepted)
                    return@setMethodCallHandler
                }
                if (call.method != "update") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val snapshot = call.argument<String>("snapshot").orEmpty()
                val prefs = getSharedPreferences("miyori_widget", Context.MODE_PRIVATE)
                prefs.edit().remove("start").putString("snapshot", snapshot).apply()
                val manager = AppWidgetManager.getInstance(this)
                MiyoriWidget.providers.forEach { provider ->
                    val ids = manager.getAppWidgetIds(ComponentName(this, provider.javaClass))
                    provider.onUpdate(this, manager, ids)
                }
                result.success(null)
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/booth")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSettings" -> result.success(runCatching {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)))
                    }.isSuccess)
                    "cameraRationale" -> result.success(
                        shouldShowRequestPermissionRationale(Manifest.permission.CAMERA))
                    "micRationale" -> result.success(
                        shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO))
                    "saveToGallery" -> saveToGallery(call.argument<String>("path"), result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/media")
            .setMethodCallHandler { call, result ->
                val source = call.argument<String>("source")
                val target = call.argument<String>("target")
                if (source == null || target == null) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (call.method == "compressVideo") {
                    compressVideo(source, target, result)
                    return@setMethodCallHandler
                }
                if (call.method != "videoThumbnail") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                Thread {
                    val saved = runCatching {
                        val retriever = MediaMetadataRetriever()
                        try {
                            retriever.setDataSource(source)
                            val frame = if (Build.VERSION.SDK_INT >= 27) {
                                val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 480
                                val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 480
                                val scale = 480.0 / maxOf(width, height, 480)
                                retriever.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                                    (width * scale).toInt().coerceAtLeast(1), (height * scale).toInt().coerceAtLeast(1))
                            } else {
                                retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            }
                            frame?.let { bitmap ->
                                try {
                                    File(target).outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 78, it) }
                                } finally { bitmap.recycle() }
                            } == true
                        } finally { retriever.release() }
                    }.getOrDefault(false)
                    runOnUiThread { result.success(saved) }
                }.start()
            }
    }

    /** Copies a finished Photobooth print into Pictures/Miyori. Android 9 and
     *  older need a storage permission the app does not hold, so they get
     *  `false` and Dart opens the share sheet instead. */
    private fun saveToGallery(path: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29) {
            result.success(false)
            return
        }
        val source = path?.let { File(it).canonicalFile }
        val root = File(applicationInfo.dataDir).canonicalPath + File.separator
        val mime = when (source?.extension?.lowercase()) {
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            else -> null
        }
        if (source == null || mime == null || !source.path.startsWith(root) || !source.isFile) {
            result.error("invalid_image", "The print is unavailable.", null)
            return
        }
        val resolver = contentResolver
        Thread {
            val saved = runCatching {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME,
                        "miyori-photobooth-${System.currentTimeMillis()}.${source.extension.lowercase()}")
                    put(MediaStore.Images.Media.MIME_TYPE, mime)
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Miyori")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = resolver.insert(
                    MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values)
                    ?: throw IOException("Missing gallery entry")
                try {
                    val target = resolver.openOutputStream(uri, "w")
                        ?: throw IOException("Missing gallery stream")
                    source.inputStream().use { input -> target.use { input.copyTo(it) } }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                } catch (error: Exception) {
                    resolver.delete(uri, null, null)
                    throw error
                }
            }
            runOnUiThread {
                if (saved.isSuccess) result.success(true)
                else result.error("save_failed", "The print could not be saved to the gallery.", null)
            }
        }.start()
    }

    private enum class DocumentType(val mimeType: String) {
        Package("application/octet-stream"), Cloud("application/zip"), Expenses("text/csv"), Pdf("application/pdf")
    }

    private fun saveDocument(path: String?, documentType: DocumentType, result: MethodChannel.Result) {
        if (documentExport != null) {
            result.error("export_busy", "A document picker is already open.", null)
            return
        }
        val source = path?.let { File(it).canonicalFile }
        val root = cacheDir.canonicalPath + File.separator
        val validFormat = when (documentType) {
            DocumentType.Package -> source?.extension == "miyori"
            DocumentType.Cloud -> source?.path?.startsWith(root + "miyori-cloud-export-") == true &&
                Regex("miyori-cloud-\\d{4}-\\d{2}-\\d{2}\\.zip").matches(source.name)
            DocumentType.Expenses -> source != null && source.parentFile?.canonicalPath == cacheDir.canonicalPath &&
                source.name.matches(Regex("miyori-expenses-[0-9a-f-]{36}\\.csv"))
            DocumentType.Pdf -> source != null && source.parentFile?.canonicalPath == cacheDir.canonicalPath &&
                source.name.matches(Regex("miyori-(journal|book)-[0-9a-f-]{36}\\.pdf"))
        }
        if (source == null || !source.path.startsWith(root) ||
            !validFormat || !source.isFile) {
            result.error("invalid_package", "The export file is unavailable.", null)
            return
        }
        documentExport = source to result
        val chooser = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = documentType.mimeType
            putExtra(Intent.EXTRA_TITLE, source.name)
        }
        try {
            startActivityForResult(chooser, saveDocumentRequest)
        } catch (_: android.content.ActivityNotFoundException) {
            documentExport = null
            result.error("picker_unavailable", "No Files provider is available on this device.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveDocumentRequest) return
        val (source, result) = documentExport ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            documentExport = null
            result.success(false)
            return
        }
        Thread {
            val saved = runCatching {
                val target = contentResolver.openOutputStream(uri, "w")
                    ?: throw IOException("Missing document stream")
                source.inputStream().use { input -> target.use { input.copyTo(it) } }
            }
            runOnUiThread {
                documentExport = null
                if (saved.isSuccess) result.success(true)
                else result.error("save_failed", "The provider could not save this file.", null)
            }
        }.start()
    }

    private fun configureShare(engine: FlutterEngine) {
        shareChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "miyori/share_in").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "clear") {
                    shareGeneration++
                    shareError = false
                    setIntent(Intent(this@MainActivity, MainActivity::class.java))
                } else if (call.method != "take" && call.method != "finish") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val method = call.method
                val batch = call.arguments as? String
                val generation = shareGeneration
                val context = applicationContext
                IncomingShare.worker.execute {
                    val outcome = runCatching {
                        when (method) {
                            "clear" -> { IncomingShare.clear(context); null }
                            "finish" -> { IncomingShare.finish(context, batch.orEmpty()); null }
                            else -> IncomingShare.peek(context)
                        }
                    }
                    runOnUiThread {
                        val data = outcome.getOrNull()
                        when {
                            generation != shareGeneration -> result.success(null)
                            outcome.isFailure -> result.error("share_unavailable", "The share inbox could not be read or cleared.", null)
                            method == "take" && data == null && shareError -> {
                                shareError = false
                                result.error("invalid_share", "Could not queue the shared items. Check their size and type, or review queued shares first.", null)
                            }
                            else -> result.success(data)
                        }
                    }
                }
            }
        }
        if (IncomingShare.accepts(intent)) receiveShare(intent)
    }

    private fun receiveShare(incoming: Intent) {
        val generation = shareGeneration
        val context = applicationContext
        setIntent(Intent(this, MainActivity::class.java))
        IncomingShare.worker.execute {
            val accepted = runCatching { IncomingShare.enqueue(context, incoming) }.isSuccess
            runOnUiThread {
                if (generation == shareGeneration) {
                    if (!accepted) shareError = true
                    shareChannel?.invokeMethod("received", null)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (IncomingShare.accepts(intent)) receiveShare(intent)
    }

    private fun verifyPlay(data: String, signed: String, product: String, key: String): Boolean =
        runCatching {
            val receipt = JSONObject(data)
            val purchaseMatches = receipt.optString("packageName") == packageName &&
                receipt.optString("productId") == product &&
                receipt.optInt("purchaseState", -1) == 0
            if (!purchaseMatches || product.isBlank()) return false
            val publicKey = KeyFactory.getInstance("RSA")
                .generatePublic(X509EncodedKeySpec(Base64.decode(key, Base64.DEFAULT)))
            val verifier = Signature.getInstance("SHA1withRSA")
            verifier.initVerify(publicKey)
            verifier.update(data.toByteArray(Charsets.UTF_8))
            verifier.verify(Base64.decode(signed, Base64.DEFAULT))
        }.getOrDefault(false)

    private fun compressVideo(source: String, target: String, result: MethodChannel.Result) {
        if (videoExporter != null) {
            result.error("busy", "Another video is being optimized.", null)
            return
        }

        val handler = Handler(Looper.getMainLooper())
        val expire = Runnable {
            val current = videoExporter ?: return@Runnable
            videoExporter = null
            current.cancel()
            result.error("timeout", "The video took too long to optimize.", null)
        }
        try {
            val encoder = DefaultEncoderFactory.Builder(this)
                .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(2_500_000).build())
                .build()
            val exporter = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoder)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        if (videoExporter == null) return
                        handler.removeCallbacks(expire)
                        videoExporter = null
                        result.success(true)
                    }

                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        if (videoExporter == null) return
                        handler.removeCallbacks(expire)
                        videoExporter = null
                        result.error("export_failed", "This video could not be optimized on the device.", null)
                    }
                }).build()

            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(source))))
                .setEffects(Effects(emptyList(), listOf(Presentation.createForHeight(720))))
                .build()
            videoExporter = exporter
            handler.postDelayed(expire, 180_000)
            exporter.start(item, target)
        } catch (_: RuntimeException) {
            handler.removeCallbacks(expire)
            videoExporter = null
            result.error("export_failed", "This video could not be optimized on the device.", null)
        }
    }
}

