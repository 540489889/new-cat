import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'device_info.dart';
import 'provision_data.dart';
import 'provision_status.dart';

/// BLE 配网服务（T33 协议）
///
/// 封装与 JoliPaw T33 设备的完整 BLE 配网交互流程：
/// 扫描 → 连接 → MTU 协商 → 服务发现 → 订阅状态通知 → 读设备信息 → 写凭证 → 监听状态 → 回写 ACK
///
/// ## GATT 服务定义（128-bit 厂商 UUID）
/// - Service: `4a500000-0000-1000-8000-00805f9b34fb`
/// - INFO (READ): `4a500001-...` — 读取设备信息 JSON
/// - WIFI (Notify + Write): `4a500002-...` — 板端 Wi-Fi 扫描（本 App 未启用）
/// - PROVISION (WRITE): `4a500003-...` — 写 WiFi 凭据 + 写配网完成 ACK
/// - STATUS (NOTIFY): `4a500004-...` — 推送配网状态 JSON
///
/// ## 广播名称
///
/// 设备广播名为 `JOLIPAW_{...}`。
///
/// ## 关键约束
///
/// - 扫描过滤：`JOLIPAW_` 前缀或广播含 `4a500000` 服务
/// - 凭据一次普通 ATT 写入，UTF-8 完整 JSON，字节数 ≤ 实际 MTU - 3
/// - 必须先订阅 STATUS 通知再写入凭证
/// - 收到 `provisioning_complete` 后须回写 `{"action":"provisioning_complete_ack"}`
class BleProvisioningService {
  // ━━━ GATT UUID 定义 ━━━

  /// 配网服务 UUID (4a500000)
  static const serviceUuid = '4a500000-0000-1000-8000-00805f9b34fb';

  /// 设备信息特征 UUID (4a500001) — READ
  static const deviceInfoUuid = '4a500001-0000-1000-8000-00805f9b34fb';

  /// 板端 Wi-Fi 扫描特征 UUID (4a500002) — Notify + Write（本 App 未启用）
  static const wifiScanUuid = '4a500002-0000-1000-8000-00805f9b34fb';

  /// 配网写入特征 UUID (4a500003) — WRITE，写凭据与 ACK
  static const provDataUuid = '4a500003-0000-1000-8000-00805f9b34fb';

  /// 配网状态特征 UUID (4a500004) — NOTIFY
  static const statusUuid = '4a500004-0000-1000-8000-00805f9b34fb';

  // ━━━ 广播名称过滤前缀 ━━━

  /// 设备广播名称前缀
  static const broadcastPrefix = 'JOLIPAW_';

  /// 兼容不同固件的广播名前缀（小写比较）；同时扫描匹配广播了 4a500000 服务的设备
  static const broadcastPrefixAliases = <String>['jolipaw'];

  // ━━━ 超时配置 ━━━

  /// BLE 扫描时长（5 秒）
  static const scanTimeout = Duration(seconds: 5);

  /// BLE 连接超时（20 秒）
  static const connectTimeout = Duration(seconds: 20);

  /// 配网结果等待超时（90 秒 = 板端 30s 关联 + 30s DHCP + 处理余量）
  static const resultTimeout = Duration(seconds: 90);

  /// 期望协商的 ATT MTU
  static const int desiredMtu = 517;

  /// 当前连接的 BLE 设备
  BluetoothDevice? _device;

  /// 实际协商到的 ATT MTU（默认 23）
  int _mtu = 23;

  /// INFO 特征引用 — 读取设备信息
  BluetoothCharacteristic? _deviceInfoChar;

  /// PROVISION 特征引用 — 写入配网凭据与 ACK
  BluetoothCharacteristic? _provDataChar;

  /// STATUS 特征引用 — 订阅配网状态通知
  BluetoothCharacteristic? _statusChar;

  /// BLE 连接状态订阅
  StreamSubscription<OnConnectionStateChangedEvent>? _connSub;

  /// 获取当前连接的设备
  BluetoothDevice? get device => _device;

  /// 当前实际协商到的 ATT MTU
  int get mtu => _mtu;

  /// 检查设备是否已连接
  bool get isConnected => _device != null;

  /// 获取当前 BLE 连接状态
  Future<BluetoothConnectionState?> getConnectionState() async {
    if (_device == null) return null;
    return await _device!.connectionState.first;
  }

  /// 连接指定设备并协商 MTU
  Future<void> connect(BluetoothDevice device) async {
    _device = device;
    await device.connect(timeout: connectTimeout, autoConnect: false);
    _mtu = await device.requestMtu(desiredMtu);
    print('[BLE] MTU 协商结果: $_mtu');
  }

