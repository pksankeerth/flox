package com.flox.app.flox

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val systemChannelName = "com.flox.app.flox/system"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FloxExoPlayerBridge.attach(this, flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getApkCacheDir" -> {
                        result.success(cacheDir.absolutePath)
                    }
                    "getFilesDir" -> {
                        result.success(filesDir.absolutePath)
                    }
                    "getExternalFilesDir" -> {
                        result.success(getExternalFilesDir(null)?.absolutePath)
                    }
                    "getDownloadsDir" -> {
                        @Suppress("DEPRECATION")
                        val downloads = Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_DOWNLOADS
                        )
                        result.success(downloads?.absolutePath)
                    }
                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }
                    "requestInstallPackagesPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "installApk" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        if (filePath.isEmpty()) {
                            result.error("INVALID_PATH", "Empty APK file path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val ok = launchApkInstaller(filePath)
                            result.success(ok)
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }
                    "openExternalPlayer" -> {
                        val url = call.argument<String>("url")?.trim() ?: ""
                        val title = call.argument<String>("title")?.trim() ?: ""
                        val rawHeaders = call.argument<Map<String, Any?>>("headers") ?: emptyMap()
                        if (url.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(launchExternalVideoPlayer(url, title, rawHeaders))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onPause() {
        super.onPause()
        FloxExoPlayerBridge.onActivityPaused()
    }

    override fun onDestroy() {
        FloxExoPlayerBridge.detach()
        super.onDestroy()
    }

    private fun launchExternalVideoPlayer(
        url: String,
        title: String,
        rawHeaders: Map<String, Any?>
    ): Boolean {
        val uri = try {
            Uri.parse(url)
        } catch (_: Exception) {
            return false
        }

        val headerPairs = mutableListOf<String>()
        rawHeaders.forEach { (k, v) ->
            val valStr = v?.toString()?.trim().orEmpty()
            if (k.isNotBlank() && valStr.isNotEmpty()) {
                headerPairs.add(k.trim())
                headerPairs.add(valStr)
            }
        }

        fun buildViewIntent(): Intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "video/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (title.isNotEmpty()) {
                putExtra("title", title)
            }
            if (headerPairs.isNotEmpty()) {
                putExtra("headers", headerPairs.toTypedArray())
            }
        }

        val vlcIntent = buildViewIntent().apply {
            setPackage("org.videolan.vlc")
        }
        try {
            if (vlcIntent.resolveActivity(packageManager) != null) {
                startActivity(vlcIntent)
                return true
            }
        } catch (_: ActivityNotFoundException) {
            // Fall through to system chooser
        } catch (_: Exception) {
            // Fall through to system chooser
        }

        return try {
            val chooser = Intent.createChooser(buildViewIntent(), "Open stream with").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchApkInstaller(filePath: String): Boolean {
        val file = File(filePath)
        if (!file.exists()) return false
        val apkUri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        } else {
            Uri.fromFile(file)
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
        return true
    }
}
