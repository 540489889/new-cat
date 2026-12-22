import 'package:flutter/material.dart';

import 'device_theme.dart';
import 'match_page.dart';

class ManualPage extends StatelessWidget {
  const ManualPage({super.key});

  /// 每个品类只展示一款设备（同型号只保留一个，不再重复堆叠演示卡片）。
  static const List<
      ({String category, String img, String title})> _devices = [
    (
      category: '智能猫砂盆',
      img: 'assets/images/device/device1.png',
      title: '智能猫砂盆 Smart',
    ),
    (
      category: '智能喂食器',
      img: 'assets/images/device/device2.png',
      title: '智能喂食器 Smart',
    ),
    (
      category: '智能饮水机',
      img: 'assets/images/device/device3.png',
      title: 'JOLIPAW 智能饮水机',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DeviceColors.bg,
      appBar: AppBar(
        backgroundColor: DeviceColors.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_left,
              color: DeviceColors.ink, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        centerTitle: true,
        title: const Text('手动连接',
            style: TextStyle(
                color: DeviceColors.ink,
                fontSize: 17,
                fontWeight: FontWeight.w600)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < _devices.length; i++) ...[
              if (i > 0) const SizedBox(height: 18),
              Text(_devices[i].category,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: DeviceColors.ink)),
              const SizedBox(height: 12),
              _DeviceCard(image: _devices[i].img, title: _devices[i].title),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final String image;
  final String title;

  const _DeviceCard({required this.image, required this.title});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                MatchPage(deviceImage: image, deviceName: title),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
                color: Colors.black12.withValues(alpha: 0.03),
                blurRadius: 6,
                spreadRadius: 1),
          ],
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                color: DeviceColors.cardBg,
                width: 72,
                height: 72,
                alignment: Alignment.center,
                child: Image.asset(image, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: DeviceColors.ink,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: DeviceColors.sub),
          ],
        ),
      ),
    );
  }
}
