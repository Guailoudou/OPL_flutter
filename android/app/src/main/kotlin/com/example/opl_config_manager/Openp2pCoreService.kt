package com.example.opl_config_manager

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.core.app.NotificationCompat
import com.easytier.jni.EasyTierJNI
import openp2p.Openp2p
import org.json.JSONObject
import top.fastp2p.cclient.NativeClient
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.StandardCharsets
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Runs the native OpenP2P module outside the Flutter UI process.
 *
 * The current OpenP2P Android module can terminate its host process after a
 * websocket/control-channel failure. Keeping it in :core prevents that exit
 * from taking down the Flutter activity as well.
 */
class Openp2pCoreService : VpnService() {
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val preferences by lazy {
        getSharedPreferences(PREFERENCES_NAME, MODE_PRIVATE)
    }
    @Volatile private var stopping = false
    @Volatile private var coreStarted = false
    @Volatile private var activeCoreType = "openp2p"
    @Volatile private var easyTierTun: ParcelFileDescriptor? = null
    private val lan = LanDiscovery()
    private var virtual: VirtualLan? = null
    private val vpnBridge by lazy { AndroidVpnBridge(this) }

    override fun onCreate() {
        super.onCreate()
        startForegroundServiceNotification()
        java.io.File(filesDir, "opl-traffic").delete()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_LAN) {
            if (coreStarted && !stopping && virtual == null) lan.announce(intent.getIntExtra("port", 0))
            if (!coreStarted) stopSelf()
            return if (virtual == null) START_STICKY else START_NOT_STICKY
        }
        if (intent?.action == ACTION_STOP || intent?.action == ACTION_STOP_EASYTIER) {
            preferences.edit().putBoolean(KEY_DESIRED_RUNNING, false).commit()
            stopping = true
            stopSelf()
            return START_NOT_STICKY
        }

        if (intent?.action == ACTION_START_EASYTIER) {
            if (coreStarted) {
                Log.w(TAG, "Core/EasyTier is already running")
                return START_NOT_STICKY
            }
            val networkName = intent.getStringExtra(EXTRA_ET_NETWORK_NAME).orEmpty().trim()
            val peers = intent.getStringExtra(EXTRA_ET_PEERS).orEmpty().trim()
            preferences.edit().putBoolean(KEY_DESIRED_RUNNING, false).apply()
            stopping = false
            coreStarted = true
            activeCoreType = "easytier"
            executor.execute {
                runEasyTierCore(networkName, peers)
                coreStarted = false
                if (!stopping) stopSelf()
            }
            return START_NOT_STICKY
        }

        val shouldStart = intent?.action == ACTION_START ||
            (intent == null && preferences.getBoolean(KEY_DESIRED_RUNNING, false))
        if (shouldStart) {
            @Suppress("DEPRECATION")
            val ready = intent?.getParcelableExtra<android.os.ResultReceiver>("ready")
            if (coreStarted) {
                ready?.send(android.app.Activity.RESULT_CANCELED, null)
                Log.w(TAG, "OpenP2P core is already running")
                return START_STICKY
            }
            val baseDir = intent?.getStringExtra(EXTRA_BASE_DIR)
                ?: preferences.getString(EXTRA_BASE_DIR, "").orEmpty()
            val token = intent?.getStringExtra(EXTRA_TOKEN)
                ?: preferences.getString(EXTRA_TOKEN, "").orEmpty()
            val shareBandwidth = intent?.getIntExtra(EXTRA_SHARE_BANDWIDTH, 0)
                ?: preferences.getInt(EXTRA_SHARE_BANDWIDTH, 0)
            val logLevel = intent?.getIntExtra(EXTRA_LOG_LEVEL, 1)
                ?: preferences.getInt(EXTRA_LOG_LEVEL, 1)
            val coreType = intent?.getStringExtra(EXTRA_CORE_TYPE)
                ?: preferences.getString(EXTRA_CORE_TYPE, "openp2p").orEmpty()
            val configPath = intent?.getStringExtra(EXTRA_CONFIG_PATH)
                ?: preferences.getString(EXTRA_CONFIG_PATH, "").orEmpty()
            val config = intent?.getStringExtra("wireguard")
            if (config != null) {
                preferences.edit().putBoolean(KEY_DESIRED_RUNNING, false).apply()
                coreStarted = true
                stopping = false
                activeCoreType = "openp2p"
                val session = VirtualLan(this) { if (!stopping) stopSelf() }
                virtual = session
                executor.execute {
                    try {
                        session.start(config)
                        if (stopping) return@execute
                        ready?.send(android.app.Activity.RESULT_OK, null)
                        runCore(baseDir, token, shareBandwidth, logLevel)
                    } catch (_: Exception) {
                        ready?.send(android.app.Activity.RESULT_CANCELED, null)
                        Log.e(TAG, "Virtual network setup failed")
                    } finally { stopSelf() }
                }
                return START_NOT_STICKY
            }
            preferences.edit()
                .putBoolean(KEY_DESIRED_RUNNING, true)
                .putString(EXTRA_BASE_DIR, baseDir)
                .putString(EXTRA_TOKEN, token)
                .putInt(EXTRA_SHARE_BANDWIDTH, shareBandwidth)
                .putInt(EXTRA_LOG_LEVEL, logLevel)
                .putString(EXTRA_CORE_TYPE, coreType)
                .putString(EXTRA_CONFIG_PATH, configPath)
                .apply()
            stopping = false
            coreStarted = true
            activeCoreType = coreType
            vpnBridge.start()

            executor.execute {
                if (coreType == "fastp2p") {
                    runFastP2pCore(baseDir, configPath, token)
                } else {
                    runCore(baseDir, token, shareBandwidth, logLevel)
                }
                coreStarted = false
                if (!stopping) {
                    Log.e(TAG, "Core ($coreType) stopped unexpectedly; keeping UI process alive")
                }
                if (!stopping) stopSelf()
            }
        }

