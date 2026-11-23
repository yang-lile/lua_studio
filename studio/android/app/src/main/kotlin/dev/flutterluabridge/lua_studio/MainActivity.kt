package dev.flutterluabridge.lua_studio

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** `lua_studio/apk`: the app directories, and handing APKs to the installer. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lua_studio/apk")
            .setMethodCallHandler { call, result ->
                if (call.method == "directories") {
                    // Projects and keys stay private; APKs go where the
                    // FileProvider (res/xml/apk_paths.xml) can share them.
                    result.success(
                        mapOf(
                            "documents" to filesDir.absolutePath,
                            "support" to noBackupFilesDir.absolutePath,
                            "output" to (getExternalFilesDir(null) ?: filesDir).absolutePath,
                        ),
                    )
                    return@setMethodCallHandler
                }
                if (call.method != "install") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    install(File(call.arguments as String))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install", e.message, null)
                }
            }
    }

    private fun install(apk: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            // The user allows Lua Studio to install apps once.
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ),
            )
            return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.apkprovider", apk)
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }
}
