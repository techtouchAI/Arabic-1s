package com.techtouchai.bayan

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "com.techtouchai.bayan/media_store"
        private const val UPDATER_CHANNEL = "com.techtouchai.bayan/updater"
        private const val DOCUMENT_SAVE_REQUEST = 8216
    }

    private var pendingDocument: ByteArray? = null
    private var pendingDocumentResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "saveImageToGallery" || call.method == "savePdfToDownloads") {
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName")
                if (bytes == null || bytes.isEmpty() || fileName.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "Missing file bytes or fileName", null)
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    val isPdf = call.method == "savePdfToDownloads"
                    val validName = if (isPdf) fileName.matches(Regex("[A-Za-z0-9_-]+\\.pdf"))
                        else fileName.endsWith(".png", ignoreCase = true) &&
                            !fileName.contains('/') && !fileName.contains('\\')
                    if (!validName || fileName.length > 255) {
                        result.error("INVALID_ARGS", "Invalid file name", null)
                        return@setMethodCallHandler
                    }
                    if (pendingDocumentResult != null) {
                        result.error("SAVE_IN_PROGRESS", "Another save is in progress", null)
                        return@setMethodCallHandler
                    }
                    pendingDocument = bytes
                    pendingDocumentResult = result
                    try {
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = if (isPdf) "application/pdf" else "image/png"
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, DOCUMENT_SAVE_REQUEST)
                    } catch (e: Exception) {
                        pendingDocument = null
                        pendingDocumentResult = null
                        result.error("SAVE_FAILED", e.message ?: "No document picker available", null)
                    }
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val savedLocation = if (call.method == "savePdfToDownloads") {
                            savePdfToDownloads(bytes, fileName)
                        } else {
                            savePngToMediaStore(bytes, fileName)
                        }
                        runOnUiThread { result.success(savedLocation) }
                    } catch (e: Exception) {
                        runOnUiThread {
                            result.error("SAVE_FAILED", e.message ?: "Save failed", null)
                        }
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UPDATER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstallPackages" -> result.success(canInstallPackages())
                "openInstallPermissionSettings" -> result.success(openInstallPermissionSettings())
                "installPackage" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing package path", null)
                    } else {
                        result.success(installPackage(File(path)))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** True when this app may launch the system package installer. Android 8+
     *  gates that behind the per-app «تثبيت تطبيقات غير معروفة» permission. */
    private fun canInstallPackages(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()

    /** Opens the system screen where the teacher grants that permission to
     *  this app; the update dialog then retries the install.
     *
     *  Some ROMs/older builds do not expose the per-package page, so the
     *  caller gets `false` and the UI can point at the app's own settings
     *  instead of failing silently. */
    private fun openInstallPermissionSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val intents = listOf(
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ),
            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES),
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"),
            ),
        )
        for (intent in intents) {
            if (intent.resolveActivity(packageManager) == null) continue
            try {
                startActivity(intent)
                return true
            } catch (e: ActivityNotFoundException) {
                // Try the next, less specific screen.
            } catch (e: SecurityException) {
                // Some OEM settings pages refuse a package URI.
            }
        }
        return false
    }

    /** Hands a downloaded APK to the system installer through a content URI
     *  (a raw `file://` URI is rejected with FileUriExposedException).
     *
     *  The shared certificate is what lets the installer replace the existing
     *  copy; when the APK is signed with another key Android refuses and no
     *  user data is touched. */
    private fun installPackage(apk: File): Boolean {
        if (!apk.isFile) return false
        // Android 8+ refuses the installer until the teacher grants
        // «تثبيت تطبيقات غير معروفة» to this app; reporting false lets the
        // dialog keep the downloaded package and ask to grant it first.
        if (!canInstallPackages()) return false
        return try {
            val uri: Uri = FileProvider.getUriForFile(
                this,
                "$packageName.update_files",
                apk,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: IllegalArgumentException) {
            false
        }
    }

    @Deprecated("Android document picker callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != DOCUMENT_SAVE_REQUEST) return
        val result = pendingDocumentResult ?: return
        val bytes = pendingDocument
        pendingDocument = null
        pendingDocumentResult = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return
        }
        val uri = data.data!!
        if (bytes == null) {
            result.error("SAVE_FAILED", "File contents unavailable", null)
            return
        }
        Thread {
            try {
                applicationContext.contentResolver.openOutputStream(uri, "w")?.use { stream ->
                    stream.write(bytes)
                    stream.flush()
                } ?: throw IOException("Unable to open document")
                runOnUiThread { result.success(uri.toString()) }
            } catch (e: Exception) {
                runOnUiThread { result.error("SAVE_FAILED", e.message ?: "Save failed", null) }
            }
        }.start()
    }

    private fun savePdfToDownloads(bytes: ByteArray, fileName: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        if (!fileName.matches(Regex("[A-Za-z0-9_-]+\\.pdf"))) {
            throw IOException("Invalid PDF file name")
        }
        val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/Bayan"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
            put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val resolver = applicationContext.contentResolver
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Unable to create PDF")
        try {
            resolver.openOutputStream(uri)?.use { stream ->
                stream.write(bytes)
                stream.flush()
            } ?: throw IOException("Unable to open PDF output stream")
            resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
            return "$relativePath/$fileName"
        } catch (e: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw e
        }
    }

    private fun savePngToMediaStore(bytes: ByteArray, fileName: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return null
        }
        val relativePath = "${Environment.DIRECTORY_PICTURES}/Bayan"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val resolver = applicationContext.contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Unable to create MediaStore image entry")
        try {
            resolver.openOutputStream(uri)?.use { stream ->
                stream.write(bytes)
                stream.flush()
            } ?: throw IOException("Unable to open MediaStore output stream")
            val completeValues = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            resolver.update(uri, completeValues, null, null)
            return "$relativePath/$fileName"
        } catch (e: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw e
        }
    }
}
