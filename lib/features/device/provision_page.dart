import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:provider/provider.dart';
import '../../core/device/device_info.dart';
import '../../core/device/provision_data.dart';
import '../../core/device/provision_status.dart';
import '../../core/device/ble_provisioning_service.dart';
import '../../core/device/device_service.dart';
import '../../core/family/family_state.dart';
import 'result_page.dart';
import 'wifi_picker_dialog.dart';
import 'device_theme.dart';

/// 配网页面阶段枚举
enum _Stage {
  connecting,    /// 正在连接设备 + MTU 协商
  readingInfo,   /// 正在读取设备信息 (4a500001)
  inputWifi,     /// 等待用户输入 WiFi 信息
  sending,       /// 正在发送凭证 (4a500003)
  waitingResult, /// 等待配网结果 / 云端确认 / 回写 ACK
}

/// 配网页面 - T33 BLE 配网全流程交互
///
/// 流程（对齐 aipet-debug-app 的 T33 协议）：
/// 1. 连接设备 + MTU 协商 (517) + 发现服务 + 订阅 STATUS 通知
/// 2. 读取 INFO 设备信息并校验 SN (`WATR(?:WX|CR)[0-9A-F]{8}`)
/// 3. 写入 WiFi 凭据 (`{"ssid","password"}`，一次普通 ATT 写入)
/// 4. 监听 STATUS 通知，校验 SN 与 IPv4；收到有效结果即触发一次业务后端绑定
/// 5. 收到 `provisioning_complete` 后回写 `{"action":"provisioning_complete_ack"}`
/// 6. 绑定与 ACK 均完成才显示配网成功，超时 90 秒按「结果未确认」处理
class ProvisionPage extends StatefulWidget {
  final ScanResult scanResult;
  const ProvisionPage({super.key, required this.scanResult});

  @override
  State<ProvisionPage> createState() => _ProvisionPageState();
}

class _ProvisionPageState extends State<ProvisionPage> {
  final _service = BleProvisioningService();

  final _ssidCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  _Stage _stage = _Stage.connecting;
  String _statusText = '正在连接设备...';
  DeviceInfo? _deviceInfo;
  String? _errorMsg;
  String? _bindErrorMessage;
  bool _obscurePassword = true;

  StreamSubscription<ProvisionStatus>? _statusSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  /// 90 秒结果等待计时器
  Timer? _resultDeadline;

  /// 幂等与确认标志（防止重复绑定 / 重复 ACK / 重复跳转）
  bool _submitted = false;
  bool _credentialWritePending = false;
  bool _completionReceived = false;
  bool _ackWritten = false;
  bool _succeeded = false;
  bool _bindTriggered = false;
  Future<bool>? _bindFuture;
  bool _navigated = false;
  String _confirmedIp = '';

  @override
  void initState() {
    super.initState();
    _connectAndSetup();
  }

  @override
  void dispose() {
    _resultDeadline?.cancel();
    _statusSub?.cancel();
    _connSub?.cancel();
    _ssidCtrl.dispose();
    _passwordCtrl.dispose();
    _service.disconnect();
    super.dispose();
  }

  /// 连接设备 + 发现服务 + 订阅 STATUS + 读取 INFO
  Future<void> _connectAndSetup() async {
    try {
      _updateStage(_Stage.connecting, '正在连接设备...');
      await _service.connect(widget.scanResult.device);

      _connSub = _service.connectionStateStream.listen((state) {
        print('[配网] BLE 连接状态变化: $state, 当前阶段: $_stage');
        if (state == BluetoothConnectionState.disconnected) {
          if (_succeeded || _navigated) return;
          if (_stage == _Stage.waitingResult) {
            // 等待结果阶段断连：若尚未回写 ACK，按结果未确认处理
            if (!_ackWritten) {
              _finishUnconfirmed('设备连接中断，配网结果未确认；请检查设备状态后重试');
            }
          } else if (_stage != _Stage.sending) {
            _setError('BLE 连接意外断开，请重试');
          }
        }
      });

      _updateStage(_Stage.connecting, '正在发现服务...');
      await _service.discoverServices();

      // 必须在写凭证前订阅 STATUS 通知
      await _service.subscribeStatusNotify();

      _updateStage(_Stage.readingInfo, '正在读取设备信息...');
      final info = await _service.readDeviceInfo();

      if (!mounted) return;
      setState(() {
        _deviceInfo = info;
        _stage = _Stage.inputWifi;
        _statusText = '请输入 WiFi 信息';
      });

      if (info == null) {
        setState(() {
          _errorMsg = '无法读取设备详细信息，请重启设备配网模式后重试';
        });
      } else if (!info.isValidSn) {
        setState(() {
          _errorMsg = '设备序列号无效（${info.sn}），请确认是 JoliPaw T33 设备';
        });
      }
    } catch (e) {
      print('[配网] 连接失败: $e');
      _setError('连接失败: $e');
    }
  }

