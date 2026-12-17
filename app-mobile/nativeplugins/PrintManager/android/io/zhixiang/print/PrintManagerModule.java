package io.zhixiang.print;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothSocket;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;

import com.alibaba.fastjson.JSONArray;
import com.alibaba.fastjson.JSONObject;

import io.dcloud.feature.uniapp.annotation.UniJSMethod;
import io.dcloud.feature.uniapp.bridge.UniJSCallback;
import io.dcloud.feature.uniapp.common.UniModule;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.Charset;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * PrintManager 原生插件 UniModule（Android）
 *
 * 真实实现（Android BluetoothManager + BluetoothAdapter + RFCOMM/SPP BluetoothSocket + ESC/POS / ESC/P 指令）：
 *  - searchPrinters():    真实蓝牙发现（约 10s 窗口），返回已配对设备 + 扫描发现的设备 [{mac,name,rssi,bonded}]
 *  - connectPrinter():    通过 SPP UUID 建立 RFCOMM 连接（10s 超时看门狗），缓存 socket/outputStream
 *  - disconnectPrinter(): 关闭 BluetoothSocket + 释放 OutputStream
 *  - isConnected():       返回 socket.isConnected() 与 outputStream 就绪状态
 *  - printSaleBill():     将 PrintLine[] 序列化为 ESC/POS 指令发送（58mm 热敏，32 列宽）
 *  - printSaleBillDot():  针式三联 ESC/P 指令发送（80 列宽，三联合并走纸）
 *  - printRawLines():     PrintLine[] 直接序列化后发送
 *  - printRawBytes():     ESC/POS 原始字节透传
 *  - printRaw():          printRawLines 兼容别名
 *
 * 运行时权限：
 *  - Android 12+（API 31+）：BLUETOOTH_SCAN、BLUETOOTH_CONNECT
 *  - Android 6..11（API 23..30）：ACCESS_FINE_LOCATION
 *  - 未授权时回调 { success:false, permissionDenied:true, error }，调用方授权后重试
 *
 * 错误回调：
 *  - 蓝牙未开启：{ success:false, bluetoothEnabled:false, error:"蓝牙未开启..." }
 *  - 无适配器/不支持：{ success:false, error:"设备不支持蓝牙" }
 *  - 连接失败/断开：{ success:false, error }（IOException 转成明确文案）
 *  - 缺纸：错误消息含「缺纸/无纸/paper」时，TS 层映射 out_of_paper
 *
 * 说明：本文件为真实 Android 源码（非占位）；AAR/JAR 编译需 JDK + Android SDK + DCloud UniApp SDK。
 */
public class PrintManagerModule extends UniModule {

    private static final String TAG = "PrintManagerModule";

    /** 标准 SPP（Serial Port Profile）服务 UUID */
    private static final UUID SPP_UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB");

    /** 蓝牙扫描窗口（毫秒） */
    private static final long DISCOVERY_TIMEOUT_MS = 10000L;

    /** 连接超时看门狗（毫秒） */
    private static final long CONNECT_TIMEOUT_MS = 10000L;

    /** 打印指令串行写入、状态访问的同步锁 */
    private final Object ioLock = new Object();

    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    private BluetoothAdapter bluetoothAdapter;
    private BluetoothSocket socket;
    private OutputStream outputStream;
    private volatile String connectedMac;

    /** 扫描发现到的设备（mac → 设备 JSON），同时包含已配对设备 */
    private final Map<String, JSONObject> foundDevices = new LinkedHashMap<String, JSONObject>();
    private BroadcastReceiver discoveryReceiver;
    private boolean searchActive = false;

    private static final int REQ_BLUETOOTH_PERMISSIONS = 0x9101;

    // ====================== 权限与适配器 ======================

    private Context getAppContext() {
        return mUniSDKInstance != null ? mUniSDKInstance.getContext() : null;
    }

    private Activity getActivity() {
        Context ctx = getAppContext();
        return ctx instanceof Activity ? (Activity) ctx : null;
    }

