package com.example.opl_config_manager

import android.content.Intent
import android.app.ActivityManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.opl_config_manager/core"
    private var pendingCoreResult: MethodChannel.Result? = null
    private var pendingCoreIntent: Intent? = null
    private val vpnRequestCode = 1338
    private val imageRequestCode = 1339
    private var imageResult: MethodChannel.Result? = null
    private val backgrounds get() = File(filesDir, "backgrounds")
    
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "chooseBackground" -> {
                    if (imageResult != null) return@setMethodCallHandler result.error("BUSY", "Picker open", null)
                    imageResult = result
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                        }, imageRequestCode)
                    } catch (e: Exception) {
                        imageResult = null
                        result.error("IMAGE", e.message, null)
                    }
                }
                "clearBackground" -> {
                    backgrounds.listFiles()?.forEach { it.delete() }
                    result.success(null)
                }
                "traffic" -> result.success(runCatching { File(filesDir, "opl-traffic").readText() }.getOrNull())
                "detectPort" -> kotlin.concurrent.thread {
                    val port = runCatching { LanDiscovery.detect(applicationContext) }.getOrNull()
                    runOnUiThread { result.success(port) }
                }
                "lanPort" -> {
                    val port = call.argument<Int>("port") ?: 0
                    if (port in 0..65535) {
                        runCatching { startService(Intent(this, Openp2pCoreService::class.java).apply {
                            action = Openp2pCoreService.ACTION_LAN
                            putExtra("port", port)
                        }) }
                    }
                    result.success(null)
                }
                "startCore" -> {
                    val baseDir = call.argument<String>("baseDir") ?: ""
                    val token = call.argument<String>("token") ?: ""
                    val shareBandwidth = call.argument<Int>("shareBandwidth") ?: 0
                    val logLevel = call.argument<Int>("logLevel") ?: 1
                    val coreType = call.argument<String>("coreType") ?: "openp2p"
                    val configPath = call.argument<String>("configPath") ?: ""
                    val intent = Intent(this, Openp2pCoreService::class.java).apply {
                        action = Openp2pCoreService.ACTION_START
                        putExtra(Openp2pCoreService.EXTRA_BASE_DIR, baseDir)
                        putExtra(Openp2pCoreService.EXTRA_TOKEN, token)
                        putExtra(Openp2pCoreService.EXTRA_SHARE_BANDWIDTH, shareBandwidth)
                        putExtra(Openp2pCoreService.EXTRA_LOG_LEVEL, logLevel)
                        putExtra(Openp2pCoreService.EXTRA_CORE_TYPE, coreType)
                        putExtra(Openp2pCoreService.EXTRA_CONFIG_PATH, configPath)
                    }
                    call.argument<String>("wireguard")?.let { intent.putExtra("wireguard", it) }
                    if (pendingCoreResult != null) {
                        result.error("CORE_STARTING", "VPN authorization is pending", null)
                        return@setMethodCallHandler
                    }
                    val permission = VpnService.prepare(this)
                    if (permission == null) {
                        launchCore(intent, result)
                    } else {
                        pendingCoreResult = result
                        pendingCoreIntent = intent
                        @Suppress("DEPRECATION")
                        startActivityForResult(permission, vpnRequestCode)
                    }
                }
                "stopCore" -> {
                    try {
                        val intent = Intent(this, Openp2pCoreService::class.java).apply {
                            action = Openp2pCoreService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    } catch (e: Throwable) {
                        Log.e("OPL", "Failed to stop core service", e)
                        result.success(false)
                    }
                }
                "startEasyTier" -> {
                    val networkName = call.argument<String>("networkName") ?: ""
                    val peers = call.argument<String>("peers") ?: ""
                    val isHost = call.argument<Boolean>("isHost") ?: false
                    val intent = Intent(this, Openp2pCoreService::class.java).apply {
                        action = Openp2pCoreService.ACTION_START_EASYTIER
                        putExtra(Openp2pCoreService.EXTRA_ET_NETWORK_NAME, networkName)
                        putExtra(Openp2pCoreService.EXTRA_ET_PEERS, peers)
                        putExtra(Openp2pCoreService.EXTRA_ET_IS_HOST, isHost)
                    }
                    if (pendingCoreResult != null) {
                        result.error("CORE_STARTING", "VPN authorization is pending", null)
                        return@setMethodCallHandler
                    }
                    val permission = VpnService.prepare(this)
                    if (permission == null) {
                        launchCore(intent, result)
                    } else {
                        pendingCoreResult = result
                        pendingCoreIntent = intent
                        @Suppress("DEPRECATION")
                        startActivityForResult(permission, vpnRequestCode)
                    }
                }
                "stopEasyTier" -> {
                    try {
                        val intent = Intent(this, Openp2pCoreService::class.java).apply {
                            action = Openp2pCoreService.ACTION_STOP_EASYTIER
                        }
                        startService(intent)
                        result.success(true)
                    } catch (e: Throwable) {
                        Log.e("OPL", "Failed to stop EasyTier", e)
                        result.success(false)
                    }
                }
                "easyTierInfo" -> {
                    result.success(runCatching { File(filesDir, "opl-et-info.json").readText() }.getOrNull())
                }
                "isCoreRunning" -> {
                    @Suppress("DEPRECATION")
                    val running = (getSystemService(ACTIVITY_SERVICE) as ActivityManager)
                        .getRunningServices(Int.MAX_VALUE)
                        .any { it.service.className == Openp2pCoreService::class.java.name }
                    result.success(running)
                }
                "installApk" -> {
                    val apkPath = call.argument<String>("apkPath").orEmpty()
                    val apkFile = File(apkPath)
                    if (!apkFile.isFile) {
                        result.error("APK_NOT_FOUND", "APK file does not exist", null)
                        return@setMethodCallHandler
                    }

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        val settingsIntent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        )
                        startActivity(settingsIntent)
                        result.error(
                            "INSTALL_PERMISSION_REQUIRED",
                            "请允许此应用安装未知来源应用，然后重试更新",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val apkUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            apkFile,
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success(true)
                    } catch (e: Throwable) {
                        Log.e("OPL", "Failed to open APK installer", e)
                        result.error("APK_INSTALL_FAILED", e.message, null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun launchCore(intent: Intent, result: MethodChannel.Result) {
        try {
            val virtual = intent.hasExtra("wireguard")
            if (virtual) {
                val handler = android.os.Handler(mainLooper)
                var completed = false
                val timeout = Runnable {
                    if (!completed) {
                        completed = true
                        stopService(Intent(this, Openp2pCoreService::class.java))
                        result.success(false)
                    }
                }
                intent.putExtra("ready", object : android.os.ResultReceiver(handler) {
                    override fun onReceiveResult(code: Int, data: android.os.Bundle?) {
                        if (completed) return
                        completed = true
                        handler.removeCallbacks(timeout)
                        result.success(code == RESULT_OK)
                    }
                })
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent)
                else startService(intent)
                handler.postDelayed(timeout, 15000L)
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent)
                else startService(intent)
                result.success(true)
            }
        } catch (error: Throwable) {
            Log.e("OPL", "Failed to start core service", error)
            result.error("CORE_START_FAILED", error.message, null)
        }
    }

    @Deprecated("Legacy activity result bridge for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == imageRequestCode) {
            val callback = imageResult ?: return
            imageResult = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null || uri.scheme != "content") {
                callback.success(null)
                return
            }
            kotlin.concurrent.thread {
                val file = File(backgrounds, "bg-${System.nanoTime()}")
                try {
                    backgrounds.mkdirs()
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        file.outputStream().use { output ->
                            val buffer = ByteArray(32768)
                            var total = 0
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                total += count
                                require(total <= 20 * 1024 * 1024)
                                output.write(buffer, 0, count)
                            }
                        }
                    }
                    val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    android.graphics.BitmapFactory.decodeFile(file.path, bounds)
                    require(bounds.outWidth in 1..16000 && bounds.outHeight in 1..16000)
                    require(bounds.outWidth.toLong() * bounds.outHeight <= 50000000)
                    backgrounds.listFiles()?.filter { it != file }?.forEach { it.delete() }
                    runOnUiThread { callback.success(file.path) }
                } catch (e: Exception) {
                    file.delete()
                    runOnUiThread { callback.error("IMAGE", "Image unavailable", null) }
                }
            }
            return
        }
        if (requestCode != vpnRequestCode) return
        val result = pendingCoreResult
        val intent = pendingCoreIntent
        pendingCoreResult = null
        pendingCoreIntent = null
        if (result == null) return
        if (resultCode == RESULT_OK && intent != null) launchCore(intent, result)
        else result.success(false)
    }
}
