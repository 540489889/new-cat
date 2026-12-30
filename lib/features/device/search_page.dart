import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/device/ble_provisioning_service.dart';
import 'device_theme.dart';
import 'manual_page.dart';
import 'provision_page.dart';

/// 附近的设备（原「智能连接设备」）：
/// 大标题 + 状态副标题 + 搜索波纹动画（中心实心圆 + 向外扩散的同心波纹），
/// 底部「手动添加 >」入口；搜到设备后展示列表，点击进入配网。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with SingleTickerProviderStateMixin {
  /// 是否正在扫描
  bool _isScanning = false;

  /// 扫描到的设备列表
  List<ScanResult> _devices = [];

  /// 蓝牙权限未开启
  bool _bluetoothDenied = false;

  /// 未发现设备/扫描失败提示
  String? _errorMsg;

  /// 波纹动画控制器
  late final AnimationController _ctrl;

  static const int controllerMs = 2000;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: controllerMs),
    );
    // 页面初始化时自动检查权限并开始扫描
    _checkPermissionsAndScan();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 检查权限并开始扫描
  Future<void> _checkPermissionsAndScan() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final allGranted = statuses.values.every((s) => s.isGranted);
    if (!allGranted) {
      if (!mounted) return;
      setState(() {
        _bluetoothDenied = true;
        _isScanning = false;
      });
      _ctrl.stop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showBluetoothDialog();
      });
      return;
    }

    if (!mounted) return;
    setState(() => _bluetoothDenied = false);
    _startScan();
  }

  /// 启动 BLE 扫描（最多 5 秒，搜到设备即提前结束）
  Future<void> _startScan() async {
    if (!mounted) return;
    setState(() {
      _isScanning = true;
      _errorMsg = null;
      _devices = [];
      _ctrl.repeat();
    });

    // 等待 BLE 适配器就绪
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;

    try {
      final results = await BleProvisioningService.scanDevices();
      if (!mounted) return;
      _ctrl.stop();
      setState(() {
        _devices = results;
        _isScanning = false;
        if (results.isEmpty) {
          _errorMsg = '未发现设备，请确保设备处于配网模式';
        }
      });
    } catch (e) {
      if (!mounted) return;
      _ctrl.stop();
      setState(() {
        _isScanning = false;
        _errorMsg = '扫描失败，请检查蓝牙是否开启后重试';
      });
      _showBluetoothDialog();
    }
  }

  /// 点击设备跳转到配网页面
  void _onDeviceTap(ScanResult result) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProvisionPage(scanResult: result),
      ),
    );
  }

  String get _subtitle {
    if (_bluetoothDenied) return '请检查蓝牙使用权限是否开启';
    if (_isScanning) return '正在搜索附近的设备...';
    if (_devices.isNotEmpty) return '发现 ${_devices.length} 台设备，点击连接';
    if (_errorMsg != null) return _errorMsg!;
    return '正在搜索附近的设备...';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DeviceColors.bg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFBF7F9), DeviceColors.bg],
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 左上角返回箭头
              Padding(
                padding: const EdgeInsets.only(left: 6, top: 4),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded,
                      size: 20, color: DeviceColors.ink),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '附近的设备',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: DeviceColors.ink,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _subtitle,
                      style: const TextStyle(
                        fontSize: 14,
                        color: DeviceColors.sub,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildCenter()),
              // 底部手动添加入口
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const ManualPage()),
                      );
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: DeviceColors.brand,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    child: const Text('手动添加 >'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCenter() {
    // 有设备：展示扫描结果列表
    if (_devices.isNotEmpty && !_isScanning) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        itemCount: _devices.length,
        itemBuilder: (context, index) {
          final result = _devices[index];
          // 多源获取设备名称（Android 兼容）
          final advLocal = result.advertisementData.advName;
          final adv = result.device.advName;
          final plat = result.device.platformName;
          final rawName = advLocal.isNotEmpty
              ? advLocal
              : (adv.isNotEmpty ? adv : plat);
          final id = result.device.remoteId.str;
          // 设备未广播名称时用 MAC 尾段兜底展示（如 未知设备 C6）
          final shortId = id.length > 5 ? id.substring(id.length - 5) : id;
          final name = rawName.isEmpty ? '未知设备 $shortId' : rawName;
          final rssi = result.rssi;

          return Card(
            margin: const EdgeInsets.symmetric(vertical: 5),
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: const CircleAvatar(
                backgroundColor: DeviceColors.soft,
                child: Icon(Icons.pets, size: 20, color: DeviceColors.brand),
              ),
              title: Text(name,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: DeviceColors.ink)),
              subtitle: Text('ID: $id | 信号: ${rssi}dBm',
                  style:
                      const TextStyle(fontSize: 12, color: DeviceColors.sub)),
              trailing:
                  const Icon(Icons.chevron_right, color: DeviceColors.faint),
              onTap: () => _onDeviceTap(result),
            ),
          );
        },
      );
    }

    // 正在搜索 / 权限被拒：波纹搜索效果
    if (_isScanning || _bluetoothDenied) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final side = math.min(constraints.maxWidth, constraints.maxHeight);
          // 视觉重心略上移（-0.32 个剩余空间比例），避免动画整体压在页面偏下方
          return Align(
            alignment: const Alignment(0, -0.32),
            child: SizedBox(
              width: side,
              height: side,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) => CustomPaint(
                  painter: _RipplePainter(
                    progress: _ctrl.value,
                    color: DeviceColors.brand,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    // 搜索完成但没找到设备 / 失败：提示 + 重试（与搜索动画同口径上移）
    return Align(
      alignment: const Alignment(0, -0.32),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bluetooth_searching_rounded,
                size: 44, color: DeviceColors.faint),
            const SizedBox(height: 14),
            Text(
              _errorMsg ?? '未发现设备，请确保设备处于配网模式',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 14, color: DeviceColors.sub, height: 1.5),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _bluetoothDenied
                  ? _showBluetoothDialog
                  : _checkPermissionsAndScan,
              icon: Icon(
                _bluetoothDenied ? Icons.settings_bluetooth : Icons.refresh,
                size: 18,
              ),
              label: Text(_bluetoothDenied ? '开启蓝牙权限' : '重新扫描'),
              style: ElevatedButton.styleFrom(
                backgroundColor: DeviceColors.brand,
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showBluetoothDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '开通蓝牙使用权限',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: DeviceColors.ink),
                ),
                const SizedBox(height: 16),
                const Text(
                  '为了找到附近的智能设备，请前往\n"设置-只创宠物"打开蓝牙使用权限',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: DeviceColors.ink,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                Image.asset(
                  'assets/images/bluetooth-guide.png',
                  width: 250,
                  height: 100,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.bluetooth,
                    size: 48,
                    color: DeviceColors.brand,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: DeviceColors.sub,
                          side: const BorderSide(color: DeviceColors.divider),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          openAppSettings();
                        },
                        style: ElevatedButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: DeviceColors.brand,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: const Text('去设置'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 搜索波纹：中心实心圆 + 由内向外扩散并渐隐的同心圆层。
class _RipplePainter extends CustomPainter {
  final double progress; // 0..1
  final Color color;

  _RipplePainter({required this.progress, required this.color});

  static const int pulseCount = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide * 0.5;
    // 中心实心圆呼吸缩放（±10%）：
    // 用正弦让 0→1 的一个动画周期里平滑放大再缩回，波纹起点跟随它
    final breathe = math.sin(progress * math.pi * 2);
    final coreRadius = size.shortestSide * 0.14 * (1.0 + 0.10 * breathe);
    final paint = Paint()..style = PaintingStyle.fill;

    // 常驻的极浅色大圆底
    canvas.drawCircle(
      center,
      maxRadius,
      paint..color = color.withValues(alpha: 0.055),
    );

    // 向外扩散的同心波纹：每层从小到大、逐渐变淡
    for (int i = 0; i < pulseCount; i++) {
      double phase = (progress - i / pulseCount) % 1.0;
      if (phase < 0) phase += 1.0;
      final eased = Curves.easeOutCubic.transform(phase);
      final radius = coreRadius + (maxRadius - coreRadius) * eased;
      final alpha = ((1.0 - eased) * 0.20).clamp(0.0, 1.0);
      if (alpha <= 0.005) continue;
      canvas.drawCircle(
        center,
        radius,
        paint..color = color.withValues(alpha: alpha),
      );
    }

    // 中心实心圆（最后画，盖住内部波纹）
    canvas.drawCircle(center, coreRadius, paint..color = color);
  }

  @override
  bool shouldRepaint(covariant _RipplePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