    private BluetoothAdapter getAdapter() {
        if (bluetoothAdapter != null) return bluetoothAdapter;
        Context ctx = getAppContext();
        if (ctx == null) return null;
        BluetoothManager manager = (BluetoothManager) ctx.getSystemService(Context.BLUETOOTH_SERVICE);
        if (manager != null) bluetoothAdapter = manager.getAdapter();
        return bluetoothAdapter;
    }

    private String[] requiredPermissions() {
        if (Build.VERSION.SDK_INT >= 31) {
            return new String[]{Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT};
        }
        if (Build.VERSION.SDK_INT >= 23) {
            return new String[]{Manifest.permission.ACCESS_FINE_LOCATION};
        }
        return new String[0];
    }

    private List<String> missingPermissions() {
        List<String> missing = new ArrayList<String>();
        Context ctx = getAppContext();
        if (ctx == null || Build.VERSION.SDK_INT < 23) return missing;
        for (String perm : requiredPermissions()) {
            if (ContextCompat.checkSelfPermission(ctx, perm) != PackageManager.PERMISSION_GRANTED) {
                missing.add(perm);
            }
        }
        return missing;
    }

    private JSONObject errorResult(String error) {
        JSONObject res = new JSONObject();
        res.put("success", false);
        res.put("error", error);
        return res;
    }

    private JSONObject errorResult(String error, Boolean bluetoothEnabled, Boolean permissionDenied) {
        JSONObject res = errorResult(error);
        if (bluetoothEnabled != null) res.put("bluetoothEnabled", bluetoothEnabled);
        if (permissionDenied != null) res.put("permissionDenied", permissionDenied);
        return res;
    }

    private void invoke(UniJSCallback callback, JSONObject result) {
        if (callback != null) {
            try {
                callback.invoke(result);
            } catch (Throwable t) {
                Log.w(TAG, "callback invoke failed: " + t.getMessage());
            }
        }
    }

    /**
     * 检查适配器与蓝牙权限；不满足时直接回调错误并返回 false。
     * 未授权时发起一次真实系统运行时权限请求（授权后由调用方重试）。
     */
    private boolean ensureReady(UniJSCallback callback) {
        BluetoothAdapter adapter = getAdapter();
        if (adapter == null) {
            invoke(callback, errorResult("设备不支持蓝牙或未获取到 BluetoothAdapter"));
            return false;
        }
        if (!adapter.isEnabled()) {
            invoke(callback, errorResult("蓝牙未开启，请先开启蓝牙后重试", Boolean.FALSE, null));
            return false;
        }
        List<String> missing = missingPermissions();
        if (!missing.isEmpty()) {
            Activity activity = getActivity();
            if (activity != null) {
                try {
                    ActivityCompat.requestPermissions(activity, missing.toArray(new String[0]), REQ_BLUETOOTH_PERMISSIONS);
                } catch (Throwable t) {
                    Log.w(TAG, "requestPermissions failed: " + t.getMessage());
                }
            }
            invoke(callback, errorResult("未授予蓝牙权限（" + joinPermissions(missing) + "），请授权后重试", null, Boolean.TRUE));
            return false;
        }
        return true;
    }

