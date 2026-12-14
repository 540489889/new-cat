import 'package:tdesign_flutter/tdesign_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../config/api_config.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 静态 H5 地址 → 应用内页面路由。命中则用内置页打开，否则仍走系统浏览器。
const Map<String, ({String route, String title})> _inAppPages = {
  ApiConfig.userAgreementUrl: (route: AppRoutes.userAgreement, title: '用户协议'),
  ApiConfig.privacyUrl: (route: AppRoutes.privacyPolicy, title: '隐私政策'),
  ApiConfig.companyUrl: (route: AppRoutes.companyInfo, title: '公司信息'),
};

/// 统一的静态页打开入口：
/// - 用户协议 / 隐私政策 / 公司信息 → 应用内 [LegalPage]（不进系统浏览器）
/// - 其它未登记的外链 → 系统浏览器
Future<void> openInAppLink(BuildContext context, String url) async {
  final page = _inAppPages[url];
  if (page != null) {
    Navigator.of(context).pushNamed(page.route);
    return;
  }
  final ok = await launchUrl(
    Uri.parse(url),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    TToast.showText('打开失败：$url', context: context);
  }
}

/// 应用内静态页：用内置 WebView 加载 H5（协议、公司信息等），避免跳外部浏览器。
class LegalPage extends StatefulWidget {
  const LegalPage({super.key, required this.title, required this.url});

  final String title;
  final String url;

  @override
  State<LegalPage> createState() => _LegalPageState();
}

class _LegalPageState extends State<LegalPage> {
  static const Color _bg = Color(0xFFF7F2ED);

  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.disabled)
    ..setBackgroundColor(_bg)
    ..setNavigationDelegate(
      NavigationDelegate(
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress / 100);
        },
        onPageStarted: (_) {
          if (!mounted) return;
          setState(() {
            _failed = false;
            _progress = 0;
          });
        },
        onPageFinished: (_) {
          if (!mounted) return;
          setState(() => _progress = 1);
        },
        onWebResourceError: (error) {
          // 主文档加载失败才提示；子资源失败（图片等）忽略
          if (error.isForMainFrame == false) return;
          if (!mounted) return;
          setState(() => _failed = true);
        },
      ),
    )
    ..loadRequest(Uri.parse(widget.url));

  double _progress = 0;
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: TNavBar(
          title: Text(widget.title),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: Stack(
          children: [
            if (_failed)
              _FailedView(
                onRetry: () {
                  setState(() => _failed = false);
                  _controller.loadRequest(Uri.parse(widget.url));
                },
                onExternal: () => launchUrl(
                  Uri.parse(widget.url),
                  mode: LaunchMode.externalApplication,
                ),
              )
            else
              WebViewWidget(controller: _controller),
            // 加载进度：细线，读完自动消失
            if (!_failed && _progress < 1)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(
                  value: _progress == 0 ? null : _progress,
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FailedView extends StatelessWidget {
  const _FailedView({required this.onRetry, required this.onExternal});

  final VoidCallback onRetry;
  final VoidCallback onExternal;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded,
                size: 40, color: Color(0xFFA89EA2)),
            const SizedBox(height: 12),
            const Text('页面加载失败，请检查网络后重试',
                style: TextStyle(fontSize: 14, color: Color(0xFF8C7F85))),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TButton(
                  variant: TButtonVariant.outline,
                  colorPreset: TButtonColorPreset.primary,
                  size: TButtonSize.small,
                  shape: TButtonShape.round,
                  onPressed: onExternal,
                  child: const Text('浏览器打开'),
                ),
                const SizedBox(width: 12),
                TButton(
                  colorPreset: TButtonColorPreset.primary,
                  size: TButtonSize.small,
                  shape: TButtonShape.round,
                  onPressed: onRetry,
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
