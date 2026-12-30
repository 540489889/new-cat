import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'home_device.dart';
import '../home/home_timeline_api.dart';
import '../http/api_client.dart';

/// 家庭设备 API 服务
///
/// 对接后端 `/app/home/device/**` 系列接口（对齐《JoliPaw 家庭设备接口前端对接文档》）。
/// 网关对外统一带 `/app` 前缀，转发到 jolipaw-app 时去掉 `/app`，
/// 因此服务内文档写的 `/home/device/...` 在前端一律为 `/app/home/device/...`。
/// 所有请求通过 ApiClient 统一转发，自动携带 Authorization 头并在 Token 过期时自动刷新。
class DeviceService {
  static final ApiClient _api = ApiClient.instance;

  // ==================== 设备管理 ====================

  /// 1. 获取家庭设备列表（含 IoT 在线状态）
  static Future<DeviceListResult> getDeviceList({
    required int homeId,
  }) async {
    final res = await _api.get(
      '/app/home/device/list',
      queryParams: {'homeId': homeId},
    );
    if (res.isSuccess) {
      final list = res.asList;
      final devices = list
          .map((e) => HomeDevice.fromJson(e as Map<String, dynamic>))
          .toList();
      return DeviceListResult.ok(devices, res.message);
    }
    return DeviceListResult.fail(res.message);
  }

  /// 2. 设备详情（绑定信息 + 产品信息 + IoT 实时状态/读数）
  static Future<DeviceResult> getDeviceDetail({
    required int id,
  }) async {
    final res = await _api.get('/app/home/device/detail/$id');
    if (res.isSuccess && res.isMap) {
      return DeviceResult.ok(HomeDevice.fromJson(res.asMap));
    }
    return DeviceResult.fail(res.message);
  }

  /// 修改设备信息（别名/房间）
  static Future<ApiResult> updateDevice({
    required int id,
    String? alias,
    String? room,
  }) async {
    final body = <String, dynamic>{'id': id};
    if (alias != null) body['alias'] = alias;
    if (room != null) body['room'] = room;
    final res = await _api.put('/app/home/device/update', body: body);
    if (res.isSuccess) return ApiResult.ok(res.message);
    return ApiResult.fail(res.message);
  }

  /// 解绑设备
  static Future<ApiResult> unbindDevice({
    required int id,
  }) async {
    final res = await _api.delete('/app/home/device/unbind/$id');
    if (res.isSuccess) return ApiResult.ok(res.message);
    return ApiResult.fail(res.message);
  }

  // ==================== 设备绑定 ====================

  /// 通过 SN 绑定设备
  static Future<ApiResult> bindBySn({
    required int homeId,
    required String sn,
    String? alias,
    String? room,
    String? macAddress,
    int? deviceType,
    String? firmwareVersion,
  }) async {
    final body = <String, dynamic>{
      'homeId': homeId,
      'sn': sn,
    };
    if (alias != null) body['alias'] = alias;
    if (room != null) body['room'] = room;
    if (macAddress != null) body['macAddress'] = macAddress;
    if (deviceType != null) body['deviceType'] = deviceType;
    if (firmwareVersion != null) body['firmwareVersion'] = firmwareVersion;
    final res = await _api.post('/app/home/device/bind/sn', body: body);
    if (res.isSuccess) return ApiResult.ok(res.message);
    return ApiResult.fail(res.message);
  }

  // ==================== IoT 遥测 / 播放 / 语音 / 配置 / 控制 ====================

  /// 3. 最新遥测数据：`GET /app/home/device/telemetry/{id}`
  ///
  /// 返回 iot 原始 payload（key 为下划线风格，如 `circulation_water_level`、
  /// `ntc_temp_x10`、`mode`），无采样时间戳；暂无读数时返回空 Map。
  static Future<TelemetryResult> getTelemetry({
    required int id,
  }) async {
    final res = await _api.get('/app/home/device/telemetry/$id');
    if (res.isSuccess && res.isMap) {
      return TelemetryResult.ok(Map<String, dynamic>.from(res.asMap));
    }
    return TelemetryResult.fail(res.message);
  }

  /// 4. 摄像头播放地址：`GET /app/home/device/stream/{id}`
  ///
  /// 取址不启动推流；`hlsUrl` / `webrtcUrl` 二选一，`expiresAt` 为 Unix 秒。
  static Future<StreamResult> getStream({
    required int id,
  }) async {
    final res = await _api.get('/app/home/device/stream/$id');
    if (res.isSuccess && res.isMap) {
      final m = res.asMap;
      return StreamResult.ok(
        hlsUrl: m['hlsUrl'] as String? ?? '',
        webrtcUrl: m['webrtcUrl'] as String? ?? '',
        expiresAt: _asInt(m['expiresAt']),
      );
    }
    return StreamResult.fail(res.message);
  }

