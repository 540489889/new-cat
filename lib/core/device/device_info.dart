import 'dart:convert';

/// 设备信息模型
///
/// 对应 BLE GATT 特征 READ (4a500001) 返回的 JSON 数据。
/// 设备固件返回格式示例：
/// ```json
/// {"sn": "WATRWX02EA6D33", "model": "T33", "fw_ver": "1.0.0", "device_type": "waterer"}
/// ```
///
/// 字段说明：
/// - [sn] — 设备序列号，全局唯一，格式 `WATR(?:WX|CR)[0-9A-F]{8}`
/// - [model] — 设备型号，如 `T33`
/// - [fwVer] — 固件版本号，语义化版本格式
/// - [deviceType] — 设备品类，如 `waterer`（饮水机）、`feeder`（喂食器）、`litterbox`（猫砂盆）
class DeviceInfo {
  /// T33 设备序列号格式
  static final RegExp snPattern = RegExp(r'^WATR(?:WX|CR)[0-9A-F]{8}$');

  /// 设备序列号，全局唯一标识
  final String sn;

  /// 设备型号（如 "T33"）
  final String model;

  /// 固件版本号（如 "1.0.0"）
  final String fwVer;

  /// 设备品类（如 "waterer" / "feeder" / "litterbox"）
  final String deviceType;

  DeviceInfo({
    required this.sn,
    required this.model,
    required this.fwVer,
    this.deviceType = '',
  });

  /// SN 是否符合 T33 协议规范
  bool get isValidSn => snPattern.hasMatch(sn);

  /// 品类枚举值（用于 /app/home/device/bind/sn 的 deviceType 字段）
  ///
  /// 1=喂食器、2=饮水机、3=猫砂盆；无法识别时返回 null，由调用方决定兜底策略。
  int? get bindDeviceType {
    switch (deviceType.toLowerCase()) {
      case 'feeder':
        return 1;
      case 'waterer':
        return 2;
      case 'litterbox':
        return 3;
      default:
        // 兼容旧固件的 model 字段
        switch (model.toLowerCase()) {
          case 'feeder':
            return 1;
          case 'waterer':
            return 2;
          case 'litterbox':
            return 3;
          default:
            return null;
        }
    }
  }

  /// 从 JSON Map 构造实例
  ///
  /// 字段缺失时默认为空字符串，避免解析崩溃。
  factory DeviceInfo.fromJson(Map<String, dynamic> json) {
    return DeviceInfo(
      sn: json['sn'] as String? ?? '',
      model: json['model'] as String? ?? '',
      fwVer: json['fw_ver'] as String? ?? '',
      deviceType: json['device_type'] as String? ?? '',
    );
  }

  /// 从 BLE 读取的原始字节数组构造实例
  ///
  /// 先将字节解码为 UTF-8 字符串，再解析 JSON。
  factory DeviceInfo.fromBytes(List<int> bytes) {
    final jsonStr = utf8.decode(bytes);
    return DeviceInfo.fromJson(json.decode(jsonStr) as Map<String, dynamic>);
  }

  /// 序列化为 JSON Map
  Map<String, dynamic> toJson() => {
        'sn': sn,
        'model': model,
        'fw_ver': fwVer,
        if (deviceType.isNotEmpty) 'device_type': deviceType,
      };

  @override
  String toString() =>
      'DeviceInfo(sn: $sn, model: $model, fw: $fwVer, deviceType: $deviceType)';
}
