package com.fileshare.app.client_flutter

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.fshare.app/platform"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToPublicDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val relativePath = call.argument<String>("relativePath")
                        val mimeType =
                            call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("invalid_args", "sourcePath and fileName required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val saved = saveToPublicDownloads(
                                sourcePath = sourcePath,
                                fileName = fileName,
                                relativePath = relativePath,
                                mimeType = mimeType
                            )
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error("save_failed", e.message, null)
                        }
                    }

                    "requestTransferPermissions" -> {
                        requestRuntimePermissions()
                        result.success(true)
                    }

                    "updateTransferNotification" -> {
                        val active = call.argument<Boolean>("active") ?: false
                        val title = call.argument<String>("title") ?: "F-Share"
                        val body = call.argument<String>("body") ?: ""
                        val progress = call.argument<Int>("progress") ?: -1
                        updateForegroundTransferNotification(active, title, body, progress)
                        result.success(true)
                    }

                    "openDownloadsApp" -> {
                        try {
                            val intent = Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun requestRuntimePermissions() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val toRequest = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            toRequest.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (toRequest.isNotEmpty()) {
            requestPermissions(toRequest.toTypedArray(), 9001)
        }
    }

    private fun updateForegroundTransferNotification(
        active: Boolean,
        title: String,
        body: String,
        progress: Int
    ) {
        if (!active) {
            val stopIntent = Intent(this, FShareTransferService::class.java).apply {
                action = FShareTransferService.ACTION_STOP
            }
            stopService(stopIntent)
            return
        }
        val intent = Intent(this, FShareTransferService::class.java).apply {
            action = FShareTransferService.ACTION_UPDATE
            putExtra(FShareTransferService.EXTRA_TITLE, title)
            putExtra(FShareTransferService.EXTRA_BODY, body)
            putExtra(FShareTransferService.EXTRA_PROGRESS, progress)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun saveToPublicDownloads(
        sourcePath: String,
        fileName: String,
        relativePath: String?,
        mimeType: String
    ): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) {
            throw IllegalStateException("Verified file missing at $sourcePath")
        }

        val subFolder = extractSafeSubfolder(relativePath)
        val folderPath = if (subFolder.isEmpty()) {
            "${Environment.DIRECTORY_DOWNLOADS}/F-Share"
        } else {
            "${Environment.DIRECTORY_DOWNLOADS}/F-Share/$subFolder"
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, folderPath)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore Downloads insert returned null")

            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(srcFile).use { input ->
                        input.copyTo(out, 65536)
                    }
                } ?: throw IllegalStateException("Could not open MediaStore output stream")

                val publish = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, publish, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            srcFile.delete()
            return "Downloads/F-Share${if (subFolder.isEmpty()) "" else "/$subFolder"}/$fileName"
        }

        @Suppress("DEPRECATION")
        val legacyRoot = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val targetDir = if (subFolder.isEmpty()) {
            File(legacyRoot, "F-Share")
        } else {
            File(File(legacyRoot, "F-Share"), subFolder)
        }
        targetDir.mkdirs()
        val destFile = File(targetDir, fileName)
        FileInputStream(srcFile).use { input ->
            destFile.outputStream().use { out ->
                input.copyTo(out, 65536)
            }
        }
        srcFile.delete()
        return destFile.absolutePath
    }

    private fun extractSafeSubfolder(relativePath: String?): String {
        if (relativePath.isNullOrBlank()) return ""
        val cleaned = relativePath.replace("\\", "/").trim('/')
        val lastSlash = cleaned.lastIndexOf('/')
        if (lastSlash <= 0) return ""
        val dirOnly = cleaned.substring(0, lastSlash)
        return dirOnly
            .split('/')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
            .joinToString("/")
    }
}