  /// 5. 语音对话票据：`GET /app/home/device/iot/voice/{homeDeviceId}`
  ///
  /// `wsUrl` / `webrtcUrl` 二选一直接接入，无需先观看直播。
  static Future<VoiceResult> getVoice({
    required int homeDeviceId,
  }) async {
    final res = await _api.get('/app/home/device/iot/voice/$homeDeviceId');
    if (res.isSuccess && res.isMap) {
      final m = res.asMap;
      return VoiceResult.ok(
        wsUrl: m['wsUrl'] as String? ?? '',
        webrtcUrl: m['webrtcUrl'] as String? ?? '',
        expiresAt: _asInt(m['expiresAt']),
      );
    }
    return VoiceResult.fail(res.message);
  }

  /// 6. 读取设备配置：`GET /app/home/device/iot/config/{homeDeviceId}`
  ///
  /// 返回最后一次经设备确认的云端设置，离线可读；未设置字段省略，首次可能为 `{}`。
  static Future<ConfigResult> getConfig({
    required int homeDeviceId,
  }) async {
    final res = await _api.get('/app/home/device/iot/config/$homeDeviceId');
    if (res.isSuccess && res.isMap) {
      return ConfigResult.ok(Map<String, dynamic>.from(res.asMap));
    }
    return ConfigResult.fail(res.message);
  }

  /// 7. 修改一项设备配置：`PATCH /app/home/device/iot/config/{homeDeviceId}`
  ///
  /// 每次只能提交一个字段（`auto_drain`/`camera`/`heat`/`uv`/`mode`/
  /// `power_save`/`tds_threshold`），等待设备确认；失败后先核对设备状态，勿盲目重试。
  /// 未确认成功前不乐观更新配置缓存。
  static Future<ConfigResult> patchConfig({
    required int homeDeviceId,
    required String key,
    required dynamic value,
  }) async {
    if (value == null) return ConfigResult.fail('配置内容不能为空');
    final res = await _api.patch(
      '/app/home/device/iot/config/$homeDeviceId',
      body: {key: value},
    );
    if (res.isSuccess && res.isMap) {
      return ConfigResult.ok(Map<String, dynamic>.from(res.asMap));
    }
    return ConfigResult.fail(res.message);
  }

  /// 8. 发送设备控制指令：`POST /app/home/device/iot/control/by-id/{homeDeviceId}`
  ///
  /// 标准命令仅 5 个：`set_ircut`、`query_data`、`clear_alarm`、`clear_drink`、
  /// `start_provisioning`。不要只看 `success`，应按 [CommandResult.status] 区分提示。
  static Future<CommandResult> sendCommand({
    required int homeDeviceId,
    required String command,
    Map<String, dynamic>? params,
  }) async {
    final body = <String, dynamic>{'command': command};
    if (params != null) body['params'] = params;
    final res = await _api.post(
      '/app/home/device/iot/control/by-id/$homeDeviceId',
      body: body,
    );
    if (!res.isSuccess || !res.isMap) {
      return CommandResult.fail(res.message);
    }
    return CommandResult.fromJson(res.asMap);
  }

  /// 9. 轮询在线状态、电量和水余量：`GET /app/home/device/onlineStatus`
  ///
  /// 无参，一次返回当前成员家庭全部设备的精简字段，适合 30~60 秒定时轮询。
  static Future<OnlineStatusResult> getOnlineStatus() async {
    final res = await _api.get('/app/home/device/onlineStatus');
    if (res.isSuccess) {
      final items = (res.asList)
          .map((e) => DeviceOnlineStatus.fromJson(e as Map<String, dynamic>))
          .toList();
      return OnlineStatusResult.ok(items);
    }
    return OnlineStatusResult.fail(res.message);
  }

  /// 10. 设备事件记录（近7天 / 近一个月）：`GET /app/home/device/events/{id}`
  ///
  /// 路径参数 `id` 为绑定记录 ID；`range` 支持 `7d`（默认）/ `30d`。
  /// 返回字段与首页时间线一致，直接复用 [HomeTimelinePage] 解析；
  /// 无事件或转调 iot 失败时返回空页（rows=[]、total=0），不是错误。
  static Future<HomeTimelinePage?> getDeviceEvents({
    required int id,
    String range = '7d',
    String? eventType,
    int pageNum = 1,
    int pageSize = 20,
  }) async {
    final params = <String, dynamic>{
      'range': range,
      'pageNum': pageNum,
      'pageSize': pageSize,
      if (eventType != null && eventType.isNotEmpty) 'eventType': eventType,
    };
    final res = await _api.get(
      '/app/home/device/events/$id',
      queryParams: params,
    );
    debugPrint(
      '[DeviceService] 3.10 events params=$params '
      'success=${res.isSuccess} code=${res.code} msg=${res.message} '
      'raw=${jsonEncode(res.data)}',
    );
    if (!res.isSuccess) return null;
    return HomeTimelinePage.fromJson(res.data);
  }

