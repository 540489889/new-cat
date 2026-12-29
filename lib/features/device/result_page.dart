import 'package:flutter/material.dart';

import '../../core/device/device_info.dart';
import '../../core/device/provision_status.dart';
import 'device_theme.dart';

/// 配网结果页面
///
/// 展示配网最终结果：
/// - 成功：显示对勾、设备 IP、设备信息，提供「返回首页」按钮
/// - 失败：显示错误图标、失败原因、设备信息，提供「重新配网」和「返回首页」按钮
///
/// 该页面通过 pushReplacement 进入，无法通过返回键回到配网页面。
/// 设备绑定在收到有效配网结果时触发，此处不再绑定。
class ResultPage extends StatelessWidget {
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

  bool get _isSuccess =>
      status.type == ProvisionStatusType.wifiConnected ||
      status.type == ProvisionStatusType.provisioningComplete;

  String get _failureText => status.type == ProvisionStatusType.unconfirmed
      ? (status.reason ?? status.failReasonText)
      : status.failReasonText;

  @override
  Widget build(BuildContext context) {
    final accent = _isSuccess ? DeviceColors.success : DeviceColors.error;
    return Scaffold(
      backgroundColor: DeviceColors.bg,
      appBar: AppBar(
        title: Text(_isSuccess ? '配网成功' : '配网失败'),
        backgroundColor: DeviceColors.bg,
        foregroundColor: DeviceColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: DeviceColors.ink,
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 大图标（成功绿 / 失败红，圆形浅底承托）
              Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  color: _isSuccess ? DeviceColors.successBg : DeviceColors.errorBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  _isSuccess ? Icons.check_rounded : Icons.close_rounded,
                  size: 54,
                  color: accent,
                ),
              ),
              const SizedBox(height: 22),

              // 主标题
              Text(
                _isSuccess ? '设备配网成功！' : '配网失败',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: DeviceColors.ink,
                ),
              ),
              const SizedBox(height: 10),

              // 描述文字
              if (_isSuccess) ...[
                const Text(
                  '设备已连接到 WiFi，即将开始正常工作',
                  style: TextStyle(fontSize: 14, color: DeviceColors.sub),
                  textAlign: TextAlign.center,
                ),
                // 绑定失败警告
                if (bindErrorMessage != null) ...[
                  const SizedBox(height: 16),
                  _noticeBox(
                    bg: DeviceColors.warnBg,
                    border: const Color(0xFFF3DFC6),
                    icon: Icons.warning_amber_rounded,
                    iconColor: DeviceColors.warnInk,
                    title: '设备绑定失败',
                    body: bindErrorMessage!,
                    tip: '设备已联网，但未绑定到家庭。请在设备列表中手动绑定。',
                  ),
                ],
              ] else ...[
                _noticeBox(
                  bg: DeviceColors.warnBg,
                  border: const Color(0xFFF3DFC6),
                  icon: Icons.error_outline,
                  iconColor: DeviceColors.warnInk,
                  body: _failureText,
                ),
              ],
              const SizedBox(height: 28),

              // 详细信息卡片
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: DeviceColors.cardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('详细信息',
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            color: DeviceColors.ink)),
                    const Divider(height: 20, color: DeviceColors.divider),
                    if (deviceInfo != null) ...[
                      _infoRow('设备 SN', deviceInfo!.sn),
                      _infoRow('型号',
                          deviceInfo!.model == 'waterer' ? '饮水机' : deviceInfo!.model),
                      _infoRow('固件版本', deviceInfo!.fwVer),
                    ],
                    if (_isSuccess) ...[
                      _infoRow('IP 地址', status.ip),
                    ] else if (status.type != ProvisionStatusType.unconfirmed &&
                        status.reason != null) ...[
                      _infoRow('错误码', status.reason!),
                      const SizedBox(height: 8),
                      const Text(
                        '设备支持 2.4GHz WiFi (WPA2-PSK)\n'
                        '请确保使用正确的网络和密码',
                        style: TextStyle(
                            fontSize: 12, color: DeviceColors.sub, height: 1.5),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // 操作按钮
              if (_isSuccess)
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () =>
                        Navigator.of(context).popUntil((r) => r.isFirst),
                    icon: const Icon(Icons.home_outlined, size: 18),
                    label: const Text('返回首页',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DeviceColors.brand,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                )
              else ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重新配网',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    style: FilledButton.styleFrom(
                      backgroundColor: DeviceColors.brand,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  style: TextButton.styleFrom(
                    foregroundColor: DeviceColors.sub,
                  ),
                  child: const Text('返回首页'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _noticeBox({
    required Color bg,
    required Color border,
    required IconData icon,
    required Color iconColor,
    String? title,
    required String body,
    String? tip,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: DeviceColors.warnInk,
                          fontSize: 14)),
                  const SizedBox(height: 4),
                ],
                Text(body,
                    style: const TextStyle(
                        fontSize: 13,
                        color: DeviceColors.ink,
                        height: 1.5)),
                if (tip != null) ...[
                  const SizedBox(height: 4),
                  Text(tip,
                      style: const TextStyle(
                          fontSize: 12,
                          color: DeviceColors.warnInk,
                          height: 1.4)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 构建信息行（label: value 左右布局）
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
