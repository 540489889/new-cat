import 'package:package_info_plus/package_info_plus.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../config/api_config.dart';
import '../../core/router/app_router.dart';
import '../../features/legal/legal_page.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 关于我们（对齐参考项目 f-cat 的 about_us.dart）：
/// Logo + 应用名 + slogan + 版本号 + 协议/隐私/公司信息外链 + 版权信息。
///
/// 长按列表中的「版本号」行弹出「版本信息」，其中包含 Shorebird 热更新验证标记
/// [AboutUsPage.patchTag]（仅用于确认补丁是否下发成功，不在页面直接展示）。
class AboutUsPage extends StatefulWidget {
  const AboutUsPage({super.key});

  /// 热更新验证标记：不直接显示在页面上，只在长按「版本号」行弹出的对话框里出现。
  /// 每次打补丁改这里的值（v1 -> v2 -> v3...），重启 App 两次后看弹窗是否变化，
  /// 即可确认 Shorebird 补丁是否真的下发到了设备。
  /// 注意：基础包里是本值，只有补丁包里改过，才能证明补丁真的生效。
  static const String patchTag = '补丁测试 v1';

  @override
  State<AboutUsPage> createState() => _AboutUsPageState();
}

class _AboutUsPageState extends State<AboutUsPage> {
  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _divider = Color(0x66F1EAE4);
  static const Color _brand = Color(0xFF7F6370);

  String _version = '';
  String _buildNumber = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version;
        _buildNumber = info.buildNumber;
      });
    } catch (_) {
      // 读取失败保持占位符
    }
  }

  /// 完整版本号：展示为 1.0.0.2（version.buildNumber，以点号拼接）
  String get _fullVersion {
    if (_version.isEmpty) return '—';
    return _buildNumber.isEmpty ? _version : '$_version.$_buildNumber';
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        body: Column(
          children: [
            const CircleTopBar(title: '关于我们'),
            // 内容区：可滚动，不占满时也不影响底部版权位置
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
                children: [
                  // Logo：图片自带透明圆角，直接展示（不加白色底衬托）
                  Center(
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 88,
                      height: 88,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Center(
                    child: Text('只创宠物',
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: _ink)),
                  ),
                  const SizedBox(height: 6),
                  const Center(
                    child: Text('用心陪伴每一只宠物',
                        style: TextStyle(fontSize: 12, color: _sub)),
                  ),
                  const SizedBox(height: 20),
                  // 协议与公司信息
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        _LinkRow(
                          title: '用户协议',
                          onTap: () =>
                              _open(context, ApiConfig.userAgreementUrl),
                        ),
                        Container(height: 1, color: _divider),
                        _LinkRow(
                          title: '隐私政策',
                          onTap: () => _open(context, ApiConfig.privacyUrl),
                        ),
                        Container(height: 1, color: _divider),
                        _LinkRow(
                          title: '增值服务协议',
                          onTap: () => Navigator.of(context)
                              .pushNamed(AppRoutes.valueAddedAgreement),
                        ),
                        // 「公司信息」入口暂时隐藏，恢复时把下面的 3 行取消注释即可
                        // Container(height: 1, color: _divider),
                        // _LinkRow(
                        //   title: '公司信息',
                        //   onTap: () => _open(context, ApiConfig.companyUrl),
                        // ),
                        Container(height: 1, color: _divider),
                        _LinkRow(
                          title: '版本号',
                          trailing: _fullVersion,
                          onTap: () {},
                          onLongPress: _showVersionInfo,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // 版权信息：固定在页面底部（不随内容滚动）
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 20),
                child: const Text(
                  'Copyright@2016-2026\n只创（南京）智能科技有限公司 版权所有',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: _sub, height: 1.6),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 长按「版本号」行弹出的版本信息（含热更新标记，用于验证补丁是否下发成功）
  void _showVersionInfo() {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.32),
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 56),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                      color: _brand,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '版本信息',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: _ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _infoLine('版本号', _fullVersion),
              const SizedBox(height: 12),
              _infoLine('补丁标记', AboutUsPage.patchTag),
              const SizedBox(height: 22),
              SizedBox(
                height: 42,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: _brand,
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21)),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    '知道了',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹窗里的一行：左标签 + 右值
  Widget _infoLine(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 68,
          child: Text(label,
              style: const TextStyle(fontSize: 13.5, color: _sub)),
        ),
        Expanded(
          child: Text(value,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w500, color: _ink)),
        ),
      ],
    );
  }

  /// 协议、公司信息都走应用内静态页。
  Future<void> _open(BuildContext context, String url) =>
      openInAppLink(context, url);
}

class _LinkRow extends StatelessWidget {
  final String title;
  final String? trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _LinkRow({
    required this.title,
    this.trailing,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 15, color: _AboutUsPageState._ink)),
            const Spacer(),
            if (trailing != null) ...[
              Text(trailing!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: _AboutUsPageState._sub,
                  )),
              const SizedBox(width: 6),
            ],
            const Icon(Icons.chevron_right,
                size: 16, color: _AboutUsPageState._sub),
          ],
        ),
      ),
    );
  }
}
