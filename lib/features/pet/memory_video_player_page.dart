import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/media/gallery_saver.dart';

/// 真实回忆视频播放页：黑底全屏，用 media_kit 播放（与首页同一套播放器，
/// 首页能播这里就能播）。带声音、默认播放控件，点左上角关闭返回。
class MemoryVideoPlayerPage extends StatefulWidget {
  const MemoryVideoPlayerPage({
    super.key,
    required this.url,
    this.onRefreshUrl,
  });

  final String url;

  /// 临时播放地址过期/加载失败时重新获取地址的回调（可选）。
  /// 返回 null 或空串表示重新获取失败；不传则不展示重试按钮。
  final Future<String?> Function()? onRefreshUrl;

  @override
  State<MemoryVideoPlayerPage> createState() => _MemoryVideoPlayerPageState();
}

class _MemoryVideoPlayerPageState extends State<MemoryVideoPlayerPage> {
  Player? _player;
  VideoController? _controller;
  bool _failed = false;
  bool _retrying = false;

  /// 当前实际播放地址（重试换地址后会更新），保存到相册按它下载
  late String _currentUrl = widget.url;

  /// 正在保存视频到相册
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _open(widget.url);
  }

  /// 播放地址过期/403 失败后：重新换取临时地址并重建播放器
  Future<void> _retry() async {
    final refresh = widget.onRefreshUrl;
    if (refresh == null || _retrying) return;
    setState(() {
      _retrying = true;
      _failed = false;
    });
    final newUrl = await refresh();
    if (!mounted) return;
    if (newUrl == null || newUrl.isEmpty) {
      setState(() {
        _retrying = false;
        _failed = true;
      });
      return;
    }
    final old = _player;
    _player = null;
    _controller = null;
    setState(() => _retrying = false);
    try {
      await old?.dispose();
    } catch (e) {
      debugPrint('[MemoryVideo] dispose old failed: $e');
    }
    if (!mounted) return;
    _open(newUrl);
  }

  Future<void> _open(String url) async {
    _currentUrl = url;
    try {
      final player = Player();
      final controller = VideoController(player);
      _player = player;
      _controller = controller;
      player.stream.error.listen((e) {
        debugPrint('[MemoryVideo] error: $e');
        if (mounted) setState(() => _failed = true);
      });
      await player.open(Media(url));
      await player.play();
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('[MemoryVideo] init failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  /// 下载当前视频并保存到相册
  Future<void> _saveVideo() async {
    if (_saving) return;
    final url = _currentUrl.trim();
    if (url.isEmpty) return;
    setState(() => _saving = true);
    final res = await GallerySaver.saveVideoUrl(url);
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.success) {
      TToast.showSuccess('已保存到相册', context: context);
    } else {
      TToast.showText(res.message, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final canRetry = widget.onRefreshUrl != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: controller == null || _failed
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _failed
                                ? (_retrying ? '正在重新获取播放地址…' : '视频加载失败')
                                : '加载中…',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.white70,
                            ),
                          ),
                          if (_failed && canRetry && !_retrying) ...[
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: _retry,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x33FFFFFF),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  '点击重试',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Video(
                      controller: controller,
                      fit: BoxFit.contain,
                      wakelock: true,
                    ),
            ),
            // 必须用 Positioned 占位：Stack 尺寸由非定位子组件决定，
            // 若 SafeArea(Row) 直接作为非定位子组件，Stack 会被压成按钮行高度（约 60），
            // 整个播放区就缩在页面顶部一小条里
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        margin: const EdgeInsets.all(12),
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0x66000000),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_back_ios_new,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const Spacer(),
                    // 保存视频到相册
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _saving ? null : _saveVideo,
                      child: Container(
                        margin: const EdgeInsets.all(12),
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0x66000000),
                          shape: BoxShape.circle,
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.download_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
