package com.eslam.ghbuilder

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Pure mapping from PackageInstaller status codes to wire strings. */
object InstallStatusMap {
    fun statusString(status: Int): String = when (status) {
        PackageInstaller.STATUS_SUCCESS -> "success"
        PackageInstaller.STATUS_PENDING_USER_ACTION -> "pending_user_action"
        PackageInstaller.STATUS_FAILURE_ABORTED -> "failure_aborted"
        PackageInstaller.STATUS_FAILURE_BLOCKED -> "failure_blocked"
        PackageInstaller.STATUS_FAILURE_CONFLICT -> "failure_conflict"
        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "failure_incompatible"
        PackageInstaller.STATUS_FAILURE_INVALID -> "failure_invalid"
        PackageInstaller.STATUS_FAILURE_STORAGE -> "failure_storage"
        else -> "failure_unknown"
    }
}

/** Receives PackageInstaller session callbacks and forwards them to Dart. */
class InstallStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirmIntent = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            if (confirmIntent != null) {
                confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    context.startActivity(confirmIntent)
                } catch (_: Exception) {
                    // If the confirmation UI cannot launch, the status is
                    // still forwarded so the app can explain the state.
                }
            }
        }
        ApkInstallerChannels.forwardStatus(InstallStatusMap.statusString(status))
    }
}

object ApkInstallerChannels {
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    // The most recent status, kept so onListen can replay it: Dart only
    // subscribes to the event channel AFTER installApk returns, so a fast
    // terminal callback would otherwise be dropped and the UI would wait
    // forever.
    @Volatile
    private var lastStatus: String? = null

    fun forwardStatus(status: String) {
        lastStatus = status
        eventSink?.success(status)
    }

    fun register(activity: Activity, engine: FlutterEngine) {
        EventChannel(
            engine.dartExecutor.binaryMessenger,
            "esso_builder/apk_installer_events"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
                val last = lastStatus
                if (events != null && last != null) {
                    events.success(last)
                }
            }

            override fun onCancel(arguments: Any?) {
                eventSink = null
            }
        })

        MethodChannel(
            engine.dartExecutor.binaryMessenger,
            "esso_builder/apk_installer"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            activity.packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                    )
                }

                "openInstallSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:${activity.packageName}")
                        )
                        activity.startActivity(intent)
                    }
                    result.success(null)
                }

                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("bad_args", "path is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        lastStatus = null
                        startInstall(activity, File(path))
                        result.success("pending_user_action")
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun startInstall(activity: Activity, apkFile: File) {
        require(apkFile.exists()) { "APK not found: ${apkFile.path}" }
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL
        )
        val sessionId = installer.createSession(params)
        installer.openSession(sessionId).use { session ->
            session.openWrite("esso_builder_apk", 0, apkFile.length()).use { out ->
                apkFile.inputStream().use { input -> input.copyTo(out) }
                session.fsync(out)
            }
            val callbackIntent = Intent(activity, InstallStatusReceiver::class.java)
            var flags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                flags = flags or PendingIntent.FLAG_MUTABLE
            }
            val pendingIntent = PendingIntent.getBroadcast(
                activity, sessionId, callbackIntent, flags
            )
            session.commit(pendingIntent.intentSender)
        }
    }
}
