package com.example.opl_config_manager

import android.content.Context
import android.net.wifi.WifiManager
import android.os.SystemClock
import java.net.DatagramPacket
import java.net.InetAddress
import java.net.MulticastSocket
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

internal class LanDiscovery {
    private var port = 0
    private var task: java.util.concurrent.ScheduledExecutorService? = null

    fun announce(value: Int) {
        if (port == value) return
        task?.shutdownNow()
        port = value
        if (value == 0) return
        val bytes = "[MOTD]§2§l[OPL]§b远程世界 §7-by GLD[/MOTD][AD]$value[/AD]".toByteArray()
        task = Executors.newSingleThreadScheduledExecutor().also { timer ->
            timer.scheduleWithFixedDelay({
                runCatching {
                    MulticastSocket().use { socket ->
                        socket.timeToLive = 2
                        socket.send(DatagramPacket(bytes, bytes.size, group, 4445))
                    }
                }
            }, 0, 1500, TimeUnit.MILLISECONDS)
        }
    }

    companion object {
        private val group get() = InetAddress.getByName("224.0.2.60")
        fun detect(context: Context): Int? {
            val lock = (context.getSystemService(Context.WIFI_SERVICE) as WifiManager).createMulticastLock("OPL:detect")
            lock.acquire()
            try {
                MulticastSocket(4445).use { socket ->
                    @Suppress("DEPRECATION")
                    socket.joinGroup(group)
                    val pattern = Regex("""\[AD](\d{1,5})\[/AD]""")
                    val deadline = SystemClock.elapsedRealtime() + 8000L
                    val buffer = ByteArray(2048)
                    while (SystemClock.elapsedRealtime() < deadline) {
                        socket.soTimeout = (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(1L).toInt()
                        val packet = DatagramPacket(buffer, buffer.size)
                        socket.receive(packet)
                        val text = String(buffer, 0, packet.length, Charsets.UTF_8)
                        if (text.contains("[OPL]")) continue
                        val port = pattern.find(text)?.groupValues?.get(1)?.toIntOrNull() ?: continue
                        if (port in 1..65535) return port
                    }
                }
            } finally { lock.release() }
            return null
        }
    }
}
