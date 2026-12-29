import 'dart:convert';

/// WiFi 配网凭证模型
///
/// 对应 BLE GATT 特征 WRITE (4a500003) 发送的 JSON 数据。
/// 板端只接受一次普通 ATT 写入的完整 UTF-8 JSON（不分包）：
/// ```json
/// {"ssid": "MyHomeWiFi", "password": "mypassword123"}
/// ```
///
/// 字段约束（与 T33 调试 App 的 ProvisioningPayload 一致）：
/// - ssid：UTF-8 1～32 字节
/// - password：UTF-8 8～63 字节（不支持开放 Wi-Fi）
/// - ssid / password 不含控制字符
/// - 整包 UTF-8 字节数 ≤ 实际协商 MTU - 3
/// - WiFi 安全模式：WPA2-PSK，仅支持 2.4GHz
class ProvisionData {
  static const int minSsidBytes = 1;
  static const int maxSsidBytes = 32;
  static const int minPasswordBytes = 8;
  static const int maxPasswordBytes = 63;

  /// WiFi 名称（UTF-8 1～32 字节）
  final String ssid;

  /// WiFi 密码（UTF-8 8～63 字节）
  final String password;

  ProvisionData({required this.ssid, required this.password});

  /// 序列化为 JSON Map（仅 ssid / password 两个字段）
  Map<String, dynamic> toJson() => {
        'ssid': ssid,
        'password': password,
      };

  /// 编码为 JSON 字节数组，并校验长度与字符约束
  ///
  /// [mtu] 为当前 BLE 连接实际协商到的 ATT MTU（默认 23）。
  /// 不满足约束时抛出 [ArgumentError]，错误信息可直接展示给用户。
  List<int> toBytes({int mtu = 23}) {
    final ssidBytes = utf8.encode(ssid);
    final passwordBytes = utf8.encode(password);
    if (ssidBytes.length < minSsidBytes || ssidBytes.length > maxSsidBytes) {
      throw ArgumentError('SSID 必须为 $minSsidBytes～$maxSsidBytes 个 UTF-8 字节');
    }
    if (passwordBytes.length < minPasswordBytes ||
        passwordBytes.length > maxPasswordBytes) {
      throw ArgumentError('密码必须为 $minPasswordBytes～$maxPasswordBytes 个字节，暂不支持开放 Wi-Fi');
    }
    if (_hasControlChar(ssid) || _hasControlChar(password)) {
      throw ArgumentError('SSID 和密码不能包含控制字符');
    }
    final bytes = utf8.encode(json.encode(toJson()));
    final maxLen = mtu - 3;
    if (bytes.length > maxLen) {
      throw ArgumentError(
          'MTU 不足：凭据需 ${bytes.length} 字节，当前最多 $maxLen；请重新连接协商 MTU');
    }
    return bytes;
  }

  static bool _hasControlChar(String value) {
    for (final rune in value.runes) {
      if (rune < 0x20 || (rune >= 0x7f && rune <= 0x9f)) return true;
    }
    return false;
  }

  /// 配网完成确认 ACK 报文（写入 4a500003）:
  /// ```json
  /// {"action":"provisioning_complete_ack"}
  /// ```
  static List<int> acknowledgementBytes() =>
      utf8.encode('{"action":"provisioning_complete_ack"}');

  @override
  String toString() => 'ProvisionData(ssid: $ssid)';
}
