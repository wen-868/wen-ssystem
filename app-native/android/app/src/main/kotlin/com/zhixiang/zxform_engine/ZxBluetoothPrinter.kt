package com.zhixiang.zxform_engine

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.OutputStream
import java.nio.charset.Charset
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 第一版蓝牙打印：真实 Android 蓝牙 SPP（RFCOMM）连接 + ESC/POS（58mm 热敏）/ ESC/P（80mm 针式）指令。
 *
 * 由 MainActivity 的统一 platform 通道调用（Hub: printer.print + action），不散落到页面。
 * 移植自仓库既有 app-mobile/nativeplugins/PrintManager 的 Java 实现（见 index.d.ts 行类型契约），
 * 仅保留 Android SDK + org.json，无 uni-app/fastjson 依赖。
 *
 * action:
 *  - status    : 适配器/蓝牙开关/权限/连接状态
 *  - search    : 已配对设备 + 10s 真实蓝牙发现（广播接收 ACTION_FOUND / DISCOVERY_FINISHED）
 *  - connect   : 按 MAC 建立 RFCOMM/SPP BluetoothSocket（10s 超时）
 *  - disconnect: 断开并释放 socket
 *  - preview   : 仅生成 ESC/POS/ESC-P 指令字节（不要求连接），返回字节数/sha256 供核验
 *  - print     : 通过已连接 BluetoothSocket 输出指令字节；未连接/写入失败如实报错
 *
 * 失败一律返回真实错误码（PERMISSION_DENIED/BLUETOOTH_DISABLED/CONNECT_FAILED/NOT_CONNECTED...）。
 */
class ZxBluetoothPrinter(private val activity: Activity) {
    companion object {
        const val REQUEST_PERMISSIONS_CODE = 0x9101
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private const val DISCOVERY_TIMEOUT_MS = 10000L
        private const val CONNECT_TIMEOUT_MS = 10000L
        private val GBK: Charset = Charset.forName("GBK")
    }

    private val handler = Handler(Looper.getMainLooper())
    private val ioLock = Any()
    private var socket: BluetoothSocket? = null
    private var outputStream: OutputStream? = null
    @Volatile
    private var connectedMac: String? = null
    private val foundDevices = LinkedHashMap<String, JSONObject>()
    private var discoveryReceiver: BroadcastReceiver? = null
    private var searchActive = false

    fun handle(args: Map<*, *>, result: MethodChannel.Result) {
        val action = args["action"]?.toString()?.trim().orEmpty()
        when (action) {
            "status" -> status(result)
            "search" -> search(result)
            "connect" -> connect(args["mac"]?.toString() ?: "", result)
            "disconnect" -> {
                closeConnection()
                result.success(mapOf("connected" to false))
            }
            "preview" -> preview(args, result)
            "print" -> print(args, result)
            else -> result.error("INVALID_ARGUMENT", "未知蓝牙打印动作：$action", null)
        }
    }

    fun dispose() {
        stopDiscoveryInternal()
        searchActive = false
        closeConnection()
    }

    // ====================== 权限与适配器 ======================

    private fun adapter(): BluetoothAdapter? {
        return try {
            val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            manager?.adapter
        } catch (_: Exception) {
            null
        }
    }