  void _updateStage(_Stage stage, String text) {
    if (mounted) {
      setState(() {
        _stage = stage;
        _statusText = text;
      });
    }
  }

  void _setError(String msg) {
    if (mounted) {
      setState(() {
        _errorMsg = msg;
        _stage = _Stage.inputWifi;
      });
    }
  }

  /// 当前家庭 id：未加载时先拉一次 FamilyState
  Future<int> _ensureHomeId() async {
    if (!mounted) return 0;
    final family = context.read<FamilyState>();
    var id = family.home?.id ?? 0;
    if (id <= 0) {
      await family.load(force: true);
      id = family.home?.id ?? 0;
    }
    return id;
  }

  Future<void> _pickWifi() async {
    final ssid = await WifiPickerDialog.show(context);
    if (ssid != null && mounted) {
      _ssidCtrl.text = ssid;
    }
  }

  /// 写入 WiFi 凭证并启动状态监听
  Future<void> _sendProvision() async {
    final ssid = _ssidCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (ssid.isEmpty || password.isEmpty) {
      _setError('WiFi 名称和密码不能为空');
      return;
    }
    if (_deviceInfo == null || !_deviceInfo!.isValidSn) {
      _setError('设备序列号无效，请重新进入配网模式后重试');
      return;
    }

    setState(() => _errorMsg = null);

    try {
      // 检查连接状态（设备等待凭证超时 30 秒后会主动断开）
      _updateStage(_Stage.sending, '正在检查连接状态...');
      final connState = await _service.getConnectionState();
      if (connState != BluetoothConnectionState.connected) {
        print('[配网] 设备已断开，正在重新连接...');
        _updateStage(_Stage.connecting, '设备已超时断开，正在重新连接...');
        await _connSub?.cancel();
        _connSub = null;
        try {
          await _service.connect(widget.scanResult.device);
          await _service.discoverServices();
          await _service.subscribeStatusNotify();
          _listenConnection();
        } catch (reconnectError) {
          print('[配网] 重连失败: $reconnectError');
          if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('设备连接超时'),
                content: const Text(
                  '设备已断开 BLE 连接，可能已完成配网。\n\n'
                  '请检查设备指示灯是否停止闪烁，或尝试在设备列表中查看设备状态。\n\n'
                  '如果设备仍未联网，请重新开始配网流程。',
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                    child: const Text('返回首页'),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _setError('重连失败，请重新点击“开始配网”');
                    },
                    child: const Text('重新配网'),
                  ),
                ],
              ),
            );
          }
          return;
        }
      }

      final data = ProvisionData(ssid: ssid, password: password);
      print('[配网] 写入配网凭证: SSID=$ssid, 密码长度=${password.length}');

      _credentialWritePending = true;
      _submitted = true;
      _updateStage(_Stage.sending, '正在发送 WiFi 凭证...');
      await _service.writeProvisionData(data);
      _credentialWritePending = false;

      _updateStage(_Stage.waitingResult, '凭证已发送，等待设备连接 WiFi...');

      // 90 秒结果等待（板端 30s 关联 + 30s DHCP + 余量）
      _resetResultDeadline();

      _statusSub = _service.statusStream.listen(
        _onStatus,
        onError: (error) {
          print('[配网] statusStream 错误: $error');
        },
        onDone: () {
          print('[配网] statusStream 关闭');
          if (mounted && _stage == _Stage.waitingResult && !_succeeded && !_navigated) {
            _finishUnconfirmed('设备连接中断，配网结果未确认；请检查设备状态后重试');
          }
        },
      );
    } on ArgumentError catch (e) {
      _credentialWritePending = false;
      _setError(e.message.toString());
    } catch (e) {
      _credentialWritePending = false;
      print('[配网] 发送失败: $e');
      _setError('发送失败: $e');
    }
  }

  /// 重新监听 BLE 连接状态（重连后调用）
  void _listenConnection() {
    _connSub = _service.connectionStateStream.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        if (_succeeded || _navigated) return;
        if (_stage == _Stage.waitingResult) {
          if (!_ackWritten) {
            _finishUnconfirmed('设备连接中断，配网结果未确认；请检查设备状态后重试');
          }
        } else if (_stage != _Stage.sending) {
          _setError('BLE 连接意外断开，请重试');
        }
      }
    });
  }

  /// 重置 90 秒结果等待计时器
  void _resetResultDeadline() {
    _resultDeadline?.cancel();
    _resultDeadline = Timer(BleProvisioningService.resultTimeout, () {
      if (mounted && !_succeeded && !_navigated) {
        print('[配网] 90s 内未收到完整配网确认，结果未确认');
        _finishUnconfirmed('配网超时，未收到设备的配网完成确认；请检查设备状态后重试');
      }
    });
  }

  /// 处理 STATUS 通知（4a500004）
  Future<void> _onStatus(ProvisionStatus status) async {
    if (_succeeded || _navigated) return;
    print('[配网] 收到状态通知: ${status.type}');
    final expectedSn = _deviceInfo?.sn ?? '';

    switch (status.type) {
      case ProvisionStatusType.idle:
        if (!_submitted) {
          _updateStage(_Stage.waitingResult, '设备就绪，请填写 2.4GHz WiFi');
        }
        break;

      case ProvisionStatusType.provReceived:
        _submitted = true;
        _updateStage(_Stage.waitingResult, '设备已收到凭证，正在连接 WiFi...');
        break;

      case ProvisionStatusType.wifiSaved:
        if (status.sn != expectedSn || !status.saved) {
          _finishUnconfirmed('设备保存状态的身份无效，配网结果未确认');
          return;
        }
        _submitted = true;
        // 配置已保存但仍需等待 provisioning_complete，重置 90s 超时避免无限等待
        _resetResultDeadline();
        _updateStage(_Stage.waitingResult, 'WiFi 配置已保存，设备正在联网...');
        break;

      case ProvisionStatusType.wifiFailed:
        if (!_submitted) return;
        if (status.reason == 'busy') {
          _updateStage(_Stage.waitingResult, '设备正在处理上一轮配网，继续等待结果...');
          return;
        }
        _resultDeadline?.cancel();
        _resultDeadline = null;
        _navigateToResult(status);
        break;

      case ProvisionStatusType.wifiConnected:
      case ProvisionStatusType.provisioningComplete:
        // 校验 SN 与 IP，身份或 IP 无效一律按「结果未确认」处理
        if (status.sn != expectedSn ||
            !ProvisionStatus.isValidIpv4(status.ip)) {
          _finishUnconfirmed('配网成功通知的身份或 IP 无效，结果未确认');
          return;
        }
        _submitted = true;
        _confirmedIp = status.ip;
        _resultDeadline?.cancel();
        _resultDeadline = null;

        if (status.type == ProvisionStatusType.provisioningComplete) {
          _completionReceived = true;
          _updateStage(_Stage.waitingResult, 'WiFi 与云端已连接，正在确认配网结果...');
          // 触发一次业务后端绑定（与 ACK 回写并行）
          _bindFuture ??= _bindDevice(status.sn);
          await _maybeAcknowledgeResult();
        } else {
          _updateStage(
            _Stage.waitingResult,
            status.saved ? 'WiFi 已连接，配置已保存；等待云端连接...' : 'WiFi 已连接，等待配网结果...',
          );
          // wifi_connected 也视为配网结果到达，触发绑定并继续等待 provisioning_complete
          _bindFuture ??= _bindDevice(status.sn);
        }
        break;

      case ProvisionStatusType.invalidData:
        _resultDeadline?.cancel();
        _resultDeadline = null;
        _setError('设备返回数据无效，请检查格式后重试');
        break;

      case ProvisionStatusType.unconfirmed:
      case ProvisionStatusType.unknown:
        break;
    }
  }

  /// 收到 provisioning_complete 且凭据写入完成后回写 ACK
  Future<void> _maybeAcknowledgeResult() async {
    if (!_completionReceived ||
        _credentialWritePending ||
        _ackWritten ||
        _succeeded) {
      return;
    }
    try {
      await _service.writeAcknowledgement();
      _ackWritten = true;
      await _finishSuccess();
    } catch (e) {
      print('[配网] 回写 ACK 失败: $e');
      _finishUnconfirmed('确认配网结果失败，配网结果未确认：$e');
    }
  }

  /// 完成配网（绑定与 ACK 均已触发）
  Future<void> _finishSuccess() async {
    if (_succeeded || _navigated) return;
    _resultDeadline?.cancel();
    _resultDeadline = null;
    // 等绑定结果回来，确保结果页能准确展示绑定失败警告
    if (_bindFuture != null) await _bindFuture;
    _succeeded = true;
    _updateStage(_Stage.waitingResult, '配网完成...');
    _navigateToResult(ProvisionStatus(
      type: ProvisionStatusType.provisioningComplete,
      sn: _deviceInfo?.sn ?? '',
      wifiConnected: true,
      ip: _confirmedIp,
    ));
  }

  /// 结果未确认（超时 / 身份或 IP 无效 / 断连）
  void _finishUnconfirmed(String message) {
    if (_succeeded || _navigated) return;
    _resultDeadline?.cancel();
    _resultDeadline = null;
    _navigateToResult(ProvisionStatus(
      type: ProvisionStatusType.unconfirmed,
      sn: _deviceInfo?.sn ?? '',
      wifiConnected: false,
      ip: '',
      reason: message,
    ));
  }

  /// 绑定设备到当前家庭（一次配网只触发一次）
  ///
  /// SN 来源：STATUS 通知 > INFO 读取；不采用广播名或 MAC 兜底，
  /// 避免把无效 SN 写入家庭设备列表。
  Future<bool> _bindDevice(String notifySn) async {
    if (_bindTriggered || !mounted) return false;
    _bindTriggered = true;

    final sn = notifySn.isNotEmpty ? notifySn : (_deviceInfo?.sn ?? '');
    if (sn.isEmpty || !DeviceInfo.snPattern.hasMatch(sn)) {
      if (mounted) {
        setState(() => _bindErrorMessage = '设备序列号无效，无法绑定设备');
      }
      return false;
    }

    final homeId = await _ensureHomeId();
    if (!mounted) return false;
    if (homeId <= 0) {
      if (mounted) {
        setState(() => _bindErrorMessage = '请先创建或加入家庭后再绑定设备');
      }
      return false;
    }

    String macAddress = '';
    try {
      macAddress = widget.scanResult.device.remoteId.str;
    } catch (_) {
      // 某些平台没有 MAC，忽略即可
    }

    // deviceType 从 INFO 的 device_type / model 动态映射，不回落 0
    final deviceType = _deviceInfo?.bindDeviceType;
    final firmwareVersion = _deviceInfo?.fwVer ?? '';

    try {
      final result = await DeviceService.bindBySn(
        homeId: homeId,
        sn: sn,
        macAddress: macAddress,
        deviceType: deviceType,
        firmwareVersion: firmwareVersion,
      );
      if (result.isSuccess) {
        print('[配网] 绑定成功: $sn');
        return true;
      }
      print('[配网] 绑定失败: ${result.message}');
      if (mounted) {
        setState(() => _bindErrorMessage = result.message);
      }
      return false;
    } catch (e) {
      print('[配网] 绑定异常: $e');
      if (mounted) {
        setState(() => _bindErrorMessage = '绑定请求异常: $e');
      }
      return false;
    }
  }

  /// 跳转到配网结果页面（pushReplacement 防止返回配网页）
  void _navigateToResult(ProvisionStatus status) {
    if (!mounted || _navigated) return;
    _navigated = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ResultPage(
          status: status,
          deviceInfo: _deviceInfo,
          bindErrorMessage: _bindErrorMessage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rawName = widget.scanResult.device.platformName.isNotEmpty
        ? widget.scanResult.device.platformName
        : widget.scanResult.device.advName;
    final deviceName = rawName.isNotEmpty ? rawName : '设备配网';

    return Scaffold(
      backgroundColor: DeviceColors.bg,
      appBar: AppBar(
        title: Text(deviceName),
        backgroundColor: DeviceColors.bg,
        foregroundColor: DeviceColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: DeviceColors.ink,
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    switch (_stage) {
      case _Stage.connecting:
      case _Stage.readingInfo:
      case _Stage.sending:
        return _buildLoading();
      case _Stage.waitingResult:
        return _buildWaiting();
      case _Stage.inputWifi:
        return _buildWifiForm();
    }
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(
              color: DeviceColors.brand, strokeWidth: 2.4),
          const SizedBox(height: 20),
          Text(_statusText,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: DeviceColors.ink)),
          if (_deviceInfo != null) ...[
            const SizedBox(height: 24),
            _buildDeviceInfoCard(),
          ],
        ],
      ),
    );
  }

  Widget _buildWaiting() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                  strokeWidth: 3, color: DeviceColors.brand),
            ),
            const SizedBox(height: 20),
            Text(_statusText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: DeviceColors.ink)),
            const SizedBox(height: 8),
            Text('请保持蓝牙连接，等待设备完成配网与云端确认',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: DeviceColors.sub)),
            if (_deviceInfo != null) ...[
              const SizedBox(height: 24),
              _buildDeviceInfoCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWifiForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_deviceInfo != null) ...[
            _buildDeviceInfoCard(),
            const SizedBox(height: 24),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: DeviceColors.cardDecoration(),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      color: DeviceColors.warnInk, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.scanResult.device.platformName,
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: DeviceColors.ink)),
                        const SizedBox(height: 4),
                        const Text('设备信息暂不可用',
                            style: TextStyle(
                                fontSize: 13, color: DeviceColors.sub)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          if (_errorMsg != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DeviceColors.errorBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF2D4D4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline,
                      color: DeviceColors.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_errorMsg!,
                        style: const TextStyle(
                            color: DeviceColors.error, fontSize: 14)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          const Text('WiFi 名称',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: DeviceColors.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: _ssidCtrl,
            style: const TextStyle(fontSize: 14, color: DeviceColors.ink),
            decoration: DeviceColors.inputDecoration(
              hint: '请选择或输入 WiFi 名称',
              prefixIcon: Icons.wifi,
              suffixIcon: IconButton(
                icon: const Icon(Icons.search, color: DeviceColors.brand),
                tooltip: '扫描 WiFi',
                onPressed: _pickWifi,
              ),
            ),
          ),
          const SizedBox(height: 16),

          const Text('WiFi 密码',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: DeviceColors.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            style: const TextStyle(fontSize: 14, color: DeviceColors.ink),
            decoration: DeviceColors.inputDecoration(
              hint: '请输入 WiFi 密码（8～63 位）',
              prefixIcon: Icons.lock,
              suffixIcon: IconButton(
                icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                    color: DeviceColors.sub),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text('仅支持 2.4GHz WiFi (WPA2-PSK)，暂不支持开放网络',
              style: TextStyle(fontSize: 12, color: DeviceColors.sub)),
          const SizedBox(height: 24),

          FilledButton.icon(
            onPressed: (_deviceInfo == null || !_deviceInfo!.isValidSn)
                ? null
                : _sendProvision,
            icon: const Icon(Icons.send, size: 18),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text('开始配网',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: DeviceColors.brand,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceInfoCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: DeviceColors.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.devices, size: 20, color: DeviceColors.brand),
              const SizedBox(width: 8),
              const Text('设备信息',
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: DeviceColors.ink)),
            ],
          ),
          const Divider(height: 20, color: DeviceColors.divider),
          _infoRow('序列号', _deviceInfo!.sn),
          _infoRow('型号', _deviceInfo!.model),
          _infoRow('品类', _deviceTypeLabel(_deviceInfo!.deviceType)),
          _infoRow('固件版本', _deviceInfo!.fwVer),
        ],
      ),
    );
  }

  String _deviceTypeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'waterer':
        return '饮水机';
      case 'feeder':
        return '喂食器';
      case 'litterbox':
        return '猫砂盆';
      default:
        return type.isEmpty ? '未知' : type;
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: DeviceColors.sub, fontSize: 13)),
          Text(value,
              style: const TextStyle(fontSize: 13, color: DeviceColors.ink)),
        ],
      ),
    );
  }
}
