package com.zhixiang.zxform_engine

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Paint
import android.graphics.RectF
import android.hardware.Camera
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import kotlin.math.abs

/**
 * 真实相机预览扫码（连续录码）：
 * - Camera 后置预览帧直接交给 ZXing 逐帧分析，不需要拍照/确认；
 * - 识别到一个条码后不关闭页面，继续扫描下一个条码并累计；
 * - 点击「完成（N）」一次性把累计条码回传 MainActivity；点击「取消」/系统返回丢弃本次扫描；
 * - `dedupe=true`（追溯码）：同一会话内同码只接收一次；
 * - `dedupe=false`（扫码选商品）：同码持续留在取景框内只记一次，移开后再次对准可再次回传，
 *   由业务层累加商品数量；
 * - 相机权限被拒、打开失败时如实回传 PERMISSION_DENIED / CAMERA_FAILED，不伪造成功。
 */
class ZxScannerActivity : Activity(), SurfaceHolder.Callback, Camera.PreviewCallback {

    companion object {
        const val EXTRA_CODES = "codes"
        const val EXTRA_CODE = "code"
        const val EXTRA_FORMAT = "format"
        const val EXTRA_ERROR_CODE = "errorCode"
        const val EXTRA_ERROR_MESSAGE = "errorMessage"
        const val EXTRA_CONTINUOUS = "continuous"
        const val EXTRA_DEDUPE = "dedupe"

        const val ERROR_CANCELLED = "CANCELLED"
        const val ERROR_PERMISSION_DENIED = "PERMISSION_DENIED"
        const val ERROR_CAMERA_FAILED = "CAMERA_FAILED"

        private const val REQUEST_CAMERA = 51001
        private const val MAX_CODES = 200
        private const val DECODE_INTERVAL_MS = 140L
        private const val CONFIRM_WINDOW_MS = 1500L
        private const val REPEAT_SCAN_REARM_MS = 800L
        private const val DECODE_BUFFER_COUNT = 2
        private const val TAG = "ZxScanner"
    }

    private var surfaceView: ZxScannerSurfaceView? = null
    private var overlay: ZxScanOverlayView? = null
    private var camera: Camera? = null
    private var cameraId = 0
    private var cameraOrientation = 90
    private var previewWidth = 1280
    private var previewHeight = 720
    private var previewing = false
    private var surfaceReady = false
    private var resumed = false
    private var permissionAsked = false
    private var resultDelivered = false
    private var continuous = true
    private var dedupe = true

    private var lastDecodeAt = 0L
    private val acceptedCodes = HashSet<String>()
    private val lastSeenAt = HashMap<String, Long>()
    private val recentHits = HashMap<String, MutableList<Long>>()
    private var rotatedFrame: ByteArray? = null
    private var hapticAt = 0L

