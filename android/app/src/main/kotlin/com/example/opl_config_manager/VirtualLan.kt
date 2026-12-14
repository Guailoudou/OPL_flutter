package com.example.opl_config_manager

import android.content.Context
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

// Both VPN services live in :core. Only one may own the Android TUN at a time.
internal class VirtualLan(context: Context, private val lost: () -> Unit) : Tunnel {
    private val backend = GoBackend(context)
    private val stats = File(context.filesDir, "opl-traffic")
    private val worker = Executors.newSingleThreadScheduledExecutor()
    override fun getName() = "OPL"
    override fun onStateChange(newState: Tunnel.State) {
        if (newState == Tunnel.State.DOWN) lost()
    }
    @Volatile private var closing = false
    @Synchronized fun start(text: String) {
        check(!closing)
        val id = text.substringAfter("Address = 10.0.23.").substringBefore('/').toInt()
        require(id in 1..20)
        val config = Config.parse(text.byteInputStream())
        backend.setState(this, Tunnel.State.UP, config)
        stats.writeText("$id 0 0")
        worker.scheduleWithFixedDelay({
            runCatching {
                val data = backend.getStatistics(this)
                val next = File(stats.parentFile, "opl-traffic.tmp")
                next.writeText("$id ${data.totalRx()} ${data.totalTx()}")
                next.renameTo(stats)
            }
        }, 0, 2, TimeUnit.SECONDS)
    }
    fun stop() {
        closing = true
        worker.execute {
            synchronized(this) {
                runCatching { backend.setState(this, Tunnel.State.DOWN, null) }
                stats.delete()
            }
        }
        worker.shutdown()
    }
}
