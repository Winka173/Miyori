package com.apps.winka.miyori

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONObject

internal object IncomingShare {
    private val extensionByType = mapOf(
        "image/jpeg" to "jpg", "image/png" to "png", "image/webp" to "webp",
        "image/gif" to "gif", "image/heic" to "heic", "image/heif" to "heif",
        "video/mp4" to "mp4", "video/quicktime" to "mov", "video/webm" to "webm",
        "video/3gpp" to "3gp",
    )
    private const val maxMedia = 48L * 1024 * 1024
    private const val maxPackage = 513L * 1024 * 1024
    private const val maxBatches = 4
    private val batchName = Regex("""\d{13}-[0-9a-f-]{36}""")
    private val fileName = Regex("""[0-9a-f-]{36}\.[a-z0-9]{1,8}""")
    val worker = Executors.newSingleThreadExecutor()

    fun accepts(intent: Intent?): Boolean =
        intent?.action == Intent.ACTION_SEND || intent?.action == Intent.ACTION_SEND_MULTIPLE

    private fun root(context: Context) = File(context.noBackupFilesDir, "miyori-share")

    fun enqueue(context: Context, intent: Intent) {
        val directory = root(context)
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException("Inbox unavailable")
        val current = completedBatches(directory)
        if (current.size >= maxBatches) throw IOException("Inbox full")
        discardIncomplete(directory)
        val token = "${System.currentTimeMillis().toString().padStart(13, '0')}-${UUID.randomUUID()}"
        val staging = File(directory, "pending-$token")
        if (!staging.mkdir()) throw IOException("Inbox unavailable")
        try {
            val manifest = copyParts(context, intent, staging)
            File(staging, "manifest.json").writeText(manifest.toString())
            if (!staging.renameTo(File(directory, token))) throw IOException("Could not save shared items")
        } finally {
            if (staging.isDirectory) staging.deleteRecursively()
        }
    }

    fun peek(context: Context): Map<String, Any>? {
        val directory = root(context)
        discardIncomplete(directory)
        for (folder in completedBatches(directory)) {
            val payload = runCatching {
                val manifest = File(folder, "manifest.json")
                if (!manifest.isFile || manifest.length() > 48 * 1024) throw IOException("Invalid manifest")
                val data = JSONObject(manifest.readText())
                val attachments = data.getJSONArray("files")
                if (attachments.length() > 8) throw IOException("Invalid batch")
                val files = (0 until attachments.length()).map { index ->
                    val entry = attachments.getJSONObject(index)
                    val name = entry.getString("name")
                    if (!fileName.matches(name)) throw IOException("Invalid attachment")
                    val file = File(folder, name)
                    if (!file.isFile) throw IOException("Attachment unavailable")
                    mapOf("path" to file.path, "kind" to entry.getString("kind"))
                }
                mapOf("batch" to folder.name, "files" to files, "text" to data.getString("text"))
            }.getOrNull()
            if (payload != null) return payload
            folder.deleteRecursively()
        }
        return null
    }

    private fun completedBatches(directory: File) = directory.listFiles()
        ?.filter { it.isDirectory && batchName.matches(it.name) }
        ?.sortedBy { it.name }
        .orEmpty()

    private fun discardIncomplete(directory: File) {
        directory.listFiles()?.filter {
            it.isDirectory && it.name.startsWith("pending-") &&
                batchName.matches(it.name.removePrefix("pending-"))
        }?.forEach { it.deleteRecursively() }
    }

    fun finish(context: Context, token: String) {
        if (!batchName.matches(token)) return
        val folder = File(root(context), token)
        if (folder.exists() && !folder.deleteRecursively()) throw IOException("Unable to clear share")
    }

    fun clear(context: Context) {
        val directory = root(context)
        for (folder in completedBatches(directory)) finish(context, folder.name)
        discardIncomplete(directory)
        context.cacheDir.listFiles()?.filter { it.name.startsWith("miyori-shared-") }
            ?.forEach { it.delete() }
    }

    @Suppress("DEPRECATION")
    private fun copyParts(context: Context, intent: Intent, folder: File): JSONObject {
        val uris = linkedSetOf<Uri>()
        val clip = intent.clipData
        if (clip != null) {
            for (index in 0 until minOf(clip.itemCount, 9)) clip.getItemAt(index).uri?.let(uris::add)
        }
        val multiple = intent.action == Intent.ACTION_SEND_MULTIPLE
        if (Build.VERSION.SDK_INT >= 33) {
            if (multiple) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)?.let(uris::addAll)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)?.let(uris::add)
            }
        } else if (multiple) {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let(uris::addAll)
        } else {
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let(uris::add)
        }
        if (uris.size > 8) throw IOException("Too many shared items")
        val files = JSONArray()
        for (uri in uris) {
            if (uri.scheme != "content") throw IOException("Unsupported source")
            val resolver = context.contentResolver
            val type = resolver.getType(uri) ?: intent.type.orEmpty()
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
            val packageFile = name?.endsWith(".miyori", ignoreCase = true) == true
            if (packageFile && uris.size != 1) throw IOException("Open one package at a time")
            val extension = if (packageFile) "miyori" else
                extensionByType[type] ?: extensionByType[intent.type] ?: throw IOException("File type unavailable")
            val target = File(folder, "${UUID.randomUUID()}.$extension")
            files.put(JSONObject().put("name", target.name).put("kind", if (packageFile) "package" else type))
            val limit = if (packageFile) maxPackage else maxMedia
            val input = resolver.openInputStream(uri) ?: throw IOException("Missing attachment")
            input.use { source ->
                target.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    var total = 0L
                    while (true) {
                        val count = source.read(buffer)
                        if (count < 0) break
                        total += count
                        if (total > limit) throw IOException("Attachment is too large")
                        output.write(buffer, 0, count)
                    }
                    if (total == 0L) throw IOException("Empty attachment")
                }
            }
        }
        val text = if (intent.type == "text/plain") {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                ?: clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString().orEmpty()
        } else ""
        if (text.length > 8000) throw IOException("Shared text is too long")
        if (files.length() == 0 && text.isBlank()) throw IOException("Empty batch")
        return JSONObject().put("files", files).put("text", text)
    }
}