  /// 根据设备类型获取推荐操作按钮（自参考项目 HomeState 迁入）
  static DeviceActions getActionsForType(String? deviceType) {
    switch (deviceType) {
      case 'waterer':
        return DeviceActions(
          actionLabel: '换水',
          actionCommand: 'dispense',
          actionParams: {'amount': '100'},
          iconLabel: '饮水',
        );
      case 'feeder':
        return DeviceActions(
          actionLabel: '投食',
          actionCommand: 'feed',
          actionParams: {'amount': '50'},
          iconLabel: '喂食',
        );
      case 'litter':
        return DeviceActions(
          actionLabel: '清理',
          actionCommand: 'clean',
          actionParams: null,
          iconLabel: '清洁',
        );
      default:
        return DeviceActions(
          actionLabel: '控制',
          actionCommand: 'control',
          actionParams: null,
          iconLabel: '控制',
        );
    }
  }
}

/// 设备操作按钮定义
class DeviceActions {
  final String actionLabel;
  final String actionCommand;
  final Map<String, dynamic>? actionParams;
  final String iconLabel;

  DeviceActions({
    required this.actionLabel,
    required this.actionCommand,
    this.actionParams,
    required this.iconLabel,
  });
}

// ==================== 结果封装 ====================

/// 通用 API 结果
class ApiResult {
  final bool isSuccess;
  final String message;
  ApiResult._({required this.isSuccess, required this.message});
  factory ApiResult.ok([String? msg]) =>
      ApiResult._(isSuccess: true, message: msg ?? '操作成功');
  factory ApiResult.fail(String msg) =>
      ApiResult._(isSuccess: false, message: msg);
}

/// 设备列表结果
class DeviceListResult {
  final bool isSuccess;
  final String message;
  final List<HomeDevice> devices;
  DeviceListResult._({
    required this.isSuccess,
    required this.message,
    this.devices = const [],
  });
  factory DeviceListResult.ok(List<HomeDevice> devices, [String? msg]) =>
      DeviceListResult._(
          isSuccess: true, message: msg ?? '成功', devices: devices);
  factory DeviceListResult.fail(String msg) =>
      DeviceListResult._(isSuccess: false, message: msg);
}

/// 单个设备结果
class DeviceResult {
  final bool isSuccess;
  final String message;
  final HomeDevice? device;
  DeviceResult._({required this.isSuccess, required this.message, this.device});
  factory DeviceResult.ok(HomeDevice device) =>
      DeviceResult._(isSuccess: true, message: '成功', device: device);
  factory DeviceResult.fail(String msg) =>
      DeviceResult._(isSuccess: false, message: msg);
}

/// 遥测 payload 结果（key 为 iot 原始下划线字段名）
class TelemetryResult {
  final bool isSuccess;
  final String message;
  final Map<String, dynamic> payload;
  TelemetryResult._({
    required this.isSuccess,
    required this.message,
    this.payload = const {},
  });
  factory TelemetryResult.ok(Map<String, dynamic> payload, [String? msg]) =>
      TelemetryResult._(
          isSuccess: true, message: msg ?? '成功', payload: payload);
  factory TelemetryResult.fail(String msg) =>
      TelemetryResult._(isSuccess: false, message: msg);
}

/// 摄像头播放地址结果
class StreamResult {
  final bool isSuccess;
  final String message;
  final String hlsUrl;
  final String webrtcUrl;
  final int? expiresAt;
  StreamResult._({
    required this.isSuccess,
    required this.message,
    this.hlsUrl = '',
    this.webrtcUrl = '',
    this.expiresAt,
  });
  factory StreamResult.ok({
    required String hlsUrl,
    required String webrtcUrl,
    int? expiresAt,
  }) =>
      StreamResult._(
        isSuccess: true,
        message: '成功',
        hlsUrl: hlsUrl,
        webrtcUrl: webrtcUrl,
        expiresAt: expiresAt,
      );
  factory StreamResult.fail(String msg) =>
      StreamResult._(isSuccess: false, message: msg);
}

