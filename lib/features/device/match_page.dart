import 'package:flutter/material.dart';

import 'device_theme.dart';
import 'scan_page.dart';

class MatchPage extends StatefulWidget {
  const MatchPage({super.key, this.deviceImage, this.deviceName});

  /// 用户在手动连接页选中的设备图片与名称（为空时展示通用占位图标）
  final String? deviceImage;
  final String? deviceName;

  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
      backgroundColor: DeviceColors.bg,
      // 小屏/矮屏可滚动，避免底部按钮区域 bottom overflowed
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 24,
              ),
              child: IntrinsicHeight(
                child: Column(
                  children: [
            Container(
              height: 220,
              width: double.infinity,
              decoration: BoxDecoration(
                color: DeviceColors.soft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: DeviceColors.divider),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: widget.deviceImage == null
                          ? const Center(
                              child: Icon(Icons.touch_app_outlined,
                                  size: 46, color: DeviceColors.sub),
                            )
                          : Center(
                              child: Image.asset(
                                widget.deviceImage!,
                                fit: BoxFit.contain,
                              ),
                            ),
                    ),
                  ),
                  if (widget.deviceName != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Text(
                        widget.deviceName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: DeviceColors.ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            const Align(
              alignment: Alignment.centerLeft,
              child: Text('1、确保设备已接通电源。',
                  style: TextStyle(
                      fontSize: 14, color: DeviceColors.ink, height: 1.5)),
            ),
            const SizedBox(height: 8),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('2、长按设备底部的配网键 3 秒，听到提示音后松开。',
                  style: TextStyle(
                      fontSize: 14, color: DeviceColors.ink, height: 1.5)),
            ),
            const SizedBox(height: 8),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('3、确认指示灯开始蓝色闪烁，设备已进入配网状态。',
                  style: TextStyle(
                      fontSize: 14, color: DeviceColors.ink, height: 1.5)),
            ),

            const Spacer(),

            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Checkbox(
                  value: _confirmed,
                  activeColor: DeviceColors.brand,
                  side: const BorderSide(color: DeviceColors.faint),
                  onChanged: (v) => setState(() => _confirmed = v ?? false),
                ),
                const SizedBox(width: 6),
                const Text('已确认上述操作',
                    style: TextStyle(color: DeviceColors.ink)),
              ],
            ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _confirmed
                    ? () {
                        // 跳转到 BLE 扫描页面
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ScanPage()),
                        );
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: DeviceColors.brand,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFFD9CBD2),
                  disabledForegroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('下一步',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),

                  const SizedBox(height: 12),
                ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
