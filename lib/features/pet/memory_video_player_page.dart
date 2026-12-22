import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 真实回忆视频播放页：黑底全屏，用 media_kit 播放（与首页同一套播放器，
/// 首页能播这里就能播）。带声音、默认播放控件，点左上角关闭返回。
class MemoryVideoPlayerPage extends StatefulWidget {
  const MemoryVideoPlayerPage({super.key, required this.url});

  final String url;

  @override
  State<MemoryVideoPlayerPage> createState() => _MemoryVideoPlayerPageState();
}

class _MemoryVideoPlayerPageState extends State<MemoryVideoPlayerPage> {
  Player? _player;
  VideoController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final player = Player();
      final controller = VideoController(player);
      _player = player;
      _controller = controller;
      // 播放错误（地址失效 / 编码不支持）时给出提示，避免一直黑屏
      player.stream.error.listen((e) {
        debugPrint('[MemoryVideo] error: $e');
        if (mounted) setState(() => _failed = true);
      });
      await player.open(Media(widget.url));
      await player.play();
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

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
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
                      child: Text(
                        _failed ? '视频加载失败' : '加载中…',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                    )
                  : Video(
                      controller: controller,
                      fit: BoxFit.contain,
                      wakelock: true,
                    ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: GestureDetector(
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}
