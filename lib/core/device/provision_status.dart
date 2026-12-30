import 'dart:convert';

/// 配网状态枚举
///
/// 对应设备通过 BLE Notify (4a500004) 推送的 `status` 字段值。
/// T33 协议状态流转：
/// - `idle` → `prov_received` → `wifi_saved` → `wifi_connected` → `provisioning_complete`
/// - 失败：`wifi_failed`（reason 可能为 busy / auth_error 等）
enum ProvisionStatusType {
  idle,                 /// 设备就绪，等待填写 2.4GHz WiFi（"idle"）
  provReceived,         /// 设备已收到凭证，正在连接 WiFi（"prov_received"）
  wifiSaved,            /// WiFi 配置已保存（"wifi_saved"）
  wifiConnected,        /// WiFi 已连接（"wifi_connected"）
  provisioningComplete, /// WiFi 与云端均已完成，可回写 ACK（"provisioning_complete"）
  wifiFailed,           /// WiFi 连接失败（"wifi_failed"）
  invalidData,          /// 写入的数据无效，JSON 解析失败或缺少必填字段（"invalid_data"）
  unconfirmed,          /// 本地构造：等待结果超时，配网结果未确认
  unknown,              /// 未知状态
}

/// 配网状态通知模型
///
/// 对应 BLE GATT 特征 NOTIFY (4a500004) 推送的 JSON 数据。
///
/// 通知格式示例：
/// ```json
/// {"status": "wifi_connected", "sn": "WATRWX02EA6D33", "ip": "192.168.1.100", "saved": true}
/// {"status": "provisioning_complete", "sn": "WATRWX02EA6D33", "ip": "192.168.1.100"}
/// {"status": "wifi_saved", "sn": "WATRWX02EA6D33", "saved": true}
/// {"status": "wifi_failed", "sn": "WATRWX02EA6D33", "reason": "auth_error"}
/// ```
class ProvisionStatus {
  /// 状态类型
  final ProvisionStatusType type;

  /// 设备序列号
  final String sn;

  /// WiFi 是否已连接
  final bool wifiConnected;

  /// 设备 IP 地址（连接成功时有值）
  final String ip;

  /// 失败原因（仅 wifi_failed 时有值）
  final String? reason;

  /// 配置是否已保存（wifi_saved / wifi_connected 可能携带）
  final bool saved;

  ProvisionStatus({
    required this.type,
    required this.sn,
    required this.wifiConnected,
    required this.ip,
    this.reason,
    this.saved = false,
  });

  /// 是否收到有效的配网完成结果（可用于触发绑定）
  bool get hasResult =>
      type == ProvisionStatusType.wifiConnected ||
      type == ProvisionStatusType.provisioningComplete;

  /// 从 JSON Map 构造实例
  factory ProvisionStatus.fromJson(Map<String, dynamic> json) {
    final statusStr = json['status'] as String? ?? '';
    final type = _parseStatusType(statusStr);
    return ProvisionStatus(
      type: type,
      sn: json['sn'] as String? ?? '',
      wifiConnected: json['wifi_connected'] as bool? ??
          (type == ProvisionStatusType.wifiConnected ||
              type == ProvisionStatusType.provisioningComplete),
      ip: json['ip'] as String? ?? '0.0.0.0',
      reason: json['reason'] as String?,
      saved: json['saved'] as bool? ?? false,
    );
  }

  /// 从 BLE Notify 的原始字节数组构造实例
  factory ProvisionStatus.fromBytes(List<int> bytes) {
    final jsonStr = utf8.decode(bytes);
    return ProvisionStatus.fromJson(json.decode(jsonStr) as Map<String, dynamic>);
  }