    private fun requiredPermissions(): List<String> {
        return if (Build.VERSION.SDK_INT >= 31) {
            listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else if (Build.VERSION.SDK_INT >= 23) {
            listOf(Manifest.permission.ACCESS_FINE_LOCATION)
        } else {
            emptyList()
        }
    }

    private fun missingPermissions(): List<String> {
        if (Build.VERSION.SDK_INT < 23) return emptyList()
        return requiredPermissions().filter {
            activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestMissingPermissions(missing: List<String>) {
        try {
            activity.requestPermissions(missing.toTypedArray(), REQUEST_PERMISSIONS_CODE)
        } catch (_: Exception) {
        }
    }

    private fun joinPermissions(list: List<String>): String =
        list.joinToString("/") { it.substringAfterLast('.') }

    /** 检查适配器、蓝牙开关与运行时权限；失败时用真实错误码回传并返回 null。 */
    private fun ready(result: MethodChannel.Result): BluetoothAdapter? {
        val adapter = adapter()
        if (adapter == null) {
            result.error("BLUETOOTH_UNAVAILABLE", "设备不支持蓝牙或未获取到蓝牙适配器", null)
            return null
        }
        val enabled = try {
            adapter.isEnabled
        } catch (_: SecurityException) {
            false
        }
        if (!enabled) {
            // 区分「无权限读取开关」与「蓝牙未开启」
            val missing = missingPermissions()
            if (missing.isNotEmpty()) {
                requestMissingPermissions(missing)
                result.error(
                    "PERMISSION_DENIED",
                    "未授予蓝牙权限（${joinPermissions(missing)}），请授权后重试",
                    null,
                )
                return null
            }
            result.error("BLUETOOTH_DISABLED", "蓝牙未开启，请先开启蓝牙后重试", null)
            return null
        }
        val missing = missingPermissions()
        if (missing.isNotEmpty()) {
            requestMissingPermissions(missing)
            result.error(
                "PERMISSION_DENIED",
                "未授予蓝牙权限（${joinPermissions(missing)}），请授权后重试",
                null,
            )
            return null
        }
        return adapter
    }

    // ====================== 状态 ======================

    private fun status(result: MethodChannel.Result) {
        val adapter = adapter()
        val out = LinkedHashMap<String, Any?>()
        out["adapterAvailable"] = adapter != null
        var enabled = false
        if (adapter != null) {
            enabled = try {
                adapter.isEnabled
            } catch (_: SecurityException) {
                false
            }
        }
        out["bluetoothEnabled"] = enabled
        out["connected"] = isConnected()
        out["connectedMac"] = connectedMac ?: ""
        out["missingPermissions"] = missingPermissions()
        out["sdkInt"] = Build.VERSION.SDK_INT
        out["transport"] = "RFCOMM/SPP"
        result.success(out)
    }

    // ====================== 扫描 ======================

    private fun search(result: MethodChannel.Result) {
        val adapter = ready(result) ?: return
        if (searchActive) {
            result.error("BUSY", "正在搜索蓝牙打印机，请稍候", null)
            return
        }
        stopDiscoveryInternal()
        synchronized(foundDevices) { foundDevices.clear() }
        try {
            adapter.bondedDevices?.forEach { addDevice(it, Short.MIN_VALUE, true) }
        } catch (se: SecurityException) {
            result.error("PERMISSION_DENIED", "缺少蓝牙权限，无法读取已配对设备", null)
            return
        } catch (_: Exception) {
        }
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    BluetoothDevice.ACTION_FOUND -> {
                        @Suppress("DEPRECATION")
                        val device: BluetoothDevice? = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                        if (device != null) {
                            val rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE)
                            addDevice(device, rssi, null)
                        }
                    }
                    BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> finishSearch(result)
                }
            }
        }
        discoveryReceiver = receiver
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                activity.registerReceiver(receiver, filter)
            }
        } catch (e: Exception) {
            discoveryReceiver = null
            result.error("DISCOVERY_FAILED", "注册蓝牙扫描广播失败：${e.message ?: ""}", null)
            return
        }
        searchActive = true
        val started = try {
            adapter.startDiscovery()
        } catch (se: SecurityException) {
            searchActive = false
            stopDiscoveryInternal()
            result.error("PERMISSION_DENIED", "缺少蓝牙扫描权限", null)
            return
        } catch (e: Exception) {
            searchActive = false
            stopDiscoveryInternal()
            result.error("DISCOVERY_FAILED", "启动蓝牙扫描失败：${e.message ?: ""}", null)
            return
        }
        if (!started) {
            searchActive = false
            stopDiscoveryInternal()
            result.error("DISCOVERY_FAILED", "启动蓝牙扫描失败（系统拒绝或正在扫描）", null)
            return
        }
        handler.postDelayed({ finishSearch(result) }, DISCOVERY_TIMEOUT_MS)
    }

    private fun addDevice(device: BluetoothDevice, rssi: Short, bonded: Boolean?) {
        val mac = try {
            device.address
        } catch (_: SecurityException) {
            return
        }
        if (mac.isNullOrEmpty()) return
        val name = try {
            device.name
        } catch (_: SecurityException) {
            null
        }
        val item = synchronized(foundDevices) {
            val existing = foundDevices[mac]
            val obj = existing ?: JSONObject().also {
                it.put("mac", mac)
                it.put("name", "未知设备")
                it.put("bonded", false)
                foundDevices[mac] = it
            }
            if (!name.isNullOrEmpty()) obj.put("name", name)
            val bondState = try {
                device.bondState == BluetoothDevice.BOND_BONDED
            } catch (_: SecurityException) {
                false
            }
            if (bonded == true || bondState) obj.put("bonded", true)
            if (rssi != Short.MIN_VALUE) obj.put("rssi", rssi.toInt())
            obj
        }
        if (item.length() == 0) return
    }

    private fun finishSearch(result: MethodChannel.Result) {
        if (!searchActive) return
        searchActive = false
        stopDiscoveryInternal()
        val devices = synchronized(foundDevices) {
            foundDevices.values.map { obj ->
                LinkedHashMap<String, Any?>().apply {
                    put("mac", obj.optString("mac"))
                    put("name", obj.optString("name"))
                    put("bonded", obj.optBoolean("bonded", false))
                    if (obj.has("rssi")) put("rssi", obj.optInt("rssi"))
                }
            }
        }
        result.success(mapOf("devices" to devices, "count" to devices.size, "transport" to "RFCOMM/SPP"))
    }

    private fun stopDiscoveryInternal() {
        try {
            val adapter = adapter()
            if (adapter != null && adapter.isDiscovering) adapter.cancelDiscovery()
        } catch (_: Exception) {
        }
        discoveryReceiver?.let {
            try {
                activity.unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        discoveryReceiver = null
    }

    // ====================== 连接 / 断开 ======================

    private fun connect(macRaw: String, result: MethodChannel.Result) {
        val adapter = ready(result) ?: return
        val mac = macRaw.trim().uppercase()
        if (!Regex("^([0-9A-F]{2}:){5}[0-9A-F]{2}$").matches(mac)) {
            result.error("INVALID_ARGUMENT", "MAC 地址格式不正确", null)
            return
        }
        val finished = AtomicBoolean(false)
        val timeout = Runnable {
            if (!finished.compareAndSet(false, true)) return@Runnable
            closeConnection()
            result.error("CONNECT_TIMEOUT", "连接打印机超时（${CONNECT_TIMEOUT_MS}ms）", null)
        }
        handler.postDelayed(timeout, CONNECT_TIMEOUT_MS)
        Thread({
            try {
                closeConnection()
                try {
                    if (adapter.isDiscovering) adapter.cancelDiscovery()
                } catch (_: Exception) {
                }
                val device = try {
                    adapter.getRemoteDevice(mac)
                } catch (e: IllegalArgumentException) {
                    throw IOException("无效的蓝牙地址：$mac")
                }
                val newSocket = device.createRfcommSocketToServiceRecord(SPP_UUID)
                try {
                    newSocket.connect()
                } catch (e: IOException) {
                    try {
                        newSocket.close()
                    } catch (_: IOException) {
                    }
                    throw e
                }
                synchronized(ioLock) {
                    socket = newSocket
                    outputStream = newSocket.getOutputStream()
                    connectedMac = mac
                }
                if (!finished.compareAndSet(false, true)) {
                    closeConnection()
                    return@Thread
                }
                handler.removeCallbacks(timeout)
                handler.post {
                    result.success(mapOf("connected" to true, "mac" to mac, "transport" to "RFCOMM/SPP"))
                }
            } catch (se: SecurityException) {
                if (finished.compareAndSet(false, true)) {
                    handler.removeCallbacks(timeout)
                    handler.post { result.error("PERMISSION_DENIED", "缺少蓝牙连接权限", null) }
                }
            } catch (t: Throwable) {
                if (finished.compareAndSet(false, true)) {
                    handler.removeCallbacks(timeout)
                    closeConnection()
                    handler.post {
                        result.error("CONNECT_FAILED", "连接打印机失败：${t.message ?: "未知错误"}", null)
                    }
                }
            }
        }, "ZxBluetoothPrinter-Connect").start()
    }

    private fun isConnected(): Boolean {
        synchronized(ioLock) {
            val s = socket ?: return false
            return try {
                s.isConnected && outputStream != null
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun closeConnection() {
        synchronized(ioLock) {
            try {
                outputStream?.close()
            } catch (_: IOException) {
            }
            outputStream = null
            try {
                socket?.close()
            } catch (_: IOException) {
            }
            socket = null
            connectedMac = null
        }
    }

    // ====================== 指令生成与打印 ======================

    private fun linesOf(args: Map<*, *>): List<Map<*, *>> {
        val raw = args["lines"] as? List<*> ?: return emptyList()
        return raw.mapNotNull { it as? Map<*, *> }
    }

    private fun modeOf(args: Map<*, *>): String = args["mode"]?.toString()?.trim()?.lowercase() ?: "thermal"

    private fun buildPayload(args: Map<*, *>): ByteArray {
        val lines = linesOf(args)
        if (lines.isEmpty()) throw IllegalArgumentException("打印内容不能为空")
        val mode = modeOf(args)
        val dot = mode == "dot"
        return serializeLines(lines, dot, if (dot) 80 else 32, withCut = !dot)
    }

    private fun preview(args: Map<*, *>, result: MethodChannel.Result) {
        try {
            val payload = buildPayload(args)
            result.success(
                mapOf(
                    "preview" to true,
                    "encoding" to if (modeOf(args) == "dot") "ESC/P" else "ESC/POS",
                    "paperColumns" to if (modeOf(args) == "dot") 80 else 32,
                    "bytesLength" to payload.size,
                    "sha256" to sha256Hex(payload),
                    "docNo" to (args["docNo"]?.toString() ?: ""),
                    "lineCount" to linesOf(args).size,
                    "initBytesHex" to payload.take(2).joinToString("") { String.format("%02X", it) },
                )
            )
        } catch (e: Exception) {
            result.error("PRINT_BUILD_FAILED", "打印指令生成失败：${e.message ?: "未知错误"}", null)
        }
    }

    private fun print(args: Map<*, *>, result: MethodChannel.Result) {
        val payload = try {
            buildPayload(args)
        } catch (e: Exception) {
            result.error("PRINT_BUILD_FAILED", "打印指令生成失败：${e.message ?: "未知错误"}", null)
            return
        }
        if (!isConnected()) {
            result.error("PRINTER_NOT_CONNECTED", "蓝牙打印机未连接，请先在打印设置中连接打印机", null)
            return
        }
        val sha = sha256Hex(payload)
        Thread({
            val error: String? = synchronized(ioLock) {
                val out = outputStream
                val sock = socket
                if (out == null || sock == null || !sock.isConnected) {
                    "蓝牙打印机未连接，请先在打印设置中连接打印机"
                } else {
                    try {
                        out.write(payload)
                        out.flush()
                        null
                    } catch (e: IOException) {
                        closeConnection()
                        "打印失败（连接已断开）：${e.message ?: ""}"
                    }
                }
            }
            handler.post {
                if (error == null) {
                    result.success(
                        mapOf(
                            "printed" to true,
                            "bytesLength" to payload.size,
                            "sha256" to sha,
                            "encoding" to if (modeOf(args) == "dot") "ESC/P" else "ESC/POS",
                            "transport" to "RFCOMM/SPP",
                            "mac" to (connectedMac ?: ""),
                        )
                    )
                } else {
                    result.error("PRINT_FAILED", error, null)
                }
            }
        }, "ZxBluetoothPrinter-Write").start()
    }

    private fun sha256Hex(data: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { String.format("%02X", it) }

    // ====================== ESC/POS / ESC/P 序列化 ======================

    private fun serializeLines(lines: List<Map<*, *>>, dot: Boolean, cols: Int, withCut: Boolean): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0x1B)
        out.write(0x40)
        for (line in lines) {
            when (line["type"]?.toString() ?: "text") {
                "text" -> writeTextLine(out, line)
                "divider" -> writeDivider(out, line, cols)
                "table" -> writeTableLine(out, line, cols)
                "barcode" -> writeBarcode(out, line)
                "qrcode" -> writeQrcode(out, line)
                "feed" -> {
                    val n = intOf(line, "lines", 3).coerceAtLeast(1)
                    out.write(0x1B); out.write(0x64); out.write(n and 0xFF)
                }
            }
        }
        out.write(0x1B); out.write(0x64); out.write(0x03)
        if (withCut && !dot) {
            out.write(0x1D); out.write(0x56); out.write(0x42); out.write(0x00)
        }
        return out.toByteArray()
    }

    private fun strOf(line: Map<*, *>, key: String): String? = line[key]?.toString()
    private fun intOf(line: Map<*, *>, key: String, def: Int): Int =
        when (val v = line[key]) {
            is Number -> v.toInt()
            is String -> v.toIntOrNull() ?: def
            else -> def
        }
    private fun boolOf(line: Map<*, *>, key: String): Boolean =
        line[key] == true || line[key]?.toString() == "true"

    private fun writeTextLine(out: ByteArrayOutputStream, line: Map<*, *>) {
        val align = when (strOf(line, "align")) {
            "center" -> 1
            "right" -> 2
            else -> 0
        }
        out.write(0x1B); out.write(0x61); out.write(align)
        val bold = boolOf(line, "bold")
        if (bold) { out.write(0x1B); out.write(0x45); out.write(0x01) }
        val doubleSize = strOf(line, "size") == "double"
        if (doubleSize) { out.write(0x1D); out.write(0x21); out.write(0x11) }
        out.write((strOf(line, "content") ?: "").toByteArray(GBK))
        out.write(0x0A)
        if (doubleSize) { out.write(0x1D); out.write(0x21); out.write(0x00) }
        if (bold) { out.write(0x1B); out.write(0x45); out.write(0x00) }
        out.write(0x1B); out.write(0x61); out.write(0x00)
    }

    private fun writeDivider(out: ByteArrayOutputStream, line: Map<*, *>, cols: Int) {
        val ch = (strOf(line, "char") ?: "-").ifEmpty { "-" }
        val single = ch.substring(0, 1)
        val width = if (single.toByteArray(GBK).size > 1) 2 else 1
        val repeat = (cols / width).coerceAtLeast(1)
        out.write(single.repeat(repeat).toByteArray(GBK))
        out.write(0x0A)
    }

    private fun writeTableLine(out: ByteArrayOutputStream, line: Map<*, *>, cols: Int) {
        val columns = (line["columns"] as? List<*>)?.mapNotNull { it as? Map<*, *> } ?: emptyList()
        if (columns.isEmpty()) return
        val weights = columns.map { intOf(it, "width", 1).coerceAtLeast(1) }
        val totalWeight = weights.sum().coerceAtLeast(1)
        val sb = StringBuilder()
        var used = 0
        columns.forEachIndexed { i, col ->
            var w = (cols * weights[i] / totalWeight.toDouble()).toInt().let { java.lang.Math.floor(it.toDouble()).toInt() }
            if (i == columns.lastIndex) w = (cols - used).coerceAtLeast(1)
            if (w < 1) w = 1
            used += w
            sb.append(fitColumn(strOf(col, "text") ?: "", w, strOf(col, "align") ?: "left"))
        }
        out.write(sb.toString().toByteArray(GBK))
        out.write(0x0A)
    }

    private fun fitColumn(text: String, width: Int, align: String): String {
        val t = text
        var display = 0
        val cut = StringBuilder()
        var i = 0
        while (i < t.length) {
            val cp = t.codePointAt(i)
            val piece = String(Character.toChars(cp))
            val w = piece.toByteArray(GBK).size.let { if (it > 1) 2 else 1 }
            if (display + w > width) break
            cut.append(piece)
            display += w
            i += Character.charCount(cp)
        }
        val pad = (width - display).coerceAtLeast(0)
        return when (align) {
            "right" -> " ".repeat(pad) + cut.toString()
            "center" -> {
                val left = pad / 2
                " ".repeat(left) + cut.toString() + " ".repeat(pad - left)
            }
            else -> cut.toString() + " ".repeat(pad)
        }
    }

    private fun writeBarcode(out: ByteArrayOutputStream, line: Map<*, *>) {
        val content = strOf(line, "content") ?: ""
        if (content.isEmpty()) return
        val height = intOf(line, "height", 80).let { if (it < 1) 80 else it }
        out.write(0x1D); out.write(0x68); out.write(height and 0xFF)
        out.write(0x1D); out.write(0x77); out.write(0x02)
        out.write(0x1D); out.write(0x6B); out.write(0x49)
        val data = content.toByteArray(GBK)
        out.write(data.size and 0xFF)
        out.write(data)
        out.write(0x0A)
    }

    private fun writeQrcode(out: ByteArrayOutputStream, line: Map<*, *>) {
        val content = strOf(line, "content") ?: ""
        if (content.isEmpty()) return
        val size = intOf(line, "size", 6).let { if (it < 1) 6 else if (it > 16) 16 else it }
        val data = content.toByteArray(GBK)
        val len = data.size + 3
        out.write(byteArrayOf(0x1D, 0x28, 0x6B, (len and 0xFF).toByte(), ((len shr 8) and 0xFF).toByte(), 0x31, 0x50, 0x30))
        out.write(data)
        out.write(byteArrayOf(0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31))
        out.write(byteArrayOf(0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, size.toByte()))
        out.write(byteArrayOf(0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30))
        out.write(0x0A)
    }
}
