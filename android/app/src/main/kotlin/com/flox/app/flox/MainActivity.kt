package com.flox.app.flox

import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.flox.app.flox/external_player"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "launchExternalPlayer" -> {
                        val url = call.argument<String>("url") ?: ""
                        val title = call.argument<String>("title") ?: "FLOX Stream"
                        val pkg = call.argument<String>("packageName") ?: ""
                        val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                        if (url.isEmpty()) {
                            result.error("INVALID_URL", "Empty stream URL", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val launched = launchVideoIntent(url, title, pkg, headers)
                            result.success(launched)
                        } catch (e: Exception) {
                            result.error("LAUNCH_FAILED", e.message, null)
                        }
                    }
                    "getApkCacheDir" -> {
                        result.success(cacheDir.absolutePath)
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
                    else -> result.notImplemented()
                }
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

    private fun launchVideoIntent(
        url: String,
        title: String,
        packageName: String,
        headers: Map<String, String>
    ): Boolean {
        val uri = Uri.parse(url)
        val baseIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "video/*")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra("title", title)
            putExtra(Intent.EXTRA_TITLE, title)
            if (headers.isNotEmpty()) {
                val flatHeaders = ArrayList<String>(headers.size * 2)
                for ((k, v) in headers) {
                    flatHeaders.add(k)
                    flatHeaders.add(v)
                }
                putExtra("headers", flatHeaders.toTypedArray())
                val ua = headers["User-Agent"] ?: headers["user-agent"]
                if (!ua.isNullOrEmpty()) {
                    putExtra("User-Agent", ua)
                }
            }
        }

        if (packageName.isNotEmpty() && packageName != "ask") {
            val specific = Intent(baseIntent).apply { setPackage(packageName) }
            if (specific.resolveActivity(packageManager) != null) {
                startActivity(specific)
                return true
            }
        }

        val chooser = Intent.createChooser(baseIntent, "Open with Player").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(chooser)
        return true
    }
}