  /// 校验是否为有效的 IPv4 地址（排除 0.0.0.0）
  static bool isValidIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return false;
    }
    return ip != '0.0.0.0';
  }

  /// 将设备推送的 status 字符串解析为枚举类型
  static ProvisionStatusType _parseStatusType(String status) {
    switch (status) {
      case 'idle':
        return ProvisionStatusType.idle;
      case 'prov_received':
        return ProvisionStatusType.provReceived;
      case 'wifi_saved':
        return ProvisionStatusType.wifiSaved;
      case 'wifi_connected':
        return ProvisionStatusType.wifiConnected;
      case 'provisioning_complete':
        return ProvisionStatusType.provisioningComplete;
      case 'wifi_failed':
        return ProvisionStatusType.wifiFailed;
      case 'invalid_data':
        return ProvisionStatusType.invalidData;
      default:
        return ProvisionStatusType.unknown;
    }
  }

  /// 获取结构化的失败说明（简短标题 + 可能原因 + 排查建议），供结果页排版。
  ProvisionFailure get failure {
    switch (reason) {
      case 'busy':
        return const ProvisionFailure(
          title: '设备正忙',
          causes: ['设备正在处理上一轮配网，尚未完成'],
          tips: ['稍候片刻，等待设备完成当前配网后再重试'],
        );
      case 'timeout':
        return const ProvisionFailure(
          title: 'WiFi 连接超时',
          causes: [
            '选择了 5GHz 网络，设备仅支持 2.4GHz',
            'WiFi 信号较弱，设备无法稳定连接',
            '路由器开启了 MAC 地址过滤或 AP 隔离',
          ],
          tips: [
            '使用 2.4GHz 网络（名称通常不带「5G」）',
            '将设备靠近路由器后重试',
            '检查路由器是否开启 AP 隔离',
          ],
        );
      case 'auth_error':
        return const ProvisionFailure(
          title: 'WiFi 密码错误',
          causes: [
            '输入的 WiFi 密码不正确',
            'WiFi 使用 WPA3 加密，设备仅支持 WPA2',
            '路由器设置了企业级认证（802.1X）',
          ],
          tips: [
            '仔细核对密码，注意区分大小写',
            '在手机 WiFi 设置中查看加密类型',
            '确保路由器使用 WPA2-PSK 加密',
          ],
        );
      case 'not_found':
        return const ProvisionFailure(
          title: '未找到 WiFi 网络',
          causes: [
            'WiFi 名称（SSID）输入有误',
            '设备距离路由器太远，搜索不到信号',
            'WiFi 已关闭或路由器未通电',
          ],
          tips: [
            '点击扫描图标选择正确的 WiFi',
            '确认路由器工作正常',
            '将设备靠近路由器后重试',
          ],
        );
      case 'dhcp_failed':
        return const ProvisionFailure(
          title: '无法获取 IP 地址',
          causes: [
            '路由器 DHCP 服务未开启',
            'IP 地址池已耗尽',
            '路由器设置了静态 IP 分配',
          ],
          tips: ['重启路由器后重试', '检查路由器 DHCP 设置', '尝试连接其他 WiFi'],
        );
      case 'dns_error':
        return const ProvisionFailure(
          title: 'DNS 解析失败',
          causes: ['路由器 DNS 设置错误', '网络服务商 DNS 异常'],
          tips: ['重启路由器', '在路由器中设置 DNS 为 8.8.8.8'],
        );
      case 'internet_unreachable':
        return const ProvisionFailure(
          title: '无法访问互联网',
          causes: [
            'WiFi 网络没有公网访问权限',
            '路由器未连接外网',
            '网络被防火墙拦截',
          ],
          tips: [
            '检查路由器是否正常上网',
            '用手机连接同一 WiFi 测试',
            '确认是否需要认证登录（如校园网）',
          ],
        );
      default:
        if (type == ProvisionStatusType.unconfirmed) {
          return ProvisionFailure(
            title: '配网结果未确认',
            causes: [reason ?? '设备在限定时间内未返回配网完成确认'],
            tips: [
              '检查设备指示灯是否停止闪烁',
              '确认设备已联网后，可重新配网',
            ],
          );
        }
        return const ProvisionFailure(
          title: '配网失败',
          causes: [
            'WiFi 名称或密码错误',
            '设备仅支持 2.4GHz 网络',
            '路由器设置了访问限制',
          ],
          tips: [
            '检查 WiFi 信息是否正确',
            '使用 2.4GHz 网络重试',
            '重启设备后重新配网',
          ],
        );
    }
  }

  @override
  String toString() =>
      'ProvisionStatus(type: $type, sn: $sn, wifi: $wifiConnected, ip: $ip, reason: $reason)';
}

/// 结构化的配网失败说明，供结果页分块排版。
class ProvisionFailure {
  const ProvisionFailure({
    required this.title,
    this.causes = const [],
    this.tips = const [],
  });

  /// 简短失败标题（如「WiFi 密码错误」）
  final String title;

  /// 可能原因列表
  final List<String> causes;

  /// 排查建议列表
  final List<String> tips;
}