/// 语音对话票据结果
class VoiceResult {
  final bool isSuccess;
  final String message;
  final String wsUrl;
  final String webrtcUrl;
  final int? expiresAt;
  VoiceResult._({
    required this.isSuccess,
    required this.message,
    this.wsUrl = '',
    this.webrtcUrl = '',
    this.expiresAt,
  });
  factory VoiceResult.ok({
    required String wsUrl,
    required String webrtcUrl,
    int? expiresAt,
  }) =>
      VoiceResult._(
        isSuccess: true,
        message: '成功',
        wsUrl: wsUrl,
        webrtcUrl: webrtcUrl,
        expiresAt: expiresAt,
      );
  factory VoiceResult.fail(String msg) =>
      VoiceResult._(isSuccess: false, message: msg);
}

/// 设备配置读写结果
class ConfigResult {
  final bool isSuccess;
  final String message;
  final Map<String, dynamic> config;
  ConfigResult._({
    required this.isSuccess,
    required this.message,
    this.config = const {},
  });
  factory ConfigResult.ok(Map<String, dynamic> config, [String? msg]) =>
      ConfigResult._(
          isSuccess: true, message: msg ?? '成功', config: config);
  factory ConfigResult.fail(String msg) =>
      ConfigResult._(isSuccess: false, message: msg);
}

/// 控制指令结果（CommandResultDTO）
class CommandResult {
  /// R.ok 或 R.fail 层面的成功（网络/鉴权通过）
  final bool isSuccess;
  final String message;
  final String? commandId;

  /// sent / succeeded / failed / unknown / timeout
  final String status;
  final String? errorMsg;
  final Map<String, dynamic>? response;

  /// 仅 status == succeeded 时为 true
  final bool success;

  CommandResult._({
    required this.isSuccess,
    required this.message,
    this.commandId,
    required this.status,
    this.errorMsg,
    this.response,
    required this.success,
  });

  factory CommandResult.ok({
    String? commandId,
    required String status,
    String? errorMsg,
    Map<String, dynamic>? response,
  }) {
    final success = status == 'succeeded';
    return CommandResult._(
      isSuccess: true,
      message: _hintFor(status, errorMsg),
      commandId: commandId,
      status: status,
      errorMsg: errorMsg,
      response: response,
      success: success,
    );
  }

  factory CommandResult.fail(String msg) => CommandResult._(
        isSuccess: false,
        message: msg,
        status: 'failed',
        success: false,
      );

  /// 按文档 3.8 status 语义给出前端提示
  static String _hintFor(String status, String? errorMsg) {
    switch (status) {
      case 'succeeded':
        return '操作成功';
      case 'sent':
        return '已下发，请稍后刷新状态确认';
      case 'failed':
        return errorMsg != null && errorMsg.isNotEmpty
            ? '操作失败：$errorMsg'
            : '操作失败';
      case 'unknown':
        return '结果未知，请稍后刷新状态';
      case 'timeout':
        return '指令超时，请稍后刷新状态，避免重复下发';
      default:
        return errorMsg ?? '指令已下发';
    }
  }

  factory CommandResult.fromJson(Map<String, dynamic> json) =>
      CommandResult.ok(
        commandId: json['commandId'] as String?,
        status: json['status'] as String? ?? 'unknown',
        errorMsg: json['errorMsg'] as String?,
        response: json['response'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(json['response'] as Map)
            : null,
      );
}

/// 轮询在线状态精简项（GET /app/home/device/onlineStatus）
class DeviceOnlineStatus {
  final int id;
  final String sn;

  /// 三态：unknown / online / offline
  final String online;
  final int? battery;
  final int? circulationWaterLevel;

  DeviceOnlineStatus({
    required this.id,
    required this.sn,
    required this.online,
    this.battery,
    this.circulationWaterLevel,
  });

  factory DeviceOnlineStatus.fromJson(Map<String, dynamic> json) =>
      DeviceOnlineStatus(
        id: _asInt(json['id']) ?? 0,
        sn: json['sn'] as String? ?? '',
        online: json['online'] as String? ?? 'unknown',
        battery: _asInt(json['battery']),
        circulationWaterLevel: _asInt(json['circulation_water_level']),
      );

  bool get isOnline => online == 'online';
  bool get isUnknown => online == 'unknown';
}

/// 轮询在线状态结果
class OnlineStatusResult {
  final bool isSuccess;
  final String message;
  final List<DeviceOnlineStatus> items;
  OnlineStatusResult._({
    required this.isSuccess,
    required this.message,
    this.items = const [],
  });
  factory OnlineStatusResult.ok(List<DeviceOnlineStatus> items, [String? msg]) =>
      OnlineStatusResult._(
          isSuccess: true, message: msg ?? '成功', items: items);
  factory OnlineStatusResult.fail(String msg) =>
      OnlineStatusResult._(isSuccess: false, message: msg);
}

/// 后端数值字段可能以字符串返回（如 "86" / ""），统一安全解析
int? _asInt(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toInt();
  if (v is String) return num.tryParse(v.trim())?.toInt();
  return null;
}
