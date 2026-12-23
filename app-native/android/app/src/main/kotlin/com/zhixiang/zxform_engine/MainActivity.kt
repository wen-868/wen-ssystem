package com.zhixiang.zxform_engine

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val phoneChannel = "com.zhixiang.zxform_engine/phone"
    private val storageChannel = "com.zhixiang.zxform_engine/storage"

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
    }
}