  /// 发现 GATT 服务并缓存 Characteristic 引用
  ///
  /// 在 `4a500000` 服务下查找必需特征：
  /// - `4a500001` (READ) → [_deviceInfoChar]
  /// - `4a500003` (WRITE) → [_provDataChar]
  /// - `4a500004` (NOTIFY) → [_statusChar]
  Future<void> discoverServices() async {
    if (_device == null) throw StateError('未连接设备');

    final services = await _device!.discoverServices();

    print('[BLE] 发现 ${services.length} 个服务:');
    for (final service in services) {
      print('[BLE]   服务 UUID: ${service.uuid.str128}');
      for (final char in service.characteristics) {
        final props = <String>[];
        if (char.properties.read) props.add('READ');
        if (char.properties.write) props.add('WRITE');
        if (char.properties.writeWithoutResponse) props.add('WRITE_NO_RESP');
        if (char.properties.notify) props.add('NOTIFY');
        if (char.properties.indicate) props.add('INDICATE');
        print('[BLE]     特征 UUID: ${char.uuid.str128} [${props.join(',')}]');
      }
    }

    for (final service in services) {
      if (service.uuid.str128.toLowerCase() == serviceUuid.toLowerCase()) {
        print('[BLE] 找到 JOLIPAW 服务: ${service.uuid.str128}');
        for (final char in service.characteristics) {
          final uuid = char.uuid.str128.toLowerCase();
          if (uuid == deviceInfoUuid.toLowerCase()) {
            _deviceInfoChar = char;
          } else if (uuid == provDataUuid.toLowerCase()) {
            _provDataChar = char;
          } else if (uuid == statusUuid.toLowerCase()) {
            _statusChar = char;
          }
        }
      }
    }

    final missing = <String>[];
    if (_deviceInfoChar == null) missing.add('INFO($deviceInfoUuid)');
    if (_provDataChar == null) missing.add('PROVISION($provDataUuid)');
    if (_statusChar == null) missing.add('STATUS($statusUuid)');
    if (missing.isNotEmpty) {
      throw StateError('配网服务或特征缺失: ${missing.join(", ")}');
    }
  }

  /// 订阅配网状态通知
  ///
  /// 向 STATUS 的 CCCD (0x2902) 写入 0x0001 开启 Notify。
  /// 若特征同时支持 Read，订阅成功后主动读一次当前状态，避免重连时错过通知。
  Future<void> subscribeStatusNotify() async {
    if (_statusChar == null) throw StateError('STATUS 特征未发现');
    await _statusChar!.setNotifyValue(true);
    if (_statusChar!.properties.read) {
      try {
        await _statusChar!.read();
      } catch (e) {
        print('[BLE] 读取初始 STATUS 失败（忽略）: $e');
      }
    }
  }

  /// 读取设备信息 (INFO READ)
  ///
  /// 部分固件刚连接时 READ 可能返回空，最多重试 5 次。
  /// 解析失败时返回 null，由调用方决定如何处理。
  Future<DeviceInfo?> readDeviceInfo() async {
    if (_deviceInfoChar == null) throw StateError('INFO 特征未发现');

    const delays = [500, 1000, 1500, 2000, 2000]; // ms
    List<int> bytes = [];
    for (int i = 0; i < delays.length; i++) {
      bytes = await _deviceInfoChar!.read();
      final rawStr = utf8.decode(bytes, allowMalformed: true);
      print('[BLE] INFO 原始数据($i): "$rawStr" (${bytes.length} bytes)');
      if (bytes.isNotEmpty && rawStr.trim().isNotEmpty) break;
      if (i < delays.length - 1) {
        await Future.delayed(Duration(milliseconds: delays[i]));
      }
    }

    if (bytes.isEmpty) {
      print('[BLE] INFO 重试 ${delays.length} 次仍为空，返回 null');
      return null;
    }

    try {
      return DeviceInfo.fromBytes(bytes);
    } catch (e) {
      print('[BLE] INFO JSON 解析失败: $e');
      return null;
    }
  }

  /// 写入 WiFi 配网凭证 (PROVISION WRITE)
  ///
  /// 使用一次普通 ATT 写入（WRITE_TYPE_DEFAULT），不做分包，不回退 withoutResponse。
  /// 写入前按实际 MTU 校验凭据长度，避免超长导致写入失败。
  Future<void> writeProvisionData(ProvisionData data) async {
    if (_provDataChar == null) throw StateError('PROVISION 特征未发现');
    final bytes = data.toBytes(mtu: _mtu);
    print('[BLE] 写入配网凭据: ${bytes.length} bytes (SSID: ${data.ssid})');
    await _provDataChar!.write(bytes, withoutResponse: false);
    print('[BLE] 配网凭据写入成功');
  }

  /// 回写配网完成确认 ACK (PROVISION WRITE)
  ///
  /// 收到 `provisioning_complete` 且凭据写入完成后调用，
  /// 写入 `{"action":"provisioning_complete_ack"}` 通知板端配网流程闭环。
  Future<void> writeAcknowledgement() async {
    if (_provDataChar == null) throw StateError('PROVISION 特征未发现');
    final bytes = ProvisionData.acknowledgementBytes();
    print('[BLE] 回写 provisioning_complete_ack');
    await _provDataChar!.write(bytes, withoutResponse: false);
    print('[BLE] ACK 写入成功');
  }

