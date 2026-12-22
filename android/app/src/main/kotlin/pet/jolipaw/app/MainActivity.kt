package pet.jolipaw.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.wifi.WifiManager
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
        // 设备配网原生 WiFi 扫描（迁移自参考项目 f-cat）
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
     * 扫描周围 WiFi 网络（配网时选择 2.4GHz WiFi）
     *
     * 通过 WifiManager.startScan() 触发扫描，监听 SCAN_RESULTS_AVAILABLE_ACTION 广播后
     * 返回按信号强度降序、按 SSID 去重的列表：[{ssid, rssi, capabilities}]。
     */
    private fun scanWifi(result: MethodChannel.Result) {
        val wifiManager =
            applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager

        if (wifiManager == null || !wifiManager.isWifiEnabled) {
            result.error("WIFI_OFF", "WiFi 未开启", null)
            return
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                unregisterReceiver(this)
                try {
                    val list = wifiManager.scanResults.mapNotNull { r ->
                        val ssid = r.SSID?.trim('"') ?: return@mapNotNull null
                        if (ssid.isEmpty()) return@mapNotNull null
                        mapOf(
                            "ssid" to ssid,
                            "rssi" to r.level,
                            "capabilities" to (r.capabilities ?: "")
                        )
                    }
                        .sortedByDescending { it["rssi"] as Int }
                        .distinctBy { it["ssid"] }
                    result.success(list)
                } catch (e: Exception) {
                    result.error("SCAN_ERROR", e.message, null)
                }
            }
        }

        registerReceiver(receiver, IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION))

        @Suppress("DEPRECATION")
        val started = wifiManager.startScan()
        if (!started) {
            unregisterReceiver(receiver)
            try {
                val list = wifiManager.scanResults.mapNotNull { r ->
                    val ssid = r.SSID?.trim('"') ?: return@mapNotNull null
                    if (ssid.isEmpty()) return@mapNotNull null
                    mapOf(
                        "ssid" to ssid,
                        "rssi" to r.level,
                        "capabilities" to (r.capabilities ?: "")
                    )
                }
                    .sortedByDescending { it["rssi"] as Int }
                    .distinctBy { it["ssid"] }
                result.success(list)
            } catch (e: Exception) {
                result.error("SCAN_ERROR", e.message, null)
            }
        }
    }
}