        return START_STICKY
    }

    private fun runCore(
        baseDir: String,
        token: String,
        shareBandwidth: Int,
        logLevel: Int,
    ) {
        var attempt = 0
        while (!stopping) {
            attempt++
            try {
                Log.d(TAG, "Starting core in isolated service process (attempt $attempt)")
                val network = Openp2p.runAsModule(
                    baseDir,
                    token,
                    shareBandwidth.toLong(),
                    logLevel.toLong(),
                )

                // The reference Android client explicitly connects the
                // returned P2PNetwork after runAsModule. Without this call
                // the websocket keep-alive worker never completes login and
                // eventually reports "wgReconnect.Wait() timeout".
                var connected = network.connect(CONNECT_TIMEOUT_MS)
                Log.i(TAG, "P2PNetwork connect result: $connected")
                while (!stopping && connected) {
                    Thread.sleep(CONNECT_POLL_INTERVAL_MS)
                    connected = network.connect(CONNECT_TIMEOUT_MS)
                }
                if (!stopping) {
                    Log.w(TAG, "P2PNetwork disconnected")
                }
            } catch (t: Throwable) {
                Log.e(TAG, "OpenP2P core failed on attempt $attempt", t)
            }

            if (!stopping && attempt < MAX_RECONNECT_ATTEMPTS) {
                try {
                    Thread.sleep(RECONNECT_DELAY_MS)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
            }

            if (!stopping && attempt >= MAX_RECONNECT_ATTEMPTS) {
                Log.w(TAG, "Waiting before background reconnect")
                try {
                    Thread.sleep(BACKGROUND_RECONNECT_DELAY_MS)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
                attempt = 0
            }
        }
    }

    private class FastP2pEventBridge(private val logFile: File) {
        @Suppress("unused")
        fun onNativeEvent(type: Int, state: Int, code: Int, id: String, message: String) {
            val eventName = when (type) {
                0 -> "state"
                1 -> "tunnel"
                else -> "event"
            }
            val json = JSONObject().apply {
                put("event", eventName)
                put("state", state)
                put("id", id)
                put("code", code)
                put("message", message)
            }
            appendLogLine(logFile, json.toString())
        }

        private fun appendLogLine(file: File, line: String) {
            try {
                file.parentFile?.mkdirs()
                FileOutputStream(file, true).use { out ->
                    out.write((line + "\n").toByteArray(StandardCharsets.UTF_8))
                }
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to write fastp2p log line", t)
            }
        }
    }

    private fun runFastP2pCore(baseDir: String, configPath: String, token: String) {
        val logDir = File(baseDir, "log").apply { mkdirs() }
        val logFile = File(logDir, "fastp2p.log")
        val cfgFile = if (configPath.isNotEmpty()) File(configPath) else File(baseDir, "fastp2p.config.json")
        val listener = FastP2pEventBridge(logFile)

        while (!stopping) {
            var handle = 0L
            try {
                if (!cfgFile.isFile) {
                    listener.onNativeEvent(0, 0, -1, "0", "fastp2p config file missing: ${cfgFile.absolutePath}")
                    break
                }
                val jsonBytes = cfgFile.readBytes()
                val caPath = runCatching { NativeClient.resolveSystemCa(this) }.getOrNull()
                handle = NativeClient.create(jsonBytes, token, caPath, listener)
                if (handle == 0L) {
                    listener.onNativeEvent(0, 0, -1, "0", "fastp2p native create failed")
                    break
                }
                if (NativeClient.start(handle) != 0) {
                    listener.onNativeEvent(0, 0, -1, "0", "fastp2p native start failed")
                    break
                }
                while (!stopping) {
                    val rc = NativeClient.step(handle)
                    if (rc == NativeClient.STEP_RESTART_REQUESTED) {
                        listener.onNativeEvent(0, 1, 0, "0", "fastp2p restart requested")
                        break
                    }
                    if (rc != 0) {
                        listener.onNativeEvent(0, 0, rc, "0", "fastp2p step exited with code $rc")
                        break
                    }
                }
            } catch (t: Throwable) {
                Log.e(TAG, "FastP2P native error", t)
                listener.onNativeEvent(0, 0, -1, "0", "fastp2p error: ${t.message}")
            } finally {
                if (handle != 0L) {
                    runCatching { NativeClient.destroy(handle) }
                }
            }
            if (!stopping) {
                try {
                    Thread.sleep(RECONNECT_DELAY_MS)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
            }
        }
    }

    private fun buildEasyTierToml(networkName: String, peersCsv: String): String {
        val safeName = networkName.replace("\\", "\\\\").replace("\"", "\\\"")
        val sb = StringBuilder()
        sb.append("instance_name = \"").append(EASYTIER_INSTANCE_NAME).append("\"\n")
        sb.append("dhcp = true\n")
        sb.append("listeners = [\"tcp://0.0.0.0:11010\", \"udp://0.0.0.0:11010\"]\n\n")
        sb.append("[network_identity]\n")
        sb.append("network_name = \"").append(safeName).append("\"\n")
        sb.append("network_secret = \"\"\n\n")
        peersCsv.split(',', ';', '\n', ' ')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinct()
            .forEach { uri ->
                val safeUri = uri.replace("\\", "\\\\").replace("\"", "\\\"")
                sb.append("[[peer]]\nuri = \"").append(safeUri).append("\"\n\n")
            }
        sb.append("[flags]\n")
        sb.append("enable_encryption = true\n")
        sb.append("enable_ipv6 = true\n")
        return sb.toString()
    }

    private fun extractEasyTierLocalIpv4(infoJson: String?): String? {
        if (infoJson.isNullOrBlank()) return null
        return runCatching {
            val root = JSONObject(infoJson)
            val map = root.optJSONObject("map") ?: root
            val inst = map.optJSONObject(EASYTIER_INSTANCE_NAME)
                ?: map.keys().asSequence().firstOrNull()?.let { map.optJSONObject(it) }
                ?: return null
            val myNode = inst.optJSONObject("my_node_info") ?: return null
            val v4 = myNode.optJSONObject("virtual_ipv4") ?: return null
            val addrObj = v4.optJSONObject("address")
            if (addrObj != null) {
                val raw = addrObj.optLong("addr", 0L)
                if (raw > 0L) {
                    return "${(raw shr 24) and 0xFF}.${(raw shr 16) and 0xFF}.${(raw shr 8) and 0xFF}.${raw and 0xFF}"
                }
            }
            val direct = v4.optString("address", "").trim()
            if (direct.contains('.')) direct.substringBefore('/') else null
        }.getOrNull()
    }

    private fun runEasyTierCore(networkName: String, peersCsv: String) {
        val infoFile = File(filesDir, "opl-et-info.json")
        infoFile.delete()
        try {
            val toml = buildEasyTierToml(networkName, peersCsv)
            Log.i(TAG, "Starting EasyTier Android instance for network: $networkName")
            EasyTierJNI.runNetworkInstance(toml)

            var tunAttached = false
            var attachedIp: String? = null
            var waitCount = 0

            while (!stopping) {
                val info = runCatching { EasyTierJNI.collectNetworkInfos(16) }.getOrNull()
                if (!info.isNullOrBlank()) {
                    runCatching { infoFile.writeText(info, StandardCharsets.UTF_8) }
                }

                val ip = extractEasyTierLocalIpv4(info)
                if (!tunAttached && (ip != null || waitCount >= 6)) {
                    val useIp = ip ?: "10.126.126.1"
                    val prefix = useIp.substringBeforeLast('.') + ".0"
                    val pfd = Builder()
                        .setSession("OPL EasyTier")
                        .setMtu(1380)
                        .addAddress(useIp, 24)
                        .addRoute(prefix, 24)
                        .also { b -> runCatching { b.addDisallowedApplication(packageName) } }
                        .establish()
                    if (pfd != null) {
                        easyTierTun = pfd
                        EasyTierJNI.setTunFd(EASYTIER_INSTANCE_NAME, pfd.fd)
                        tunAttached = true
                        attachedIp = useIp
                        Log.i(TAG, "EasyTier TUN attached at $useIp (fd=${pfd.fd})")
                    }
                } else if (tunAttached && ip != null && ip != attachedIp) {
                    // DHCP 分配到新 IP 时重建 TUN 并重新挂载
                    runCatching { easyTierTun?.close() }
                    easyTierTun = null
                    val prefix = ip.substringBeforeLast('.') + ".0"
                    val pfd = Builder()
                        .setSession("OPL EasyTier")
                        .setMtu(1380)
                        .addAddress(ip, 24)
                        .addRoute(prefix, 24)
                        .also { b -> runCatching { b.addDisallowedApplication(packageName) } }
                        .establish()
                    if (pfd != null) {
                        easyTierTun = pfd
                        EasyTierJNI.setTunFd(EASYTIER_INSTANCE_NAME, pfd.fd)
                        attachedIp = ip
                        Log.i(TAG, "EasyTier TUN re-attached at $ip")
                    }
                }

                waitCount++
                try {
                    Thread.sleep(2000L)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
            }
        } catch (t: Throwable) {
            Log.e(TAG, "EasyTier Android error", t)
        } finally {
            runCatching { EasyTierJNI.deleteNetworkInstance(EASYTIER_INSTANCE_NAME) }
            runCatching { EasyTierJNI.retainNetworkInstance(emptyArray()) }
            runCatching { easyTierTun?.close() }
            easyTierTun = null
            infoFile.delete()
        }
    }

    override fun onDestroy() {
        stopping = true
        coreStarted = false
        lan.announce(0)
        if (activeCoreType == "easytier") {
            runCatching { EasyTierJNI.deleteNetworkInstance(EASYTIER_INSTANCE_NAME) }
            runCatching { EasyTierJNI.retainNetworkInstance(emptyArray()) }
            runCatching { easyTierTun?.close() }
            easyTierTun = null
            File(filesDir, "opl-et-info.json").delete()
        } else {
            if (virtual == null) vpnBridge.stop() else virtual?.stop()
            if (activeCoreType != "fastp2p") {
                try {
                    Openp2p.stopModule()
                } catch (t: Throwable) {
                    Log.e(TAG, "Failed to stop OpenP2P core", t)
                }
            }
        }
        executor.shutdownNow()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = super.onBind(intent)

    override fun onRevoke() {
        preferences.edit().putBoolean(KEY_DESIRED_RUNNING, false).commit()
        stopping = true
        stopSelf()
        super.onRevoke()
    }

    private fun startForegroundServiceNotification() {
        val channelId = "opl_core"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "OPL 核心服务",
                NotificationManager.IMPORTANCE_LOW,
            )
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }

        val notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("OPL联机工具")
            .setContentText("核心服务运行中")
            .setOngoing(true)
            .build()
        startForeground(NOTIFICATION_ID, notification)
    }

    companion object {
        private const val TAG = "OPL-Core"
        const val ACTION_LAN = "com.example.opl_config_manager.action.LAN"
        const val ACTION_START = "com.example.opl_config_manager.action.START_CORE"
        const val ACTION_STOP = "com.example.opl_config_manager.action.STOP_CORE"
        const val ACTION_START_EASYTIER = "com.example.opl_config_manager.action.START_EASYTIER"
        const val ACTION_STOP_EASYTIER = "com.example.opl_config_manager.action.STOP_EASYTIER"
        const val EXTRA_BASE_DIR = "baseDir"
        const val EXTRA_TOKEN = "token"
        const val EXTRA_SHARE_BANDWIDTH = "shareBandwidth"
        const val EXTRA_LOG_LEVEL = "logLevel"
        const val EXTRA_CORE_TYPE = "coreType"
        const val EXTRA_CONFIG_PATH = "configPath"
        const val EXTRA_ET_NETWORK_NAME = "etNetworkName"
        const val EXTRA_ET_PEERS = "etPeers"
        const val EXTRA_ET_IS_HOST = "etIsHost"
        private const val EASYTIER_INSTANCE_NAME = "opl_et"
        private const val MAX_RECONNECT_ATTEMPTS = 3
        private const val RECONNECT_DELAY_MS = 5000L
        private const val BACKGROUND_RECONNECT_DELAY_MS = 15000L
        private const val CONNECT_TIMEOUT_MS = 30000L
        private const val CONNECT_POLL_INTERVAL_MS = 1000L
        private const val NOTIFICATION_ID = 1337
        private const val PREFERENCES_NAME = "openp2p_core_service"
        private const val KEY_DESIRED_RUNNING = "desired_running"
    }
}
