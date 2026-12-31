import 'dart:convert';

/// 家庭设备模型
///
/// 对应后端 `/app/home/device/list` 与 `/app/home/device/detail/{id}` 响应中的设备项。
/// 产品信息（deviceTitle/deviceType/deviceImglogo/deviceModel）实时来自 app_device，
/// IoT 实时状态来自 pet-iot 平台；详情接口新增 online/battery/circulationWaterLevel/
/// firmwareVersion/lastOnlineAt 为主字段，iot* 为兼容字段。
class HomeDevice {
  final int id;
  final int homeId;
  final int deviceId;
  final String? sn;
  final String? deviceTitle;
  final String? deviceType;
  final String? deviceImglogo;
  final String? deviceModel;
  final String? alias;
  final String? room;
  final int? orderId;
  final int status;
  final int boundBy;
  final String? bindTime;
  final String? updateTime;
  final String? deviceSpecs;
  final double? devicePrice;

  // 详情接口新增 IoT 主字段（3.2）
  final bool? online;
  final int? battery;
  final int? circulationWaterLevel;
  final String? firmwareVersion;
  final String? lastOnlineAt;
  final bool? iotDisabled;

  // IoT 兼容字段（列表已自动合并）
  final bool? iotOnline;
  final String? iotStatus;
  final String? iotFirmwareVer;
  final String? iotLastOnline;
  final String? iotDeviceType;

  HomeDevice({
    required this.id,
    required this.homeId,
    required this.deviceId,
    this.sn,
    this.deviceTitle,
    this.deviceType,
    this.deviceImglogo,
    this.deviceModel,
    this.alias,
    this.room,
    this.orderId,
    this.status = 1,
    this.boundBy = 0,
    this.bindTime,
    this.updateTime,
    this.deviceSpecs,
    this.devicePrice,
    this.online,
    this.battery,
    this.circulationWaterLevel,
    this.firmwareVersion,
    this.lastOnlineAt,
    this.iotDisabled,
    this.iotOnline,
    this.iotStatus,
    this.iotFirmwareVer,
    this.iotLastOnline,
    this.iotDeviceType,
  });

  /// 显示名称：别名 > 产品标题 > 默认
  String get displayName => alias?.isNotEmpty == true
      ? alias!
      : (deviceTitle?.isNotEmpty == true ? deviceTitle! : '未知设备');

  /// 是否在线：优先详情主字段 online，回退兼容字段 iotOnline
  bool get isOnline => online ?? (iotOnline == true);

  /// 固件版本：优先 firmwareVersion，回退 iotFirmwareVer
  String? get fwVersion => firmwareVersion ?? iotFirmwareVer;

  /// 最近在线时间：优先 lastOnlineAt，回退 iotLastOnline
  String? get lastOnline => lastOnlineAt ?? iotLastOnline;

  /// 是否已绑定 SN（即是否为 IoT 硬件设备）
  bool get hasSn => sn?.isNotEmpty == true;

  factory HomeDevice.fromJson(Map<String, dynamic> json) {
    return HomeDevice(
      id: _asInt(json['id']) ?? 0,
      homeId: _asInt(json['homeId']) ?? _asInt(json['home_id']) ?? 0,
      deviceId: _asInt(json['deviceId']) ?? _asInt(json['device_id']) ?? 0,
      sn: json['sn'] as String?,
      deviceTitle:
          json['deviceTitle'] as String? ?? json['device_title'] as String?,
      deviceType:
          json['deviceType'] as String? ?? json['device_type'] as String?,
      deviceImglogo:
          json['deviceImglogo'] as String? ?? json['device_imglogo'] as String?,
      deviceModel:
          json['deviceModel'] as String? ?? json['device_model'] as String?,
      alias: json['alias'] as String?,
      room: json['room'] as String?,
      orderId: _asInt(json['orderId']),
      status: _asInt(json['status']) ?? 1,
      boundBy: _asInt(json['boundBy']) ?? _asInt(json['bound_by']) ?? 0,
      bindTime:
          json['bindTime'] as String? ?? json['bind_time'] as String?,
      updateTime:
          json['updateTime'] as String? ?? json['update_time'] as String?,
      deviceSpecs: _asSpecsText(json['deviceSpecs']),
      devicePrice: _asDouble(json['devicePrice']),
      online: _asBool(json['online']),
      battery: _asInt(json['battery']),
      circulationWaterLevel: _asInt(json['circulationWaterLevel']),
      firmwareVersion: json['firmwareVersion'] as String?,
      lastOnlineAt: json['lastOnlineAt'] as String?,
      iotDisabled: _asBool(json['iotDisabled']),
      iotOnline: _asBool(json['iotOnline']),
      iotStatus: json['iotStatus'] as String?,
      iotFirmwareVer: json['iotFirmwareVer'] as String?,
      iotLastOnline: json['iotLastOnline'] as String?,
      iotDeviceType: json['iotDeviceType'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'homeId': homeId,
        'deviceId': deviceId,
        'sn': sn,
        'deviceTitle': deviceTitle,
        'deviceType': deviceType,
        'deviceImglogo': deviceImglogo,
        'deviceModel': deviceModel,
        'alias': alias,
        'room': room,
        'orderId': orderId,
        'status': status,
        'boundBy': boundBy,
        'online': online,
        'battery': battery,
        'circulationWaterLevel': circulationWaterLevel,
        'firmwareVersion': firmwareVersion,
        'lastOnlineAt': lastOnlineAt,
        'iotDisabled': iotDisabled,
        'iotOnline': iotOnline,
        'iotStatus': iotStatus,
        'iotFirmwareVer': iotFirmwareVer,
        'iotLastOnline': iotLastOnline,
        'iotDeviceType': iotDeviceType,
      };

  @override
  String toString() =>
      'HomeDevice(id: $id, name: $displayName, sn: $sn, online: $isOnline)';
}

/// 后端部分数值字段可能以字符串返回（如 "86" / ""），统一安全解析，避免 cast 崩溃
num? _asNum(dynamic v) {
  if (v == null) return null;
  if (v is num) return v;
  if (v is String) return num.tryParse(v.trim());
  return null;
}

int? _asInt(dynamic v) => _asNum(v)?.toInt();

double? _asDouble(dynamic v) => _asNum(v)?.toDouble();

bool? _asBool(dynamic v) {
  if (v == null) return null;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  return null;
}

/// 规格字段可能是字符串、JSON 对象字符串或 Map：统一转为可读文案，
/// 避免设备信息弹窗直接显示 `{...}` 原始对象。
String? _asSpecsText(dynamic v) {
  if (v == null) return null;
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return null;
    // 形如 '{"a":"b"}' / '[1,2]' 的 JSON 字符串，尝试解析后格式化
    if ((s.startsWith('{') && s.endsWith('}')) ||
        (s.startsWith('[') && s.endsWith(']'))) {
      try {
        return _formatSpecs(jsonDecode(s));
      } catch (_) {
        return s;
      }
    }
    return s;
  }
  return _formatSpecs(v);
}

String _formatSpecs(dynamic v) {
  if (v == null) return '';
  if (v is Map) {
    return v.entries
        .map((e) => '${e.key}: ${_scalar(e.value)}')
        .join(' · ');
  }
  if (v is List) {
    return v.map((e) => _scalar(e)).join(' · ');
  }
  return _scalar(v);
}

String _scalar(dynamic v) {
  if (v == null) return '-';
  if (v is Map) return jsonEncode(v);
  if (v is List) return v.map((e) => _scalar(e)).join(' · ');
  return v.toString();
}