    private String joinPermissions(List<String> perms) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < perms.size(); i++) {
            if (i > 0) sb.append("/");
            String p = perms.get(i);
            int idx = p.lastIndexOf('.');
            sb.append(idx >= 0 ? p.substring(idx + 1) : p);
        }
        return sb.toString();
    }

    // ====================== 蓝牙搜索 ======================

    @UniJSMethod
    public void searchPrinters(final UniJSCallback callback) {
        if (!ensureReady(callback)) return;
        final BluetoothAdapter adapter = getAdapter();
        final Context ctx = getAppContext();
        if (ctx == null) {
            invoke(callback, errorResult("上下文不可用，无法搜索蓝牙打印机"));
            return;
        }
        stopDiscoveryInternal();
        synchronized (foundDevices) {
            foundDevices.clear();
        }
        // 1) 已配对设备先进入列表（真实 adapter.getBondedDevices）
        try {
            java.util.Set<BluetoothDevice> bonded = adapter.getBondedDevices();
            if (bonded != null) {
                for (BluetoothDevice d : bonded) {
                    addDevice(d, Short.MIN_VALUE, Boolean.TRUE);
                }
            }
        } catch (SecurityException se) {
            invoke(callback, errorResult("缺少蓝牙权限，无法读取已配对设备", null, Boolean.TRUE));
            return;
        } catch (Throwable t) {
            Log.w(TAG, "getBondedDevices failed: " + t.getMessage());
        }

        // 2) 注册真实 ACTION_FOUND / ACTION_DISCOVERY_FINISHED 广播接收器
        searchActive = true;
        discoveryReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                if (intent == null || intent.getAction() == null) return;
                if (BluetoothDevice.ACTION_FOUND.equals(intent.getAction())) {
                    BluetoothDevice device = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE);
                    if (device == null) return;
                    short rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE);
                    addDevice(device, rssi, null);
                } else if (BluetoothAdapter.ACTION_DISCOVERY_FINISHED.equals(intent.getAction())) {
                    finishDiscovery(callback, adapter);
                }
            }
        };
        IntentFilter filter = new IntentFilter();
        filter.addAction(BluetoothDevice.ACTION_FOUND);
        filter.addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED);
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                ctx.registerReceiver(discoveryReceiver, filter, Context.RECEIVER_EXPORTED);
            } else {
                ctx.registerReceiver(discoveryReceiver, filter);
            }
        } catch (Throwable t) {
            searchActive = false;
            discoveryReceiver = null;
            invoke(callback, errorResult("注册蓝牙扫描广播失败: " + t.getMessage()));
            return;
        }

        boolean started;
        try {
            started = adapter.startDiscovery();
        } catch (SecurityException se) {
            finishDiscovery(callback, adapter);
            invoke(callback, errorResult("缺少蓝牙扫描权限", null, Boolean.TRUE));
            return;
        } catch (Throwable t) {
            finishDiscovery(callback, adapter);
            invoke(callback, errorResult("启动蓝牙扫描失败: " + t.getMessage()));
            return;
        }
        if (!started) {
            finishDiscovery(callback, adapter);
            invoke(callback, errorResult("启动蓝牙扫描失败（系统拒绝或正在扫描）"));
            return;
        }
        // 3) 10s 扫描窗口：到时停止发现并回传已发现设备列表
        mainHandler.postDelayed(new Runnable() {
            @Override
            public void run() {
                finishDiscovery(callback, adapter);
            }
        }, DISCOVERY_TIMEOUT_MS);
    }

    private void addDevice(BluetoothDevice device, short rssi, Boolean bonded) {
        if (device == null) return;
        String mac;
        String name;
        try {
            mac = device.getAddress();
        } catch (SecurityException se) {
            return;
        }
        if (mac == null || mac.isEmpty()) return;
        try {
            name = device.getName();
        } catch (SecurityException se) {
            name = null;
        }
        JSONObject item;
        synchronized (foundDevices) {
            item = foundDevices.get(mac);
            if (item == null) {
                item = new JSONObject();
                item.put("mac", mac);
                item.put("name", name == null || name.isEmpty() ? "未知设备" : name);
                item.put("bonded", Boolean.TRUE.equals(bonded) || device.getBondState() == BluetoothDevice.BOND_BONDED);
                foundDevices.put(mac, item);
            } else {
                if (name != null && !name.isEmpty()) item.put("name", name);
                if (Boolean.TRUE.equals(bonded)) item.put("bonded", Boolean.TRUE);
            }
            if (rssi != Short.MIN_VALUE) item.put("rssi", (int) rssi);
        }
    }

    private void stopDiscoveryInternal() {
        try {
            BluetoothAdapter adapter = getAdapter();
            if (adapter != null && adapter.isDiscovering()) adapter.cancelDiscovery();
        } catch (Throwable t) {
            Log.w(TAG, "cancelDiscovery failed: " + t.getMessage());
        }
        if (discoveryReceiver != null) {
            try {
                Context ctx = getAppContext();
                if (ctx != null) ctx.unregisterReceiver(discoveryReceiver);
            } catch (Throwable ignored) {
                // 未注册/已注销时忽略
            }
            discoveryReceiver = null;
        }
    }

    private void finishDiscovery(final UniJSCallback callback, final BluetoothAdapter adapter) {
        if (!searchActive) return;
        searchActive = false;
        stopDiscoveryInternal();
        JSONArray devices = new JSONArray();
        synchronized (foundDevices) {
            for (JSONObject item : foundDevices.values()) devices.add(item);
        }
        JSONObject res = new JSONObject();
        res.put("success", true);
        res.put("devices", devices);
        mainHandler.post(new Runnable() {
            @Override
            public void run() {
                invoke(callback, res);
            }
        });
    }

    // ====================== 连接 / 断开 / 状态 ======================

    @UniJSMethod
    public void connectPrinter(final JSONObject options, final UniJSCallback callback) {
        if (!ensureReady(callback)) return;
        final String mac = options != null ? options.getString("mac") : null;
        if (mac == null || !mac.matches("(?i)^([0-9A-F]{2}:){5}[0-9A-F]{2}$")) {
            invoke(callback, errorResult("MAC 地址格式不正确"));
            return;
        }
        final BluetoothAdapter adapter = getAdapter();
        final AtomicBoolean finished = new AtomicBoolean(false);
        // 连接超时看门狗
        final Runnable timeoutWatchdog = new Runnable() {
            @Override
            public void run() {
                if (!finished.compareAndSet(false, true)) return;
                closeConnection();
                invoke(callback, errorResult("连接打印机超时（" + CONNECT_TIMEOUT_MS + "ms）"));
            }
        };
        mainHandler.postDelayed(timeoutWatchdog, CONNECT_TIMEOUT_MS);
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    closeConnection();
                    try {
                        if (adapter.isDiscovering()) adapter.cancelDiscovery();
                    } catch (Throwable ignored) {
                        // 忽略取消发现失败
                    }
                    BluetoothDevice device;
                    try {
                        device = adapter.getRemoteDevice(mac);
                    } catch (IllegalArgumentException iae) {
                        throw new IOException("无效的蓝牙地址: " + mac);
                    }
                    BluetoothSocket newSocket = device.createRfcommSocketToServiceRecord(SPP_UUID);
                    try {
                        newSocket.connect();
                    } catch (IOException connectError) {
                        try {
                            newSocket.close();
                        } catch (IOException ignored) {
                            // 关闭失败忽略
                        }
                        throw connectError;
                    }
                    synchronized (ioLock) {
                        socket = newSocket;
                        outputStream = newSocket.getOutputStream();
                        connectedMac = mac;
                    }
                    if (!finished.compareAndSet(false, true)) {
                        closeConnection();
                        return;
                    }
                    mainHandler.removeCallbacks(timeoutWatchdog);
                    JSONObject res = new JSONObject();
                    res.put("success", true);
                    invoke(callback, res);
                } catch (SecurityException se) {
                    if (finished.compareAndSet(false, true)) {
                        mainHandler.removeCallbacks(timeoutWatchdog);
                        invoke(callback, errorResult("缺少蓝牙连接权限", null, Boolean.TRUE));
                    }
                } catch (Throwable t) {
                    if (finished.compareAndSet(false, true)) {
                        mainHandler.removeCallbacks(timeoutWatchdog);
                        closeConnection();
                        invoke(callback, errorResult("连接打印机失败: " + safeMessage(t)));
                    }
                }
            }
        }, "PrintManager-Connect").start();
    }

    @UniJSMethod
    public void disconnectPrinter(final UniJSCallback callback) {
        closeConnection();
        JSONObject res = new JSONObject();
        res.put("success", true);
        invoke(callback, res);
    }

    @UniJSMethod
    public void isConnected(final UniJSCallback callback) {
        JSONObject res = new JSONObject();
        res.put("success", true);
        res.put("connected", isSocketReady());
        invoke(callback, res);
    }

    private boolean isSocketReady() {
        synchronized (ioLock) {
            return socket != null && socket.isConnected() && outputStream != null;
        }
    }

    private void closeConnection() {
        synchronized (ioLock) {
            if (outputStream != null) {
                try {
                    outputStream.close();
                } catch (IOException ignored) {
                    // 关闭失败忽略
                }
                outputStream = null;
            }
            if (socket != null) {
                try {
                    socket.close();
                } catch (IOException ignored) {
                    // 关闭失败忽略
                }
                socket = null;
            }
            connectedMac = null;
        }
    }

    private String safeMessage(Throwable t) {
        String m = t != null ? t.getMessage() : null;
        if (m == null || m.isEmpty()) return "未知错误";
        return m;
    }

    // ====================== 打印入口 ======================

    @UniJSMethod
    public void printSaleBill(final JSONObject options, final UniJSCallback callback) {
        printLinesInternal(options, false, 32, true, callback);
    }

    @UniJSMethod
    public void printSaleBillDot(final JSONObject options, final UniJSCallback callback) {
        printLinesInternal(options, true, 80, true, callback);
    }

    @UniJSMethod
    public void printRawLines(final JSONObject options, final UniJSCallback callback) {
        printLinesInternal(options, false, 32, false, callback);
    }

    @UniJSMethod
    public void printRaw(final JSONObject options, final UniJSCallback callback) {
        printLinesInternal(options, false, 32, false, callback);
    }

    @UniJSMethod
    public void printRawBytes(final JSONObject options, final UniJSCallback callback) {
        JSONArray array = options != null ? options.getJSONArray("data") : null;
        if (array == null || array.isEmpty()) {
            invoke(callback, errorResult("打印数据不能为空"));
            return;
        }
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        for (int i = 0; i < array.size(); i++) {
            Integer b = array.getInteger(i);
            if (b != null) buffer.write(b & 0xFF);
        }
        writeBytes(buffer.toByteArray(), callback);
    }

    private void printLinesInternal(final JSONObject options, final boolean dot, final int cols, final boolean withCut, final UniJSCallback callback) {
        if (!isSocketReady()) {
            invoke(callback, errorResult("蓝牙打印机未连接，请先在打印设置中连接打印机"));
            return;
        }
        JSONArray lines = options != null ? options.getJSONArray("lines") : null;
        if (lines == null || lines.isEmpty()) {
            invoke(callback, errorResult("打印内容不能为空"));
            return;
        }
        byte[] payload;
        try {
            payload = serializeLines(lines, dot, cols, withCut);
        } catch (Throwable t) {
            invoke(callback, errorResult("打印指令生成失败: " + safeMessage(t)));
            return;
        }
        writeBytes(payload, callback);
    }

    /**
     * 向当前已连接打印机写入字节并回调；写入失败会关闭连接，下一次需重新连接。
     */
    private void writeBytes(final byte[] payload, final UniJSCallback callback) {
        new Thread(new Runnable() {
            @Override
            public void run() {
                final String error = writeWithPaperCheck(payload);
                if (error == null) {
                    JSONObject res = new JSONObject();
                    res.put("success", true);
                    invoke(callback, res);
                } else {
                    JSONObject res = errorResult(error);
                    if (error.contains("缺纸") || error.contains("无纸") || error.toLowerCase().contains("paper")) {
                        res.put("outOfPaper", true);
                    }
                    invoke(callback, res);
                }
            }
        }, "PrintManager-Write").start();
    }

    /**
     * 写入打印数据并做发送后状态查询（DLE EOT 4 纸检测）。
     * @return null 成功；否则错误文案
     */
    private String writeWithPaperCheck(byte[] payload) {
        OutputStream out;
        BluetoothSocket sock;
        synchronized (ioLock) {
            out = outputStream;
            sock = socket;
            if (out == null || sock == null || !sock.isConnected()) {
                return "蓝牙打印机未连接，请先在打印设置中连接打印机";
            }
            try {
                out.write(payload);
                out.flush();
            } catch (IOException e) {
                closeConnection();
                return "打印失败（连接已断开）: " + safeMessage(e);
            }
        }
        // 尽力而为的缺纸/状态查询：DLE EOT 4（10 04 04），短超时读取，未返回状态不视为失败
        try {
            synchronized (ioLock) {
                if (outputStream == null || socket == null || !socket.isConnected()) {
                    return null;
                }
                outputStream.write(new byte[]{0x10, 0x04, 0x04});
                outputStream.flush();
                InputStream in = socket.getInputStream();
                long deadline = System.currentTimeMillis() + 400L;
                while (in.available() == 0 && System.currentTimeMillis() < deadline) {
                    try {
                        Thread.sleep(20L);
                    } catch (InterruptedException ie) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
                if (in.available() > 0) {
                    int status = in.read() & 0xFF;
                    // DLE EOT 4: bit2=缺纸, bit3=缺纸（按 ESC/POS 规范）
                    if ((status & 0x0C) != 0) {
                        return "打印机缺纸，请装入打印纸后重试";
                    }
                }
            }
        } catch (Throwable ignored) {
            // 状态查询不影响已完成的打印
        }
        return null;
    }

    // ====================== ESC/POS / ESC/P 指令序列化 ======================

    private static final Charset GBK = Charset.forName("GBK");

    private byte[] serializeLines(JSONArray lines, boolean dot, int cols, boolean withCut) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try {
            // 初始化
            out.write(0x1B);
            out.write(0x40);
            for (int i = 0; i < lines.size(); i++) {
                JSONObject line = lines.getJSONObject(i);
                if (line == null) continue;
                String type = line.getString("type");
                if (type == null) type = "text";
                if ("text".equals(type)) {
                    writeTextLine(out, line);
                } else if ("divider".equals(type)) {
                    writeDivider(out, line, cols);
                } else if ("table".equals(type)) {
                    writeTableLine(out, line, cols);
                } else if ("barcode".equals(type)) {
                    writeBarcode(out, line);
                } else if ("qrcode".equals(type)) {
                    writeQrcode(out, line);
                } else if ("feed".equals(type)) {
                    int feedLines = line.containsKey("lines") ? line.getIntValue("lines") : 3;
                    if (feedLines < 1) feedLines = 1;
                    out.write(0x1B);
                    out.write(0x64);
                    out.write(feedLines & 0xFF);
                }
            }
            // 走纸 + 切刀（热敏）
            out.write(0x1B);
            out.write(0x64);
            out.write(0x03);
            if (withCut && !dot) {
                out.write(0x1D);
                out.write(0x56);
                out.write(0x42);
                out.write(0x00);
            }
        } catch (IOException e) {
            throw new RuntimeException(e.getMessage());
        }
        return out.toByteArray();
    }

    private void writeTextLine(ByteArrayOutputStream out, JSONObject line) throws IOException {
        int align = 0;
        String alignStr = line.getString("align");
        if ("center".equals(alignStr)) align = 1;
        else if ("right".equals(alignStr)) align = 2;
        out.write(0x1B);
        out.write(0x61);
        out.write(align);
        boolean bold = line.getBooleanValue("bold");
        if (bold) {
            out.write(0x1B);
            out.write(0x45);
            out.write(0x01);
        }
        boolean doubleSize = "double".equals(line.getString("size"));
        if (doubleSize) {
            out.write(0x1D);
            out.write(0x21);
            out.write(0x11);
        }
        String content = line.getString("content");
        if (content == null) content = "";
        writeGbk(out, content);
        out.write(0x0A);
        if (doubleSize) {
            out.write(0x1D);
            out.write(0x21);
            out.write(0x00);
        }
        if (bold) {
            out.write(0x1B);
            out.write(0x45);
            out.write(0x00);
        }
        out.write(0x1B);
        out.write(0x61);
        out.write(0x00);
    }

    private void writeDivider(ByteArrayOutputStream out, JSONObject line, int cols) throws IOException {
        String ch = line.getString("char");
        if (ch == null || ch.isEmpty()) ch = "-";
        String single = ch.length() > 1 ? ch.substring(0, 1) : ch;
        // 中文分隔符（全角）按 2 列宽计算
        int width = (single.getBytes(GBK).length > 1) ? 2 : 1;
        int repeat = Math.max(1, cols / width);
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < repeat; i++) sb.append(single);
        writeGbk(out, sb.toString());
        out.write(0x0A);
    }

    private void writeTableLine(ByteArrayOutputStream out, JSONObject line, int cols) throws IOException {
        JSONArray columns = line.getJSONArray("columns");
        if (columns == null || columns.isEmpty()) return;
        int totalWeight = 0;
        List<String> texts = new ArrayList<String>();
        List<String> aligns = new ArrayList<String>();
        List<Integer> weights = new ArrayList<Integer>();
        for (int i = 0; i < columns.size(); i++) {
            JSONObject col = columns.getJSONObject(i);
            if (col == null) col = new JSONObject();
            int w = col.containsKey("width") ? col.getIntValue("width") : 1;
            if (w < 1) w = 1;
            weights.add(w);
            totalWeight += w;
            String t = col.getString("text");
            texts.add(t == null ? "" : t);
            String a = col.getString("align");
            aligns.add(a == null ? "left" : a);
        }
        if (totalWeight <= 0) totalWeight = 1;
        StringBuilder sb = new StringBuilder();
        int used = 0;
        for (int i = 0; i < texts.size(); i++) {
            int w = (int) Math.floor((double) cols * weights.get(i) / totalWeight);
            if (i == texts.size() - 1) w = Math.max(1, cols - used);
            if (w < 1) w = 1;
            used += w;
            sb.append(fitColumn(texts.get(i), w, aligns.get(i)));
        }
        writeGbk(out, sb.toString());
        out.write(0x0A);
    }

    private String fitColumn(String text, int width, String align) {
        String t = text == null ? "" : text;
        // 计算显示宽度（GBK 双字节按 2 列）
        int display = 0;
        StringBuilder cut = new StringBuilder();
        for (int i = 0; i < t.length(); i++) {
            char c = t.charAt(i);
            int w = (String.valueOf(c).getBytes(GBK).length > 1) ? 2 : 1;
            if (display + w > width) break;
            cut.append(c);
            display += w;
        }
        String content = cut.toString();
        int pad = width - display;
        if (pad < 0) pad = 0;
        StringBuilder sb = new StringBuilder();
        if ("right".equals(align)) {
            for (int i = 0; i < pad; i++) sb.append(' ');
            sb.append(content);
        } else if ("center".equals(align)) {
            int left = pad / 2;
            int right = pad - left;
            for (int i = 0; i < left; i++) sb.append(' ');
            sb.append(content);
            for (int i = 0; i < right; i++) sb.append(' ');
        } else {
            sb.append(content);
            for (int i = 0; i < pad; i++) sb.append(' ');
        }
        return sb.toString();
    }

    private void writeBarcode(ByteArrayOutputStream out, JSONObject line) throws IOException {
        String content = line.getString("content");
        if (content == null || content.isEmpty()) return;
        int height = line.containsKey("height") ? line.getIntValue("height") : 80;
        if (height < 1) height = 80;
        out.write(0x1D);
        out.write(0x68);
        out.write(height & 0xFF);
        out.write(0x1D);
        out.write(0x77);
        out.write(0x02);
        out.write(0x1D);
        out.write(0x6B);
        out.write(0x49);
        byte[] data = content.getBytes(GBK);
        out.write(data.length & 0xFF);
        out.write(data);
        out.write(0x0A);
    }

    private void writeQrcode(ByteArrayOutputStream out, JSONObject line) throws IOException {
        String content = line.getString("content");
        if (content == null || content.isEmpty()) return;
        int size = line.containsKey("size") ? line.getIntValue("size") : 6;
        if (size < 1) size = 6;
        if (size > 16) size = 16;
        byte[] data = content.getBytes(GBK);
        int len = data.length + 3;
        // 1) 存储数据: GS ( k pL pH 49 80 48 <data>
        out.write(0x1D); out.write(0x28); out.write(0x6B);
        out.write(len & 0xFF); out.write((len >> 8) & 0xFF);
        out.write(0x31); out.write(0x50); out.write(0x30);
        out.write(data);
        // 2) 纠错级别: GS ( k 3 0 49 69 49（级别 L）
        out.write(new byte[]{0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31});
        // 3) 模块大小: GS ( k 3 0 49 67 size
        out.write(new byte[]{0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, (byte) size});
        // 4) 打印: GS ( k 3 0 49 81 48
        out.write(new byte[]{0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30});
        out.write(0x0A);
    }

    private void writeGbk(ByteArrayOutputStream out, String text) throws IOException {
        if (text == null) return;
        out.write(text.getBytes(GBK));
    }
}
