import 'package:flutter/material.dart';

import '../../core/device/device_service.dart';
import '../../core/device/home_device.dart';
import 'device_theme.dart';

/// 设备详情页
class DeviceDetailPage extends StatefulWidget {
  final int homeDeviceId;
  final String? initialTitle;

  const DeviceDetailPage({
    super.key,
    required this.homeDeviceId,
    this.initialTitle,
  });

  @override
  State<DeviceDetailPage> createState() => _DeviceDetailPageState();
}

class _DeviceDetailPageState extends State<DeviceDetailPage> {
  HomeDevice? _device;
  bool _loading = true;
  String? _error;
  List<DeviceDataPoint> _latestData = [];
  bool _controlling = false;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await DeviceService.getDeviceDetail(
      id: widget.homeDeviceId,
    );

    if (!mounted) return;

    setState(() {
      _loading = false;
      if (result.isSuccess) {
        _device = result.device;
      } else {
        _error = result.message;
      }
    });

    // 加载最新数据
    if (result.isSuccess && result.device?.hasSn == true) {
      _loadLatestData();
    }
  }

  Future<void> _loadLatestData() async {
    final result = await DeviceService.getLatestData(
      homeDeviceId: widget.homeDeviceId,
    );
    if (!mounted) return;
    if (result.isSuccess) {
      setState(() => _latestData = result.data);
    }
  }

  Future<void> _sendCommand(String command,
      {Map<String, dynamic>? params}) async {
    setState(() => _controlling = true);

    final result = await DeviceService.sendCommand(
      homeDeviceId: widget.homeDeviceId,
      command: command,
      params: params,
    );

    if (!mounted) return;

    setState(() => _controlling = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor:
            result.isSuccess ? DeviceColors.success : DeviceColors.error,
        content: Text(result.isSuccess ? '指令已下发' : result.message),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DeviceColors.bg,
      appBar: AppBar(
        title: Text(
          _device?.displayName ?? widget.initialTitle ?? '设备详情',
        ),
        backgroundColor: DeviceColors.bg,
        foregroundColor: DeviceColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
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
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          color: DeviceColors.brand,
          strokeWidth: 2.4,
        ),
      );
    }
    if (_error != null && _device == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: DeviceColors.faint),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: DeviceColors.sub),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadDetail,
              style: ElevatedButton.styleFrom(
                backgroundColor: DeviceColors.brand,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_device == null) {
      return const Center(
        child: Text('设备信息为空',
            style: TextStyle(fontSize: 13, color: DeviceColors.sub)),
      );
    }

    return RefreshIndicator(
      color: DeviceColors.brand,
      onRefresh: () async {
        await _loadDetail();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoCard(),
            const SizedBox(height: 14),
            if (_device!.hasSn) _buildStatusCard(),
            if (_device!.hasSn) const SizedBox(height: 14),
            if (_device!.hasSn) _buildControlCard(),
            if (_device!.hasSn && _latestData.isNotEmpty) ...[
              const SizedBox(height: 14),
              _buildDataCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: DeviceColors.cardDecoration(),
      child: child,
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: DeviceColors.ink,
      ),
    );
  }

  Widget _buildInfoCard() {
    final d = _device!;
    final placeholder = Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: DeviceColors.cardBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Icon(Icons.devices, size: 36, color: DeviceColors.sub),
    );
    return _card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 设备图片
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: d.deviceImglogo?.isNotEmpty == true
                ? Image.network(
                    d.deviceImglogo!,
                    width: 76,
                    height: 76,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  )
                : placeholder,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.displayName,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: DeviceColors.ink),
                ),
                const SizedBox(height: 4),
                if (d.deviceTitle != null && d.deviceTitle != d.alias)
                  Text(
                    d.deviceTitle!,
                    style: const TextStyle(
                        fontSize: 12, color: DeviceColors.sub),
                  ),
                const SizedBox(height: 8),
                _buildInfoRow('型号', d.deviceModel ?? '-'),
                _buildInfoRow('房间', d.room ?? '-'),
                _buildInfoRow('SN', d.sn ?? '未绑定'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: DeviceColors.sub)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12, color: DeviceColors.ink),
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    final d = _device!;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('设备状态'),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: d.isOnline
                      ? DeviceColors.successBg
                      : DeviceColors.warnBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: d.isOnline
                            ? DeviceColors.success
                            : DeviceColors.warnInk,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      d.isOnline ? '在线' : '离线',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: d.isOnline
                            ? DeviceColors.success
                            : DeviceColors.warnInk,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (d.iotFirmwareVer != null)
                Text(
                  '固件 v${d.iotFirmwareVer}',
                  style:
                      const TextStyle(fontSize: 12, color: DeviceColors.sub),
                ),
            ],
          ),
          if (d.iotLastOnline != null) ...[
            const SizedBox(height: 10),
            Text(
              '最后在线：${d.iotLastOnline}',
              style: const TextStyle(fontSize: 12, color: DeviceColors.faint),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildControlCard() {
    final actions = DeviceService.getActionsForType(_device!.deviceType);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('设备控制'),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildControlButton(
                label: actions.actionLabel,
                icon: Icons.play_circle_fill,
                onPressed: _device!.isOnline
                    ? () => _sendCommand(actions.actionCommand,
                        params: actions.actionParams)
                    : null,
                loading: _controlling,
              ),
              _buildControlButton(
                label: '详情',
                icon: Icons.info_outline,
                onPressed: () => _sendCommand('status'),
                loading: _controlling,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildControlButton({
    required String label,
    required IconData icon,
    VoidCallback? onPressed,
    bool loading = false,
  }) {
    return Column(
      children: [
        SizedBox(
          width: 64,
          height: 64,
          child: ElevatedButton(
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: DeviceColors.brand,
              disabledBackgroundColor: const Color(0xFFD9CBD2),
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              padding: EdgeInsets.zero,
            ),
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Icon(icon, color: Colors.white, size: 28),
          ),
        ),
        const SizedBox(height: 8),
        Text(label,
            style: const TextStyle(fontSize: 12, color: DeviceColors.ink)),
      ],
    );
  }

  Widget _buildDataCard() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('最新数据'),
          const SizedBox(height: 10),
          ..._latestData.map((dp) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(dp.metric,
                          style: const TextStyle(
                              fontSize: 12, color: DeviceColors.sub)),
                    ),
                    Text(dp.value,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: DeviceColors.ink)),
                    const Spacer(),
                    Text(dp.timestamp,
                        style: const TextStyle(
                            fontSize: 11, color: DeviceColors.faint)),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}
