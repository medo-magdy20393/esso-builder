package com.eslam.ghbuilder

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingSafResult: MethodChannel.Result? = null
    private var pendingSafSource: File? = null

    companion object {
        private const val REQUEST_CREATE_DOCUMENT = 1001
    }

    // registerForActivityResult is a ComponentActivity API; FlutterActivity
    // extends plain Activity, so use the classic startActivityForResult /
    // onActivityResult pair (deprecated but valid for this use).
    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CREATE_DOCUMENT) return
        val channelResult = pendingSafResult
        val source = pendingSafSource
        pendingSafResult = null
        pendingSafSource = null
        if (channelResult == null) return
        val uri: Uri? = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || source == null) {
            channelResult.success(false)
            return
        }
        Thread {
            try {
                val out = contentResolver.openOutputStream(uri)
                if (out == null) {
                    // A null stream means nothing was written; reporting
                    // success would claim an export that never happened.
                    runOnUiThread { channelResult.success(false) }
                } else {
                    out.use { stream ->
                        source.inputStream().use { input -> input.copyTo(stream) }
                    }
                    runOnUiThread { channelResult.success(true) }
                }
            } catch (e: Exception) {
                runOnUiThread { channelResult.success(false) }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "esso_builder/apk_verifier"
        ).setMethodCallHandler { call, result ->
            if (call.method == "verifyApk") {
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("bad_args", "path is required", null)
                    return@setMethodCallHandler
                }
                try {
                    result.success(ApkVerifier.verify(path, packageManager))
                } catch (e: Exception) {
                    result.error("verify_failed", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "esso_builder/saf_export"
        ).setMethodCallHandler { call, result ->
            if (call.method == "exportFile") {
                val sourcePath = call.argument<String>("sourcePath")
                val fileName = call.argument<String>("fileName")
                if (sourcePath == null || fileName == null) {
                    result.error("bad_args", "sourcePath and fileName are required", null)
                    return@setMethodCallHandler
                }
                if (pendingSafResult != null) {
                    result.error("busy", "another export is in progress", null)
                    return@setMethodCallHandler
                }
                pendingSafResult = result
                pendingSafSource = File(sourcePath)
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/zip"
                    putExtra(Intent.EXTRA_TITLE, fileName)
                }
                @Suppress("DEPRECATION")
                startActivityForResult(intent, REQUEST_CREATE_DOCUMENT)
            } else {
                result.notImplemented()
            }
        }

        ApkInstallerChannels.register(this, flutterEngine)
    }
}
