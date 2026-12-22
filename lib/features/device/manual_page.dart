import 'package:flutter/material.dart';

import 'device_theme.dart';
import 'match_page.dart';

class ManualPage extends StatelessWidget {
  const ManualPage({super.key});

  @override
  Widget build(BuildContext context) {
    final deviceItems = [
      {'img': 'assets/images/device/device1.png', 'title': '智能猫砂盆 Smart'},
      {'img': 'assets/images/device/device2.png', 'title': '智能猫砂盆 Smart'},
      {'img': 'assets/images/device/device3.png', 'title': '智能猫砂盆 Smart'},
      {'img': 'assets/images/device/device1.png', 'title': '智能猫砂盆 Smart'},
    ];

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
            const Text('全自动扫描厕所',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: DeviceColors.ink)),
            const SizedBox(height: 12),
            _grid(deviceItems),
            const SizedBox(height: 18),
            const Text('智能饮水机',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: DeviceColors.ink)),
            const SizedBox(height: 12),
            _grid(deviceItems),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<Map<String, String>> items) {
    return GridView.count(
      crossAxisCount: 2,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.25,
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      children: items
          .map((it) => _DeviceCard(image: it['img']!, title: it['title']!))
          .toList(),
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
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MatchPage()),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 图片区随网格单元高度自适应伸缩，避免固定 88 高在小屏上撑出底部
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  color: DeviceColors.cardBg,
                  width: double.infinity,
                  alignment: Alignment.center,
                  child: Image.asset(image, fit: BoxFit.contain),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: DeviceColors.ink)),
          ],
        ),
      ),
    );
  }
}
