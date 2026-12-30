import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/device/device_info.dart';
import '../../core/device/device_service.dart';
import '../../core/device/provision_status.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/status_bar_style.dart';
import 'device_theme.dart';

/// 配网结果页面
///
/// - 成功：柔和绿色状态图标 + 一句说明 + 设备信息；进入时主动刷新设备列表，
///   并在 10 秒内短暂轮询目标 SN 的 IoT 在线状态，上线或超时即停止。
/// - 失败：分块的「可能原因」「排查建议」卡片 + 设备信息，
///   提供「重新配网」和「返回首页」按钮（不再重复顶部图标与失败标题）
///
/// 该页面通过 pushReplacement 进入，无法通过返回键回到配网页面。
/// 设备绑定在收到有效配网结果时触发，此处不再绑定。
class ResultPage extends StatefulWidget {
  /// 配网状态结果（包含类型、SN、IP、失败原因等）
  final ProvisionStatus status;

  /// 设备信息（从 4a500001 读取，可能为 null）
  final DeviceInfo? deviceInfo;

  /// 绑定设备失败的错误信息（配网成功后展示警告）
  final String? bindErrorMessage;

  const ResultPage({
    super.key,
    required this.status,
    this.deviceInfo,
    this.bindErrorMessage,
  });

  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  bool get _isSuccess =>
      widget.status.type == ProvisionStatusType.wifiConnected ||
      widget.status.type == ProvisionStatusType.provisioningComplete;

  /// 10 秒在线状态轮询计时器
  Timer? _pollTimer;

  /// 是否已确认设备在线（IoT 平台 iotOnline = true）
  bool _online = false;