  /// 监听配网状态通知流
  ///
  /// 基于 STATUS 的 `lastValueStream`，过滤空数据并解析为 [ProvisionStatus]。
  /// JSON 解析失败时不回显原始 payload（防止凭据进入日志），返回 invalidData。
  Stream<ProvisionStatus> get statusStream {
    if (_statusChar == null) throw StateError('STATUS 特征未发现');
    return _statusChar!.lastValueStream
        .where((bytes) => bytes.isNotEmpty)
        .map((bytes) {
      try {
        final status = ProvisionStatus.fromBytes(bytes);
        print('[BLE] 解析配网状态: ${status.type}');
        return status;
      } catch (_) {
        print('[BLE] STATUS JSON 无效');
        return ProvisionStatus(
          type: ProvisionStatusType.invalidData,
          sn: '',
          wifiConnected: false,
          ip: '',
        );
      }
    });
  }

  /// 监听 BLE 连接状态变化
  Stream<BluetoothConnectionState> get connectionStateStream {
    if (_device == null) throw StateError('未连接设备');
    return _device!.connectionState;
  }

  /// 断开 BLE 连接并清理所有资源
  Future<void> disconnect() async {
    await _connSub?.cancel();
    _connSub = null;
    if (_device != null) {
      try {
        await _device!.disconnect();
      } catch (_) {
        // 忽略断开时的异常（设备可能已主动关闭 BLE 或连接已丢失）
      }
    }
    _device = null;
    _mtu = 23;
    _deviceInfoChar = null;
    _provDataChar = null;
    _statusChar = null;
  }

  /// 启动 BLE 扫描，返回过滤后的 T33 设备列表
  ///
  /// 名称前缀（`JOLIPAW_`）或广播含 `4a500000` 服务均视为目标设备，
  /// 按 remoteId 去重。[stopOnFirst] 为 true 时搜到第一台即提前结束扫描，
  /// 否则等满 [timeout] 扫描窗口。
  static Future<List<ScanResult>> scanDevices({
    Duration timeout = scanTimeout,
    bool stopOnFirst = true,
  }) async {
    if (await FlutterBluePlus.isSupported == false) {
      throw StateError('此设备不支持蓝牙');
    }

    final results = <ScanResult>[];
    final completer = Completer<void>();
    Timer? timer;

    final sub = FlutterBluePlus.onScanResults.listen((scanResults) {
      for (final r in scanResults) {
        final advLocalName = r.advertisementData.advName;
        final advName = r.device.advName;
        final platName = r.device.platformName;
        final name = advLocalName.isNotEmpty
            ? advLocalName
            : (advName.isNotEmpty ? advName : platName);

        final services = r.advertisementData.serviceUuids;
        final serviceStr =
            services.map((g) => g.str128.toLowerCase()).join(',');
        final hasProvisionService =
            services.any((g) => g.str128.toLowerCase() == serviceUuid);
        final lowerName = name.toLowerCase();
        final nameMatched = broadcastPrefixAliases
            .any((prefix) => lowerName.startsWith(prefix));

        final adv = r.advertisementData;
        String hexOf(List<int> bytes) =>
            bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        final mfgStr = adv.manufacturerData.entries
            .map((e) =>
                '0x${e.key.toRadixString(16).padLeft(4, '0')}:${hexOf(e.value)}')
            .join(',');
        final svcDataStr = adv.serviceData.entries
            .map((e) => '${e.key.str128}:${hexOf(e.value)}')
            .join(',');
        final msdStr = adv.msd.map(hexOf).join(',');
        print('[BLE扫描] localName="$advLocalName", advName="$advName", '
            'platformName="$platName", id=${r.device.remoteId.str}, '
            'rssi=${r.rssi}, connectable=${adv.connectable}, '
            'txPower=${adv.txPowerLevel}, services=[$serviceStr], '
            'manufacturerData={$mfgStr}, serviceData={$svcDataStr}, '
            'msd=[$msdStr]');

        if ((nameMatched || hasProvisionService) &&
            !results.any((e) => e.device.remoteId == r.device.remoteId)) {
          print('[BLE扫描] ✔ 匹配设备: '
              '${name.isEmpty ? '(未广播名称)' : name} '
              'id=${r.device.remoteId.str} 依据=${nameMatched ? '名称前缀' : '4a500000服务'}');
          results.add(r);
          if (stopOnFirst && !completer.isCompleted) {
            print('[BLE扫描] 搜到设备，提前结束扫描');
            completer.complete();
          }
        }
      }
    });

    timer = Timer(timeout, () {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await FlutterBluePlus.startScan(timeout: timeout);
      await completer.future;
      await Future.delayed(const Duration(milliseconds: 200));
    } finally {
      timer.cancel();
      await sub.cancel();
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // 忽略停止扫描时的异常
      }
    }

    return results;
  }
}
