package com.fotografia.fotografia

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var pendingPick: MethodChannel.Result? = null
    private val pickedUris = mutableMapOf<String, Uri>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Used by the in-app update check to open the APK download URL in the
        // device browser (Android still asks the user to confirm installation).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zora/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.arguments as? String
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // Android document picker (SAF) for importing photos and RAW files.
        // The gallery photo picker used by image_picker can hide DNG files or
        // rename them, so Zora lets the user pick any file from any folder.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zora/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFiles" -> {
                        val limit = (call.arguments as? Map<*, *>)?.get("limit") as? Int ?: 24
                        launchFilePicker(limit.coerceIn(1, 50), result)
                    }
                    "readFile" -> {
                        val token = (call.arguments as? Map<*, *>)?.get("token") as? String
                        readPickedFile(token, result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchFilePicker(limit: Int, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "A file picker is already open.", null)
            return
        }
        pendingPick = result
        // Regular "Choose photos…" buttons use the normal device gallery
        // (image_picker). This file-browser action is the separate "RAW / DNG…"
        // button; ACTION_GET_CONTENT with a chooser offers Gallery / Photos /
        // Files, and "*/*" keeps DNG selectable no matter which MIME type
        // (image/x-adobe-dng, image/dng, application/octet-stream, ...) the
        // provider reports. Unsupported files are skipped on the Dart side.
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        try {
            startActivityForResult(
                Intent.createChooser(intent, "Select RAW / DNG photo"),
                REQUEST_PICK_FILES,
            )
        } catch (e: Exception) {
            pendingPick = null
            result.error("unavailable", e.message ?: "No file picker available.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_PICK_FILES) {
            val result = pendingPick
            pendingPick = null
            if (result == null) {
                super.onActivityResult(requestCode, resultCode, data)
                return
            }
            if (resultCode != Activity.RESULT_OK || data == null) {
                result.success(emptyList<Map<String, String>>())
                return
            }
            pickedUris.clear()
            val uris = mutableListOf<Uri>()
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }
            val out = mutableListOf<Map<String, String>>()
            for (uri in uris.distinct().take(50)) {
                val token = UUID.randomUUID().toString()
                pickedUris[token] = uri
                out.add(mapOf("token" to token, "name" to safeDisplayName(uri)))
            }
            result.success(out)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun readPickedFile(token: String?, result: MethodChannel.Result) {
        val uri = token?.let { pickedUris[it] }
        if (uri == null) {
            result.success(null)
            return
        }
        Thread {
            val path = copyToCache(uri)
            runOnUiThread { result.success(path) }
        }.start()
    }

    private fun copyToCache(uri: Uri): String? {
        return try {
            val name = safeDisplayName(uri)
            val dir = File(cacheDir, "zora_picked/${UUID.randomUUID()}")
            if (!dir.exists() && !dir.mkdirs()) return null
            val outFile = File(dir, name)
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { inputStream ->
                outFile.outputStream().use { outputStream ->
                    inputStream.copyTo(outputStream, 64 * 1024)
                }
            }
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun safeDisplayName(uri: Uri): String {
        var name = ""
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    name = cursor.getString(0) ?: ""
                }
            }
        } catch (_: Exception) {
        }
        if (name.isBlank()) {
            name = uri.lastPathSegment?.substringAfterLast('/') ?: "Photo"
        }
        name = name.replace("..", "_").replace("/", "_").replace("\\", "_").replace("\u0000", "").trim()
        if (name.isEmpty()) name = "Photo"
        if (!name.contains('.')) {
            name += extensionForMime(contentResolver.getType(uri))
        }
        if (name.length > 120) {
            val dot = name.lastIndexOf('.')
            name = if (dot > 0 && name.length - dot <= 12) {
                name.substring(0, 110) + name.substring(dot)
            } else {
                name.substring(0, 120)
            }
        }
        return name
    }

    private fun extensionForMime(mime: String?): String {
        return when (mime?.lowercase()) {
            "image/jpeg" -> ".jpg"
            "image/png" -> ".png"
            "image/webp" -> ".webp"
            "image/heic", "image/heif" -> ".heic"
            "image/x-adobe-dng", "image/dng" -> ".dng"
            "image/tiff" -> ".tif"
            else -> ""
        }
    }

    companion object {
        private const val REQUEST_PICK_FILES = 41273
    }
}