  /// 轮询是否仍在进行（用于展示「正在确认」状态）
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    if (_isSuccess) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startOnlineCheck());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    super.dispose();
  }

  /// 主动刷新在线状态 + 10 秒内每秒轮询目标 SN 的在线状态
  Future<void> _startOnlineCheck() async {
    if (!mounted) return;
    final sn = widget.status.sn.isNotEmpty
        ? widget.status.sn
        : (widget.deviceInfo?.sn ?? '');
    if (sn.isEmpty) return;

    setState(() => _polling = true);
    // 立即拉一次，随后每秒轮询，共 10 次
    await _pollOnce(sn: sn);
    if (!mounted || _online) return;

    int elapsed = 0;
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      elapsed++;
      if (elapsed >= 10 || !mounted) {
        timer.cancel();
        if (mounted) setState(() => _polling = false);
        return;
      }
      await _pollOnce(sn: sn);
    });
  }

  /// 3.9 轻量轮询接口：一次返回当前家庭全部设备在线状态，按 SN 匹配目标设备
  Future<void> _pollOnce({required String sn}) async {
    try {
      final res = await DeviceService.getOnlineStatus();
      if (!mounted || _online || !res.isSuccess) return;
      final matched = res.items.where((d) => d.sn == sn);
      if (matched.any((d) => d.isOnline)) {
        _pollTimer?.cancel();
        _pollTimer = null;
        setState(() {
          _online = true;
          _polling = false;
        });
      }
    } catch (e) {
      print('[配网] 在线状态轮询异常: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final fail = widget.status.failure;
    return StatusBarStyle(
      child: Scaffold(
      backgroundColor: DeviceColors.bg,
      appBar: CircleTopBar(
        title: _isSuccess ? '配网成功' : '配网失败',
        showBack: false,
        inAppBar: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        child: Column(
          children: [
            const SizedBox(height: 16),
            if (_isSuccess) ...[
              _buildHero(),
              const SizedBox(height: 24),
              _buildOnlineStatusCard(),
              if (widget.bindErrorMessage != null) ...[
                const SizedBox(height: 12),
                _buildHintCard(
                  icon: Icons.warning_amber_rounded,
                  title: '设备尚未绑定',
                  body: '${widget.bindErrorMessage}\n设备已联网，可在设备列表中手动绑定。',
                  warn: true,
                ),
              ],
            ] else ...[
              if (fail.causes.isNotEmpty)
                _buildBulletCard(
                  title: '可能原因',
                  items: fail.causes,
                  icon: Icons.help_outline,
                  iconColor: DeviceColors.warnInk,
                ),
              if (fail.tips.isNotEmpty) ...[
                const SizedBox(height: 12),
                _buildBulletCard(
                  title: '排查建议',
                  items: fail.tips,
                  icon: Icons.lightbulb_outline,
                  iconColor: DeviceColors.success,
                  numbered: true,
                ),
              ],
              const SizedBox(height: 12),
              const _WifiTipBar(),
            ],
            const SizedBox(height: 24),
            if (widget.deviceInfo != null) _buildDeviceCard(),
            const SizedBox(height: 28),
            _buildActions(context),
          ],
        ),
      ),
      ),
    );
  }

  /// 成功态在线状态卡：轮询中 / 已在线 / 10 秒仍未上报
  Widget _buildOnlineStatusCard() {
    if (_online) {
      return _buildHintCard(
        icon: Icons.check_circle_outline,
        title: '设备已在线',
        body: '设备已连接到云端，可以开始正常工作。',
      );
    }
    if (_polling) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: DeviceColors.cardDecoration(),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: DeviceColors.brand,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('设备已联网',
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: DeviceColors.brand)),
                  const SizedBox(height: 4),
                  const Text('正在确认设备上线状态，请稍候…',
                      style: TextStyle(
                          fontSize: 13, color: DeviceColors.sub, height: 1.45)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return _buildHintCard(
      icon: Icons.schedule,
      title: '设备已联网',
      body: '云端上线可能有短暂延迟，可在设备列表查看最新状态。',
    );
  }

  /// 成功态顶部图标 + 主标题
  Widget _buildHero() {
    return Column(
      children: [
        Container(
          width: 92,
          height: 92,
          decoration: BoxDecoration(
            color: DeviceColors.successBg,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(Icons.check_rounded, size: 46, color: DeviceColors.success),
        ),
        const SizedBox(height: 18),
        const Text(
          '配网成功',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: DeviceColors.ink,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  /// 单条提示卡（状态说明 / 绑定警告）
  Widget _buildHintCard({
    required IconData icon,
    required String title,
    required String body,
    bool warn = false,
  }) {
    final accent = warn ? DeviceColors.warnInk : DeviceColors.brand;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: DeviceColors.cardDecoration(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: accent)),
                const SizedBox(height: 4),
                Text(body,
                    style: const TextStyle(
                        fontSize: 13,
                        color: DeviceColors.sub,
                        height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 带圆点/序号列表的卡片（可能原因 / 排查建议）
  Widget _buildBulletCard({
    required String title,
    required List<String> items,
    required IconData icon,
    required Color iconColor,
    bool numbered = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: DeviceColors.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: DeviceColors.ink)),
            ],
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    numbered ? '${i + 1}' : '·',
                    style: TextStyle(
                      fontSize: numbered ? 11 : 16,
                      fontWeight: FontWeight.w700,
                      color: iconColor,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      items[i],
                      style: const TextStyle(
                          fontSize: 13,
                          color: DeviceColors.ink,
                          height: 1.45),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// 设备信息卡
  Widget _buildDeviceCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: DeviceColors.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('设备信息',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: DeviceColors.ink)),
          const Divider(height: 18, color: DeviceColors.divider),
          _infoRow('设备 SN', widget.deviceInfo!.sn),
          _infoRow('型号', _deviceTypeLabel(widget.deviceInfo!.model)),
          _infoRow('固件版本', widget.deviceInfo!.fwVer),
          if (_isSuccess) _infoRow('IP 地址', widget.status.ip),
        ],
      ),
    );
  }

  String _deviceTypeLabel(String model) {
    switch (model.toLowerCase()) {
      case 'waterer':
        return '饮水机';
      case 'feeder':
        return '喂食器';
      case 'litterbox':
        return '猫砂盆';
      default:
        return model.isEmpty ? '未知' : model;
    }
  }

  /// 底部操作按钮
  Widget _buildActions(BuildContext context) {
    if (_isSuccess) {
      return SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton.icon(
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          icon: const Icon(Icons.home_outlined, size: 18),
          label: const Text('返回首页',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          style: FilledButton.styleFrom(
            backgroundColor: DeviceColors.brand,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24)),
          ),
        ),
      );
    }
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重新配网',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            style: FilledButton.styleFrom(
              backgroundColor: DeviceColors.brand,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          style: TextButton.styleFrom(foregroundColor: DeviceColors.sub),
          child: const Text('返回首页'),
        ),
      ],
    );
  }

  /// 信息行（label: value 左右布局）
  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: DeviceColors.sub, fontSize: 13)),
          Flexible(
            child: Text(value,
                style: const TextStyle(fontSize: 13, color: DeviceColors.ink),
                textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}

/// 底部 2.4GHz 提示条
class _WifiTipBar extends StatelessWidget {
  const _WifiTipBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: DeviceColors.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi, size: 17, color: DeviceColors.brand),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '仅支持 2.4GHz WiFi（WPA2-PSK）',
              style: TextStyle(fontSize: 12.5, color: DeviceColors.sub),
            ),
          ),
        ],
      ),
    );
  }
}
