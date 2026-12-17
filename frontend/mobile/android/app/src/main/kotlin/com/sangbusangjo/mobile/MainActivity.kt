package com.sangbusangjo.mobile

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null
    private var transferChannel: MethodChannel? = null
    private var pendingTransfer: Intent? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isTransfer(intent)) {
            pendingTransfer = intent
            transferChannel?.invokeMethod("changed", null)
        }
    }

    private fun isLink(intent: Intent): Boolean =
        intent.action == Intent.ACTION_VIEW && intent.data?.let {
            it.scheme == "https" && it.host == "sangsang.leeeo.app"
        } == true

    private fun isTransfer(intent: Intent): Boolean = isLink(intent) ||
        (intent.type == "application/json" &&
            (intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_VIEW))

    @Suppress("DEPRECATION")
    private fun readTransfer(intent: Intent, maxBytes: Int, result: MethodChannel.Result) {
        val uri = if (intent.action == Intent.ACTION_SEND) {
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: intent.clipData?.let {
                if (it.itemCount > 0) it.getItemAt(0).uri else null
            }
        } else intent.data
        if (uri?.scheme != "content" || maxBytes !in 1..(8 * 1024 * 1024)) {
            result.error("unreadable", null, null)
            return
        }
        Thread {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (count > maxBytes - output.size()) {
                            runOnUiThread { result.error("too_large", null, null) }
                            return@Thread
                        }
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
                runOnUiThread {
                    if (bytes == null) result.error("unreadable", null, null)
                    else result.success(bytes)
                }
            } catch (_: Exception) {
                runOnUiThread { result.error("unreadable", null, null) }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Cold web links already start at the normal Flutter entry screen.
        pendingTransfer = intent?.takeIf { isTransfer(it) && !isLink(it) }
        transferChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sangsang/transfer")
        transferChannel?.setMethodCallHandler { call, result ->
            if (call.method != "take") {
                result.notImplemented()
            } else {
                val transfer = pendingTransfer
                pendingTransfer = null
                try {
                    when {
                        transfer == null -> result.success(null)
                        isLink(transfer) -> result.success("home")
                        else -> readTransfer(transfer, call.arguments as? Int ?: 0, result)
                    }
                } catch (_: Exception) {
                    result.error("unreadable", null, null)
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sangsang/reminder")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "allowed" -> result.success(EventReminderReceiver.allowed(this))
                        "pending" -> result.success(EventReminderReceiver.pendingAll(this).firstOrNull())
                        "requestPermission" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                                PackageManager.PERMISSION_GRANTED
                            ) {
                                if (permissionResult != null) {
                                    result.error("busy", null, null)
                                } else {
                                    permissionResult = result
                                    try {
                                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 734)
                                    } catch (e: Exception) {
                                        permissionResult = null
                                        throw e
                                    }
                                }
                            } else result.success(EventReminderReceiver.allowed(this))
                        }
                        "settings" -> {
                            startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                            result.success(null)
                        }
                        "scheduleAll" -> {
                            val times = (call.arguments as? List<*>)
                                ?.map { (it as? Number)?.toLong() }
                            val now = System.currentTimeMillis()
                            if (times == null || times.isEmpty() || times.size > ReminderTimes.maxAlarms ||
                                times.any { it == null || it <= now } ||
                                !EventReminderReceiver.allowed(this)
                            ) result.error("invalid", null, null)
                            else {
                                EventReminderReceiver.schedule(this, times.filterNotNull())
                                result.success(null)
                            }
                        }
                        "cancel" -> {
                            EventReminderReceiver.cancel(this)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("reminder_failed", null, null)
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 734) {
            val callback = permissionResult
            permissionResult = null
            callback?.success(EventReminderReceiver.allowed(this))
        }
    }
}
