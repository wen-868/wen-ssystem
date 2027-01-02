package com.zhixiang.zxform_engine

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.print.PrintManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Android 平台通道集中实现：
 * - storage/phone：既有应用目录与拨号（保持原通道/参数语义不变）
 * - platform：第一版统一平台能力（scan/print/share/pickFile/downloadFile/capture/pushRegister）
 *
 * 所有能力只由 Dart 统一能力 Hub 经 PlatformMethodChannelPort 调用；页面不直接持有 MethodChannel。
 * 失败一律返回真实错误码（CANCELLED/PERMISSION_DENIED/NOT_FOUND/NO_ACTIVITY/...），不伪造成功。
 */
class MainActivity : FlutterActivity() {
    private val phoneChannel = "com.zhixiang.zxform_engine/phone"
    private val storageChannel = "com.zhixiang.zxform_engine/storage"
    private val platformChannel = "com.zhixiang.zxform_engine/platform"

    private var pendingActivityResult: MethodChannel.Result? = null
    private var pendingAction: String? = null
    private var pendingCaptureUri: Uri? = null
    private var pendingPushResult: MethodChannel.Result? = null
    private var pendingSpeakResult: MethodChannel.Result? = null
    private var pendingSpeakText: String? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var printWebView: WebView? = null
    private var bluetoothPrinter: ZxBluetoothPrinter? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private val requestPick = 41001
    private val requestCapture = 41002
    private val requestScan = 41003
    private val requestPushPermission = 42001
    private val requestCameraPermission = 42002
    private val requestSpeechRecognition = 41004

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 应用私有 filesDir（会话/队列/诊断日志的持久化根，不使用系统临时目录）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "getFilesDir") {
                    try {
                        result.success(applicationContext.filesDir.absolutePath)
                    } catch (e: Exception) {
                        result.error("STORAGE_DIR_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, phoneChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "dial") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val number = call.argument<String>("phoneNumber")?.trim().orEmpty()
                if (number.isEmpty()) {
                    result.error("INVALID_NUMBER", "phone number is empty", null)
                    return@setMethodCallHandler
                }
                try {
                    val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + Uri.encode(number)))
                    startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("DIAL_FAILED", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, platformChannel)
            .setMethodCallHandler { call, result -> handlePlatformCall(call, result) }
        bluetoothPrinter = ZxBluetoothPrinter(this)
        tts = TextToSpeech(applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            val pendingResult = pendingSpeakResult
            val pendingText = pendingSpeakText
            pendingSpeakResult = null
            pendingSpeakText = null
            if (!ttsReady) {
                pendingResult?.error("TTS_UNAVAILABLE", "当前设备暂不支持语音播报", null)
            } else {
                tts?.language = Locale.SIMPLIFIED_CHINESE
                if (pendingResult != null && pendingText != null) {
                    speakNow(pendingText, pendingResult)
                }
            }
        }
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        bluetoothPrinter?.dispose()
        bluetoothPrinter = null
        pendingSpeakResult = null
        pendingSpeakText = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        printWebView?.destroy()
        printWebView = null
        super.onDestroy()
    }

    private fun handlePlatformCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // 扫码：真实相机预览逐帧 ZXing 解码（连续录码），不是拍照后识别。
            "scan" -> beginScanner(
                result,
                call.argument<Boolean>("continuous") ?: true,
                call.argument<Boolean>("dedupe") ?: true,
            )
            "capture" -> beginCameraCapture("capture", result)
            "pickFile" -> pickFile(call.argument<String>("accept") ?: "*/*", result)
            "downloadFile" -> downloadFile(call.argument<String>("url") ?: "", result)
            "share" -> shareText(
                call.argument<String>("title") ?: "",
                call.argument<String>("text") ?: call.argument<String>("url") ?: "",
                result,
            )
            "print" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                printDocument(args, result)
            }
            "pushRegister" -> pushRegister(result)
            "speak" -> speakText(call.argument<String>("text") ?: "", result)
            "recognizeSpeech" -> beginSpeechRecognition(result)
            else -> result.notImplemented()
        }
    }

    // ==================== 语音播报 / 语音识别 ====================

    private fun speakText(rawText: String, result: MethodChannel.Result) {
        val text = rawText.trim()
        if (text.isEmpty()) {
            result.error("INVALID_ARGUMENT", "播报内容为空", null)
            return
        }
        if (ttsReady) {
            speakNow(text, result)
            return
        }
        if (pendingSpeakResult != null) {
            result.error("BUSY", "语音服务正在初始化，请稍后再试", null)
            return
        }
        // TextToSpeech 初始化是异步的：先登记本次请求，就绪回调中继续执行。
        pendingSpeakResult = result
        pendingSpeakText = text
    }

    private fun speakNow(text: String, result: MethodChannel.Result) {
        try {
            tts?.language = Locale.SIMPLIFIED_CHINESE
            val code = tts?.speak(
                text,
                TextToSpeech.QUEUE_FLUSH,
                null,
                "zx-ai-${System.currentTimeMillis()}",
            )
            if (code == TextToSpeech.SUCCESS) {
                result.success(mapOf("started" to true))
            } else {
                result.error("TTS_FAILED", "语音播报启动失败", null)
            }
        } catch (e: Exception) {
            result.error("TTS_FAILED", e.message ?: "语音播报失败", null)
        }
    }

    private fun beginSpeechRecognition(result: MethodChannel.Result) {
        if (busy(result)) return
        try {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
                putExtra(RecognizerIntent.EXTRA_PROMPT, "请说出你的问题")
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            pendingAction = "speech"
            pendingActivityResult = result
            startActivityForResult(intent, requestSpeechRecognition)
        } catch (e: Exception) {
            pendingAction = null
            pendingActivityResult = null
            result.error("NO_ACTIVITY", "当前设备没有可用的语音识别服务", null)
        }
    }

    private fun busy(result: MethodChannel.Result): Boolean {
        if (pendingActivityResult != null || pendingPushResult != null) {
            result.error("BUSY", "已有平台操作进行中，请稍后再试", null)
            return true
        }
        return false
    }

    // ==================== 相机 / 扫码 ====================

    private fun beginCameraCapture(action: String, result: MethodChannel.Result) {
        if (busy(result)) return
        // 声明了 CAMERA 权限后，拍照 Intent 也需要运行时权限；先申请再启动系统相机。
        // 扫码走 ZxScannerActivity，由它在自己的界面内申请同一 CAMERA 权限。
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingActivityResult = result
            pendingAction = action
            pendingCaptureUri = null
            try {
                requestPermissions(arrayOf(Manifest.permission.CAMERA), requestCameraPermission)
            } catch (e: Exception) {
                pendingActivityResult = null
                pendingAction = null
                result.error("PERMISSION_DENIED", "无法申请相机权限：${e.message ?: "未知错误"}", null)
            }
            return
        }
        launchCameraCapture(action, result)
    }

    private fun launchCameraCapture(action: String, result: MethodChannel.Result) {
        try {
            val name = "zx_${action}_${System.currentTimeMillis()}.jpg"
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("无法创建拍照输出")
            pendingCaptureUri = uri
            pendingAction = action
            pendingActivityResult = result
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                clipData = android.content.ClipData.newRawUri("capture", uri)
            }
            startActivityForResult(intent, requestCapture)
        } catch (e: Exception) {
            clearPendingCapture()
            pendingActivityResult = null
            pendingAction = null
            result.error("NO_ACTIVITY", "未找到可用的相机应用", null)
        }
    }

    /**
     * 扫码统一入口：启动自带相机预览的 ZxScannerActivity。
     * 预览帧由 ZXing 实时解码，识别多个条码后点「完成（N）」一次性回传 codes 列表；
     * 取消/无权限/相机失败按真实错误码回传，由 Dart Hub 映射为 available=false。
     */
    private fun beginScanner(
        result: MethodChannel.Result,
        continuous: Boolean,
        dedupe: Boolean,
    ) {
        if (busy(result)) return
        pendingActivityResult = result
        pendingAction = "scan"
        pendingCaptureUri = null
        try {
            val intent = Intent(this, ZxScannerActivity::class.java)
                .putExtra(ZxScannerActivity.EXTRA_CONTINUOUS, continuous)
                .putExtra(ZxScannerActivity.EXTRA_DEDUPE, dedupe)
            startActivityForResult(intent, requestScan)
        } catch (e: Exception) {
            pendingActivityResult = null
            pendingAction = null
            result.error("NO_ACTIVITY", "无法启动扫码相机：${e.message ?: "未知错误"}", null)
        }
    }

    private fun finishScanResult(result: MethodChannel.Result, resultCode: Int, data: Intent?) {
        if (resultCode == RESULT_OK) {
            val codes = data?.getStringArrayListExtra(ZxScannerActivity.EXTRA_CODES)
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                ?: emptyList()
            if (codes.isNotEmpty()) {
                val formats = data?.getStringArrayListExtra("formats") ?: ArrayList()
                result.success(
                    mapOf(
                        "codes" to codes,
                        "code" to codes[0],
                        "format" to (data?.getStringExtra(ZxScannerActivity.EXTRA_FORMAT) ?: ""),
                        "formats" to formats,
                        "source" to "preview",
                    )
                )
                return
            }
            result.error("NOT_FOUND", "未识别到条码，请重试", null)
            return
        }
        val code = data?.getStringExtra(ZxScannerActivity.EXTRA_ERROR_CODE) ?: "CANCELLED"
        val message = data?.getStringExtra(ZxScannerActivity.EXTRA_ERROR_MESSAGE)
            ?: if (code == "CANCELLED") "已取消扫码" else "扫码失败，请重试"
        result.error(code, message, null)
    }

    private fun clearPendingCapture(deleteUri: Boolean = false) {
        val uri = pendingCaptureUri
        pendingCaptureUri = null
        if (deleteUri && uri != null) {
            try {
                contentResolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
        }
    }

    private fun readCaptureBytes(uri: Uri?, data: Intent?): ByteArray {
        if (uri != null) {
            contentResolver.openInputStream(uri)?.use { input ->
                val bytes = input.readBytes()
                if (bytes.isNotEmpty()) return bytes
            }
        }
        val thumb = data?.extras?.get("data") as? Bitmap
        if (thumb != null) {
            val out = java.io.ByteArrayOutputStream()
            thumb.compress(Bitmap.CompressFormat.JPEG, 90, out)
            return out.toByteArray()
        }
        throw IllegalStateException("未读取到拍摄图片")
    }

    private fun finishCameraResult(result: MethodChannel.Result, resultCode: Int, data: Intent?) {
        val action = pendingAction
        val uri = pendingCaptureUri
        pendingActivityResult = null
        pendingAction = null
        pendingCaptureUri = null
        if (resultCode != RESULT_OK) {
            result.error("CANCELLED", "已取消拍照", null)
            return
        }
        try {
            val bytes = readCaptureBytes(uri, data)
            val file = File(cacheDir, "zx_${action}_${System.currentTimeMillis()}.jpg")
            FileOutputStream(file).use { it.write(bytes) }
            result.success(
                mapOf(
                    "path" to file.absolutePath,
                    "uri" to (uri?.toString() ?: ""),
                    "size" to bytes.size.toLong(),
                    "mime" to "image/jpeg",
                    "source" to "camera",
                )
            )
        } catch (e: Exception) {
            result.error("CAPTURE_FAILED", e.message ?: "拍照结果读取失败", null)
        }
    }

    // ==================== 文件选择 / 下载 ====================

    private fun pickFile(accept: String, result: MethodChannel.Result) {
        if (busy(result)) return
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (accept.contains("image", ignoreCase = true)) "image/*" else "*/*"
            }
            pendingAction = "pick"
            pendingActivityResult = result
            startActivityForResult(intent, requestPick)
        } catch (e: Exception) {
            pendingAction = null
            pendingActivityResult = null
            result.error("NO_ACTIVITY", "未找到可用的文件选择器", null)
        }
    }

    private fun finishPickResult(result: MethodChannel.Result, resultCode: Int, data: Intent?) {
        pendingActivityResult = null
        pendingAction = null
        if (resultCode != RESULT_OK || data?.data == null) {
            result.error("CANCELLED", "已取消选择文件", null)
            return
        }
        try {
            val uri = data.data!!
            var displayName = "picked_${System.currentTimeMillis()}"
            var size = -1L
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) displayName = cursor.getString(nameIdx)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) size = cursor.getLong(sizeIdx)
                }
            }
            val safe = displayName.replace(Regex("[^A-Za-z0-9._-]"), "_").takeLast(90).ifEmpty { "picked.bin" }
            val target = File(cacheDir, "picked_${System.currentTimeMillis()}_$safe")
            contentResolver.openInputStream(uri).use { input ->
                if (input == null) throw IllegalStateException("无法读取所选文件")
                FileOutputStream(target).use { out -> input.copyTo(out) }
            }
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            result.success(
                mapOf(
                    "path" to target.absolutePath,
                    "name" to displayName,
                    "size" to target.length(),
                    "mime" to mime,
                    "uri" to uri.toString(),
                )
            )
        } catch (e: Exception) {
            result.error("PICK_FAILED", e.message ?: "文件选择失败", null)
        }
    }

    private fun downloadFile(rawUrl: String, result: MethodChannel.Result) {
        val url = rawUrl.trim()
        if (url.isEmpty() || !(url.startsWith("http://") || url.startsWith("https://"))) {
            result.error("INVALID_ARGUMENT", "仅支持下载 http/https 链接", null)
            return
        }
        ioExecutor.execute {
            var connection: HttpURLConnection? = null
            try {
                connection = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 10000
                    readTimeout = 30000
                    instanceFollowRedirects = true
                    requestMethod = "GET"
                }
                val code = connection.responseCode
                if (code !in 200..299) {
                    runOnUiThread { result.error("HTTP_ERROR", "下载失败（HTTP $code）", null) }
                    return@execute
                }
                val rawName = try {
                    URLDecoder.decode(URL(url).path.substringAfterLast('/'), "UTF-8")
                } catch (_: Exception) {
                    URL(url).path.substringAfterLast('/')
                }
                val safe = rawName.replace(Regex("[^A-Za-z0-9._-]"), "_").takeLast(90)
                    .ifEmpty { "download_${System.currentTimeMillis()}.bin" }
                val dir = File(filesDir, "downloads").apply { mkdirs() }
                val target = File(dir, "zx_${System.currentTimeMillis()}_$safe")
                connection.inputStream.use { input ->
                    FileOutputStream(target).use { out -> input.copyTo(out) }
                }
                val mime = connection.contentType ?: "application/octet-stream"
                runOnUiThread {
                    result.success(
                        mapOf(
                            "path" to target.absolutePath,
                            "name" to safe,
                            "size" to target.length(),
                            "mime" to mime,
                        )
                    )
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("DOWNLOAD_FAILED", e.message ?: "下载失败", null) }
            } finally {
                connection?.disconnect()
            }
        }
    }

    // ==================== 系统分享 ====================

    private fun shareText(title: String, text: String, result: MethodChannel.Result) {
        val safeTitle = title.trim()
        if (safeTitle.isEmpty()) {
            result.error("INVALID_ARGUMENT", "分享标题不能为空", null)
            return
        }
        val body = text.trim().ifEmpty { safeTitle }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_SUBJECT, safeTitle)
            putExtra(Intent.EXTRA_TEXT, body)
        }
        try {
            startActivity(Intent.createChooser(send, safeTitle))
            result.success(mapOf("started" to true))
        } catch (e: ActivityNotFoundException) {
            result.error("NO_ACTIVITY", "没有可用的系统分享应用", null)
        } catch (e: Exception) {
            result.error("SHARE_FAILED", e.message ?: "系统分享失败", null)
        }
    }

    // ==================== 打印 ====================

    private fun escapeHtml(raw: String): String = raw
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
        .replace("'", "&#39;")

    private fun printDocument(args: Map<*, *>, result: MethodChannel.Result) {
        val btAction = args["action"]?.toString()?.trim().orEmpty()
        if (btAction in setOf("status", "search", "connect", "disconnect", "preview", "print")) {
            val printer = bluetoothPrinter ?: ZxBluetoothPrinter(this).also { bluetoothPrinter = it }
            printer.handle(args, result)
            return
        }
        val settingsOnly = args["settingsOnly"] == true
        val docNo = args["docNo"]?.toString()?.trim().orEmpty()
        val title = args["title"]?.toString()?.trim().orEmpty().ifEmpty { "智享全链打印" }
        if (settingsOnly) {
            try {
                startActivity(Intent(Settings.ACTION_PRINT_SETTINGS))
                result.success(mapOf("openedSettings" to true))
            } catch (e: ActivityNotFoundException) {
                result.error("NO_ACTIVITY", "当前设备没有可用的系统打印设置页", null)
            } catch (e: Exception) {
                result.error("PRINT_FAILED", e.message ?: "无法打开打印设置", null)
            }
            return
        }
        val content = args["content"]?.toString().orEmpty().ifEmpty { "单据：${docNo.ifEmpty { title }}" }
        val html = "<html><head><meta charset='utf-8'/></head><body>" +
            "<h2>${escapeHtml(title)}</h2>" +
            "<p>单号：${escapeHtml(docNo.ifEmpty { "-" })}</p>" +
            "<pre style='white-space:pre-wrap;font-size:14px'>${escapeHtml(content)}</pre>" +
            "<p style='color:#888'>由智享全链生成</p></body></html>"
        try {
            printWebView?.destroy()
            val web = WebView(this)
            printWebView = web
            web.settings.javaScriptEnabled = false
            web.webViewClient = object : WebViewClient() {
                private var printed = false
                override fun onPageFinished(view: WebView, url: String) {
                    if (printed) return
                    printed = true
                    try {
                        val pm = getSystemService(Context.PRINT_SERVICE) as PrintManager
                        pm.print(title, view.createPrintDocumentAdapter(title), null)
                        result.success(mapOf("started" to true, "docNo" to docNo, "title" to title))
                    } catch (e: Exception) {
                        result.error("PRINT_FAILED", e.message ?: "打印失败", null)
                    }
                }
            }
            web.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
        } catch (e: Exception) {
            result.error("PRINT_FAILED", e.message ?: "打印失败", null)
        }
    }

    // ==================== 推送注册 / 本地通知通道 ====================

    private fun pushRegister(result: MethodChannel.Result) {
        if (pendingPushResult != null || pendingActivityResult != null) {
            result.error("BUSY", "已有平台操作进行中，请稍后再试", null)
            return
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingPushResult = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), requestPushPermission)
            return
        }
        finishPushRegister(result)
    }

    private fun finishPushRegister(result: MethodChannel.Result) {
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!manager.areNotificationsEnabled()) {
                result.error("PERMISSION_DENIED", "通知权限未开启，请在系统设置中开启", null)
                return
            }
            // 真实推送服务商（JPush/HMS/FCM）未接入/未配置：不得伪造 registered=true，
            // 也不得以本地演示通知冒充推送注册成功。仅通知权限本身可提示。
            result.error(
                "PUSH_NOT_CONFIGURED",
                "消息推送服务未配置（未接入推送服务商），暂不可用",
                null,
            )
        } catch (e: Exception) {
            result.error("PUSH_FAILED", e.message ?: "推送注册失败", null)
        }
    }

    // ==================== Activity / Permission 回调 ====================

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        when (requestCode) {
            requestPick -> {
                val result = pendingActivityResult
                if (result != null) finishPickResult(result, resultCode, data)
                return
            }
            requestScan -> {
                val result = pendingActivityResult
                pendingActivityResult = null
                pendingAction = null
                if (result != null) finishScanResult(result, resultCode, data)
                return
            }
            requestSpeechRecognition -> {
                val result = pendingActivityResult
                pendingActivityResult = null
                pendingAction = null
                if (result == null) return
                if (resultCode != RESULT_OK || data == null) {
                    result.error("CANCELLED", "已取消语音输入", null)
                    return
                }
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                val text = matches?.firstOrNull()?.trim().orEmpty()
                if (text.isEmpty()) {
                    result.error("NO_SPEECH", "未识别到语音，请重试", null)
                } else {
                    result.success(mapOf("text" to text))
                }
                return
            }
            requestCapture -> {
                val result = pendingActivityResult
                if (result != null) finishCameraResult(result, resultCode, data)
                return
            }
            else -> super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == requestPushPermission) {
            val result = pendingPushResult
            pendingPushResult = null
            if (result != null) {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    finishPushRegister(result)
                } else {
                    result.error("PERMISSION_DENIED", "通知权限未开启，请在系统设置中开启", null)
                }
            }
            return
        }
        if (requestCode == requestCameraPermission) {
            val result = pendingActivityResult
            val action = pendingAction ?: "capture"
            pendingActivityResult = null
            pendingAction = null
            if (result == null) return
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                result.error("PERMISSION_DENIED", "未授予相机权限，无法拍照", null)
                return
            }
            beginCameraCapture(action, result)
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // FlutterActivity 默认将返回交给 Flutter；保留默认行为供 PopScope 统一处理。
        super.onBackPressed()
    }
}