    private val foundCodes = ArrayList<String>()
    private val foundFormats = ArrayList<String>()
    private val reader = MultiFormatReader()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = Color.BLACK
        continuous = intent?.getBooleanExtra(EXTRA_CONTINUOUS, true) ?: true
        dedupe = intent?.getBooleanExtra(EXTRA_DEDUPE, true) ?: true
        initReader()
        buildContentView()
        if (!hasCameraPermission()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !permissionAsked) {
                permissionAsked = true
                requestPermissions(arrayOf(Manifest.permission.CAMERA), REQUEST_CAMERA)
            } else if (!permissionAsked) {
                finishWithError(ERROR_CAMERA_FAILED, "当前系统无法申请相机权限")
            }
        }
    }

    private fun initReader() {
        val hints = HashMap<DecodeHintType, Any>()
        hints[DecodeHintType.TRY_HARDER] = java.lang.Boolean.TRUE
        hints[DecodeHintType.POSSIBLE_FORMATS] = listOf(
            BarcodeFormat.QR_CODE,
            BarcodeFormat.CODE_128,
            BarcodeFormat.CODE_39,
            BarcodeFormat.EAN_13,
            BarcodeFormat.EAN_8,
            BarcodeFormat.UPC_A,
            BarcodeFormat.UPC_E,
            BarcodeFormat.DATA_MATRIX,
            BarcodeFormat.PDF_417,
            BarcodeFormat.AZTEC,
            BarcodeFormat.ITF,
            BarcodeFormat.CODABAR,
        )
        reader.setHints(hints)
    }

    private fun buildContentView() {
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        val sv = ZxScannerSurfaceView(this)
        surfaceView = sv
        sv.holder.addCallback(this)
        root.addView(
            sv,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER,
            ),
        )
        val ov = ZxScanOverlayView(this)
        ov.continuous = continuous
        overlay = ov
        ov.onCancel = { cancelScan() }
        ov.onDone = { finishWithCodes() }
        root.addView(
            ov,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        setContentView(root)
    }

    private fun hasCameraPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_CAMERA) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            openCameraIfReady()
        } else {
            finishWithError(ERROR_PERMISSION_DENIED, "未授予相机权限，无法扫码")
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        openCameraIfReady()
    }

    override fun onPause() {
        resumed = false
        releaseCamera()
        super.onPause()
    }

    override fun onDestroy() {
        releaseCamera()
        super.onDestroy()
    }

    // ==================== Surface / Camera ====================

    override fun surfaceCreated(holder: SurfaceHolder) {
        surfaceReady = true
        openCameraIfReady()
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        // Surface 尺寸变化时预览会由系统缩放；无需重启相机。
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        surfaceReady = false
        releaseCamera()
    }

    private fun hasSurface(): Boolean {
        val holder = surfaceView?.holder ?: return false
        return surfaceReady && holder.surface != null && holder.surface.isValid
    }

    private fun openCameraIfReady() {
        if (camera != null || resultDelivered || !resumed || !hasSurface() || !hasCameraPermission()) return
        try {
            cameraId = pickBackCameraId()
            val info = Camera.CameraInfo()
            Camera.getCameraInfo(cameraId, info)
            cameraOrientation = info.orientation
            val cam = Camera.open(cameraId)
            camera = cam
            val params = cam.parameters
            val size = choosePreviewSize(params.supportedPreviewSizes)
            previewWidth = size.width
            previewHeight = size.height
            params.setPreviewSize(size.width, size.height)
            params.setPreviewFormat(ImageFormat.NV21)
            val modes = params.supportedFocusModes
            if (modes != null) {
                if (modes.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                    params.focusMode = Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE
                } else if (modes.contains(Camera.Parameters.FOCUS_MODE_AUTO)) {
                    params.focusMode = Camera.Parameters.FOCUS_MODE_AUTO
                }
            }
            cam.parameters = params
            cam.setDisplayOrientation(displayOrientation(info))
            surfaceView?.setPortraitAspect(previewWidth.toFloat() / previewHeight.toFloat())
            cam.setPreviewDisplay(surfaceView?.holder)
            val bufferSize = previewWidth * previewHeight * 3 / 2
            // 双回调缓冲：解码期间相机仍可填充下一帧，减少丢帧/“Out of buffers”。
            repeat(DECODE_BUFFER_COUNT) { cam.addCallbackBuffer(ByteArray(bufferSize)) }
            rotatedFrame = ByteArray(previewWidth * previewHeight)
            cam.setPreviewCallbackWithBuffer(this)
            cam.startPreview()
            previewing = true
            Log.i(TAG, "preview started ${previewWidth}x${previewHeight} cameraRotation=$cameraOrientation")
        } catch (e: Exception) {
            releaseCamera()
            finishWithError(ERROR_CAMERA_FAILED, "相机不可用或打开失败：${e.message ?: "未知错误"}")
        }
    }

    private fun pickBackCameraId(): Int {
        val info = Camera.CameraInfo()
        val count = Camera.getNumberOfCameras()
        for (i in 0 until count) {
            Camera.getCameraInfo(i, info)
            if (info.facing == Camera.CameraInfo.CAMERA_FACING_BACK) return i
        }
        return 0
    }

    private fun choosePreviewSize(sizes: List<Camera.Size>): Camera.Size {
        // 优先 1920x1080：条码模块在预览 Y 平面中像素更多，CODE_128 更稳定；不可用时退回 ~720p。
        sizes.filter { it.width > it.height && it.width in 1600..1920 }
            .minByOrNull { abs(it.width - 1920) + abs(it.height - 1080) }
            ?.let { return it }
        sizes.filter { it.width > it.height && it.width in 960..1600 }
            .minByOrNull { abs(it.width - 1280) + abs(it.height - 720) }
            ?.let { return it }
        return sizes.filter { it.width > it.height }.minByOrNull { abs(it.width - 1280) }
            ?: sizes.maxByOrNull { it.width.toLong() * it.height.toLong() }
            ?: throw IllegalStateException("相机未报告可用预览尺寸")
    }

    private fun displayRotation(): Int {
        val rotation = (getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
        return when (rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
    }

    private fun displayOrientation(info: Camera.CameraInfo): Int {
        val degrees = displayRotation()
        return if (info.facing == Camera.CameraInfo.CAMERA_FACING_FRONT) {
            (info.orientation + degrees) % 360
        } else {
            (info.orientation - degrees + 360) % 360
        }
    }

    private fun releaseCamera() {
        val cam = camera ?: return
        camera = null
        previewing = false
        try {
            cam.setPreviewCallbackWithBuffer(null)
        } catch (_: Exception) {
        }
        try {
            cam.stopPreview()
        } catch (_: Exception) {
        }
        try {
            cam.release()
        } catch (_: Exception) {
        }
    }

    // ==================== 连续预览帧解码 ====================

    override fun onPreviewFrame(data: ByteArray?, cam: Camera?) {
        if (data == null || cam == null) return
        if (resultDelivered || !previewing) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastDecodeAt < DECODE_INTERVAL_MS) {
            cam.addCallbackBuffer(data)
            return
        }
        lastDecodeAt = now
        try {
            val luminance = rotatedFrame ?: ByteArray(previewWidth * previewHeight).also { rotatedFrame = it }
            rotateYPlaneInto(data, previewWidth, previewHeight, cameraOrientation, luminance)
            val source = PlanarYUVLuminanceSource(
                luminance,
                rotatedWidth(),
                rotatedHeight(),
                0,
                0,
                rotatedWidth(),
                rotatedHeight(),
                false,
            )
            val bitmap = BinaryBitmap(HybridBinarizer(source))
            val decoded = try {
                reader.decodeWithState(bitmap)
            } catch (_: ReaderException) {
                null
            }
            if (decoded != null) {
                val text = decoded.text.trim()
                if (text.isNotEmpty()) handleDecoded(text, decoded.barcodeFormat.name, now)
            }
        } catch (_: Exception) {
            // 单帧解码异常不影响后续预览帧；不伪造识别结果。
        }
        if (!resultDelivered) {
            try {
                cam.addCallbackBuffer(data)
            } catch (_: Exception) {
            }
        }
    }

    private fun rotatedWidth(): Int = if (cameraOrientation == 90 || cameraOrientation == 270) previewHeight else previewWidth

    private fun rotatedHeight(): Int = if (cameraOrientation == 90 || cameraOrientation == 270) previewWidth else previewHeight

    /**
     * 连续录码的稳定性策略：
     * 1) 一个候选条码必须在 CONFIRM_WINDOW_MS 内被同一文本命中至少 2 次才接收，过滤单帧误读/半截码；
     * 2) dedupe=true（追溯码）：会话内同一码永久去重，一码只能录一次；
     * 3) dedupe=false（扫码选商品）：同码持续留在画面内只记一次，离开取景框超过
     *    REPEAT_SCAN_REARM_MS 后允许再次录入，由业务层把重复条码累加为数量；
     * 4) 不同文本命中 2 次立即接收（A → B 无需等待），支持连续录入不同商品。
     */
    private fun handleDecoded(text: String, format: String, now: Long) {
        if (acceptedCodes.contains(text)) {
            if (dedupe) return
            val lastSeen = lastSeenAt[text] ?: now
            if (now - lastSeen < REPEAT_SCAN_REARM_MS) {
                lastSeenAt[text] = now
                return
            }
            // 同码已离开取景框足够久，重新武装以支持重复扫描计数。
            acceptedCodes.remove(text)
            lastSeenAt.remove(text)
            recentHits.remove(text)
        }
        val hits = recentHits.getOrPut(text) { mutableListOf() }
        hits.add(now)
        hits.removeAll { now - it > CONFIRM_WINDOW_MS }
        if (recentHits.size > 16) {
            val it = recentHits.entries.iterator()
            while (it.hasNext()) {
                val e = it.next()
                if (e.value.isEmpty() || now - e.value.last() > CONFIRM_WINDOW_MS) it.remove()
            }
        }
        if (hits.size < 2) return
        recentHits.remove(text)
        acceptedCodes.add(text)
        if (!dedupe) lastSeenAt[text] = now
        foundCodes.add(text)
        foundFormats.add(format)
        Log.i(TAG, "decoded code=$text format=$format count=${foundCodes.size}")
        if (now - hapticAt > 250) {
            hapticAt = now
            surfaceView?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        }
        overlay?.update(foundCodes.size, text)
        if (!continuous || foundCodes.size >= MAX_CODES) {
            finishWithCodes()
        }
    }

    /**
     * 旧 Camera 预览回调返回 NV21：前 previewWidth*previewHeight 字节为 Y 亮度平面（行优先）。
     * 将 Y 平面按 cameraOrientation 顺时针旋转为正向（本 Activity 锁定竖屏），再交给 ZXing。
     */
    private fun rotateYPlaneInto(y: ByteArray, w: Int, h: Int, rotation: Int, out: ByteArray) {
        if (out.size < w * h) throw IllegalArgumentException("旋转缓冲区不足")
        val rot = ((rotation % 360) + 360) % 360
        when (rot) {
            90 -> {
                // 新宽 = h，新高 = w；顺时针 90°。
                for (dy in 0 until w) {
                    val destRow = dy * h
                    for (dx in 0 until h) {
                        out[destRow + dx] = y[(h - 1 - dx) * w + dy]
                    }
                }
            }
            180 -> {
                for (dy in 0 until h) {
                    val srcRow = (h - 1 - dy) * w
                    val destRow = dy * w
                    for (dx in 0 until w) {
                        out[destRow + dx] = y[srcRow + (w - 1 - dx)]
                    }
                }
            }
            270 -> {
                for (dy in 0 until w) {
                    val destRow = dy * h
                    for (dx in 0 until h) {
                        out[destRow + dx] = y[dx * w + (w - 1 - dy)]
                    }
                }
            }
            else -> System.arraycopy(y, 0, out, 0, w * h)
        }
    }

    // ==================== 完成 / 取消 ====================

    private fun finishWithCodes() {
        if (resultDelivered) return
        if (foundCodes.isEmpty()) return
        resultDelivered = true
        releaseCamera()
        val data = Intent()
        data.putStringArrayListExtra(EXTRA_CODES, ArrayList(foundCodes))
        data.putStringArrayListExtra("formats", ArrayList(foundFormats))
        data.putExtra(EXTRA_CODE, foundCodes[0])
        data.putExtra(EXTRA_FORMAT, foundFormats[0])
        data.putExtra("source", "preview")
        Log.i(TAG, "finish codes=$foundCodes formats=$foundFormats")
        setResult(RESULT_OK, data)
        finish()
    }

    private fun cancelScan() {
        if (resultDelivered) return
        Log.i(TAG, "cancelled collected=${foundCodes.size}")
        resultDelivered = true
        releaseCamera()
        val data = Intent()
        data.putExtra(EXTRA_ERROR_CODE, ERROR_CANCELLED)
        data.putExtra(EXTRA_ERROR_MESSAGE, "已取消扫码")
        setResult(RESULT_CANCELED, data)
        finish()
    }

    private fun finishWithError(code: String, message: String) {
        if (resultDelivered) return
        Log.w(TAG, "error code=$code message=$message")
        resultDelivered = true
        releaseCamera()
        val data = Intent()
        data.putExtra(EXTRA_ERROR_CODE, code)
        data.putExtra(EXTRA_ERROR_MESSAGE, message)
        setResult(RESULT_CANCELED, data)
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        cancelScan()
    }

    // ==================== Views ====================

    /** 预览 Surface 按旋转后的真实宽高比居中显示，避免竖屏下被拉伸。 */
    private class ZxScannerSurfaceView(context: Context) : SurfaceView(context) {
        private var portraitHeightPerWidth = 1280f / 720f

        fun setPortraitAspect(aspect: Float) {
            portraitHeightPerWidth = aspect
            requestLayout()
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val width = MeasureSpec.getSize(widthMeasureSpec)
            val maxHeight = MeasureSpec.getSize(heightMeasureSpec)
            var height = (width * portraitHeightPerWidth).toInt()
            if (maxHeight > 0 && height > maxHeight) height = maxHeight
            setMeasuredDimension(width, height)
        }
    }

    /** 全屏取景蒙层：扫码框、提示、取消与「完成（N）」按钮全部自绘，不引入额外依赖。 */
    private class ZxScanOverlayView(context: Context) : View(context) {
        var onCancel: (() -> Unit)? = null
        var onDone: (() -> Unit)? = null
        var continuous = true
        private var count = 0
        private var lastText: String? = null
        private val density = resources.displayMetrics.density
        private val scaled = resources.displayMetrics.scaledDensity

        private val dimPaint = Paint().apply {
            color = Color.argb(150, 0, 0, 0)
            style = Paint.Style.FILL
        }
        private val framePaint = Paint().apply {
            color = Color.argb(230, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = dp(2f)
        }
        private val cornerPaint = Paint().apply {
            color = Color.rgb(47, 111, 237)
            style = Paint.Style.STROKE
            strokeWidth = dp(5f)
            strokeCap = Paint.Cap.ROUND
        }
        private val laserPaint = Paint().apply {
            color = Color.argb(170, 47, 111, 237)
            style = Paint.Style.FILL
        }
        private val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = sp(20f)
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
        }
        private val hintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = sp(15f)
            textAlign = Paint.Align.CENTER
        }
        private val smallPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(147, 197, 253)
            textSize = sp(17f)
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
        }
        private val buttonPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        private val buttonTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = sp(17f)
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
        }
        private val cancelRect = RectF()
        private val doneRect = RectF()

        fun update(total: Int, last: String?) {
            count = total
            lastText = last
            invalidate()
        }

        private fun dp(v: Float): Float = v * density
        private fun sp(v: Float): Float = v * scaled

        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            super.onSizeChanged(w, h, oldw, oldh)
            cancelRect.set(dp(12f), dp(16f), dp(12f) + dp(88f), dp(16f) + dp(52f))
            doneRect.set(w / 2f - dp(132f), h - dp(124f), w / 2f + dp(132f), h - dp(48f))
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return
            val left = w * 0.07f
            val right = w * 0.93f
            val top = h * 0.30f
            val bottom = h * 0.55f

            // 扫码框以外压暗
            canvas.drawRect(0f, 0f, w, top, dimPaint)
            canvas.drawRect(0f, bottom, w, h, dimPaint)
            canvas.drawRect(0f, top, left, bottom, dimPaint)
            canvas.drawRect(right, top, w, bottom, dimPaint)

            // 四角蓝色括号
            val arm = dp(30f)
            canvas.drawLine(left, top + arm, left, top, cornerPaint)
            canvas.drawLine(left, top, left + arm, top, cornerPaint)
            canvas.drawLine(right - arm, top, right, top, cornerPaint)
            canvas.drawLine(right, top, right, top + arm, cornerPaint)
            canvas.drawLine(left, bottom - arm, left, bottom, cornerPaint)
            canvas.drawLine(left, bottom, left + arm, bottom, cornerPaint)
            canvas.drawLine(right - arm, bottom, right, bottom, cornerPaint)
            canvas.drawLine(right, bottom, right, bottom - arm, cornerPaint)
            // 扫描线
            canvas.drawRect(left + dp(10f), (top + bottom) / 2f - dp(1f), right - dp(10f), (top + bottom) / 2f + dp(1f), laserPaint)

            // 顶部标题与取消
            canvas.drawText(if (continuous) "连续扫码" else "扫码查询商品", w / 2f, dp(50f), titlePaint)
            canvas.drawRect(cancelRect, buttonPaint.apply { color = Color.argb(90, 255, 255, 255) })
            buttonTextPaint.textSize = sp(15f)
            canvas.drawText("取消", cancelRect.centerX(), cancelRect.centerY() + dp(5f), buttonTextPaint)

            // 状态提示
            val hintY = bottom + dp(40f)
            if (count == 0) {
                canvas.drawText(
                    if (continuous) "将条码对准取景框，自动识别" else "将商品条码对准取景框，自动识别",
                    w / 2f, hintY, hintPaint,
                )
                canvas.drawText(
                    if (continuous) "支持连续录码，无需拍照" else "无需拍照，识别后自动查询商品",
                    w / 2f, hintY + dp(28f), hintPaint.apply { alpha = 180 },
                )
            } else {
                canvas.drawText("已识别 $count 个条码，继续对准下一个", w / 2f, hintY, hintPaint)
                val tail = if (lastText.orEmpty().length > 34) lastText.orEmpty().substring(0, 34) + "…" else lastText.orEmpty()
                canvas.drawText("最近：$tail", w / 2f, hintY + dp(30f), smallPaint)
            }
            hintPaint.alpha = 255

            // 底部主按钮
            buttonPaint.color = if (count > 0) Color.rgb(47, 111, 237) else Color.argb(110, 255, 255, 255)
            canvas.drawRoundRect(doneRect, dp(26f), dp(26f), buttonPaint)
            buttonTextPaint.textSize = sp(17f)
            canvas.drawText(if (count > 0) "完成（$count）" else "等待识别", doneRect.centerX(), doneRect.centerY() + dp(6f), buttonTextPaint)
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) {
                if (cancelRect.contains(event.x, event.y)) {
                    onCancel?.invoke()
                } else if (count > 0 && doneRect.contains(event.x, event.y)) {
                    onDone?.invoke()
                }
            }
            return true
        }
    }
}
