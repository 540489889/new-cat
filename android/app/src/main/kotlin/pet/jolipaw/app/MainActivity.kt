package pet.jolipaw.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.WifiManager
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val WECHAT_CHANNEL = "com.flttercat/wechat"
    private val WIFI_CHANNEL = "com.flttercat/wifi"

    companion object {
        /// WXEntryActivity 收到授权 code 后暂存，MainActivity 恢复时抛给 Flutter
        var pendingWechatCode: String? = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WECHAT_CHANNEL)
            .setMethodCallHandler { call, result ->
                result.notImplemented()
            }
        // 设备配网原生 WiFi 扫描（对齐 T33 调试 App 的 2.4GHz 过滤与排序）
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIFI_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanWifi" -> scanWifi(result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        val code = pendingWechatCode
        if (!code.isNullOrEmpty()) {
            pendingWechatCode = null
            Log.d("MainActivity", "onResume sending wechat code=$code")
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, WECHAT_CHANNEL)
                    .invokeMethod("onWechatAuthCode", code)
            }
        }
    }

    /**
     * 扫描周围 2.4GHz WiFi 网络（T33 设备仅支持 2.4GHz / WPA2-PSK）
     *
     * 过滤规则（对齐 selectPhoneWifiNetworks）：
     * - 仅保留 frequency ∈ [2400, 2500] 且 SSID 非空的 2.4GHz 网络
     * - 同名 SSID 只保留信号最强（RSSI 最大）的一条
     * - 排序：当前连接 WiFi 优先 → RSSI 降序 → SSID 升序
     *
     * 返回字段：[{ssid, rssi, capabilities, frequency, current}]
     */
    private fun scanWifi(result: MethodChannel.Result) {
        val wifiManager =
            applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager

        if (wifiManager == null || !wifiManager.isWifiEnabled) {
            result.error("WIFI_OFF", "WiFi 未开启", null)
            return
        }

        // 当前连接的 SSID（用于优先置顶），权限不足时返回 null
        val currentSsid: String? = try {
            @Suppress("DEPRECATION")
            wifiManager.connectionInfo?.ssid?.trim('"')?.takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            null
        }

        fun buildList(): List<Map<String, Any>> {
            val bestBySsid = HashMap<String, android.net.wifi.ScanResult>()
            @Suppress("DEPRECATION")
            for (scan in wifiManager.scanResults) {
                val ssid = scan.SSID?.trim('"') ?: continue
                if (ssid.isEmpty() || scan.frequency !in 2400..2500) continue
                val prev = bestBySsid[ssid]
                if (prev == null || scan.level > prev.level) {
                    bestBySsid[ssid] = scan
                }
            }
            return bestBySsid.values
                .sortedWith(
                    compareByDescending<android.net.wifi.ScanResult> { it.SSID?.trim('"') == currentSsid }
                        .thenByDescending { it.level }
                        .thenBy { it.SSID?.trim('"') ?: "" }
                )
                .map { scan ->
                    mapOf(
                        "ssid" to (scan.SSID?.trim('"') ?: ""),
                        "rssi" to scan.level,
                        "capabilities" to (scan.capabilities ?: ""),
                        "frequency" to scan.frequency,
                        "current" to (scan.SSID?.trim('"') == currentSsid)
                    )
                }
        }

        fun register(receiver: BroadcastReceiver) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(
                    receiver,
                    IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION),
                    Context.RECEIVER_EXPORTED
                )
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                registerReceiver(receiver, IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION))
            }
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                try {
                    unregisterReceiver(this)
                } catch (_: Exception) {
                    // 忽略重复注销
                }
                try {
                    result.success(buildList())
                } catch (e: Exception) {
                    result.error("SCAN_ERROR", e.message, null)
                }
            }
        }

        register(receiver)

        @Suppress("DEPRECATION")
        val started = wifiManager.startScan()
        if (!started) {
            try {
                unregisterReceiver(receiver)
            } catch (_: Exception) {
                // 忽略注销异常
            }
            try {
                result.success(buildList())
            } catch (e: Exception) {
                result.error("SCAN_ERROR", e.message, null)
            }
        }
    }
}
