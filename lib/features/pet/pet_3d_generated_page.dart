import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'pet_3d_generation_page.dart';

/// 3D 形象结果页（参考 f-cat 的 three.dart），用品牌紫配色。
/// 若详情接口 `petUserShow` 带视频地址，则卡片内直接循环播放展示视频。
class Pet3DGeneratedPage extends StatefulWidget {
  /// 「重新生成」按钮开关：当前先隐藏，后续需要时改回 true 即可。
  static const bool _showRegenerateButton = false;

  final String? imageUrl;
  final String? videoUrl;
  final VoidCallback? onRegeneratePressed;

  const Pet3DGeneratedPage({
    super.key,
    this.imageUrl,
    this.videoUrl,
    this.onRegeneratePressed,
  });

  @override
  State<Pet3DGeneratedPage> createState() => _Pet3DGeneratedPageState();
}

class _Pet3DGeneratedPageState extends State<Pet3DGeneratedPage> {
  Player? _player;
  VideoController? _controller;
  bool _videoFailed = false;

  String get _videoUrl => widget.videoUrl?.trim() ?? '';

  @override
  void initState() {
    super.initState();
    if (_videoUrl.isNotEmpty) _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      final player = Player();
      final controller = VideoController(player);
      _player = player;
      _controller = controller;
      player.stream.error.listen((e) {
        debugPrint('[Pet3DShow] video error: $e');
        if (mounted) setState(() => _videoFailed = true);
      });
      // 静音循环播放展示视频
      await player.setVolume(0);
      await player.open(Media(_videoUrl));
      await player.play();
      // 播放完成后回到开头继续播放（单条循环）
      player.stream.completed.listen((completed) {
        if (completed && mounted && _player != null) {
          _player!.seek(Duration.zero);
          _player!.play();
        }
      });
    } catch (e) {
      debugPrint('[Pet3DShow] initPlayer failed: $e');
      if (mounted) setState(() => _videoFailed = true);
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canPlayVideo = _videoUrl.isNotEmpty && !_videoFailed;
    return Scaffold(
      backgroundColor: const Color(0xFFF7F6F7),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 顶部导航：圆形返回 + 居中标题（与 3D 生成页同一套样式）
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                              color: Color(0x14000000),
                              blurRadius: 8,
                              offset: Offset(0, 2)),
                        ],
                      ),
                      child: const Icon(Icons.keyboard_arrow_left,
                          color: Color(0xFF222222), size: 28),
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text('生成专属形象',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF222222))),
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF000000).withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _defaultImage(),
                        if (widget.imageUrl != null &&
                            widget.imageUrl!.isNotEmpty)
                          Image.network(
                            widget.imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const SizedBox.shrink(),
                          ),
                        if (canPlayVideo && _controller != null)
                          Video(
                            controller: _controller!,
                            fit: BoxFit.cover,
                            controls: null,
                            wakelock: false,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 34),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  Text(
                    '宠物的专属 3D 形象已生成',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF222222)),
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (Pet3DGeneratedPage._showRegenerateButton)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: GestureDetector(
                    onTap: widget.onRegeneratePressed ??
                        () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Pet3DGenerationPage(
                              petImageUrl: widget.imageUrl,
                            ),
                          ),
                        ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF8E6B84),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: const Center(
                        child: Text(
                          '重新生成',
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 22),
          ],
        ),
      ),
    );
  }

  Widget _defaultImage() {
    return Container(
      color: const Color(0xFFF6ECEF),
      child: Image.asset('assets/images/pet_avatar.png', fit: BoxFit.cover),
    );
  }
}
