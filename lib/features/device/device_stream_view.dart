import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/device/device_service.dart';

/// 摄像头实时画面（3.4 获取摄像头播放地址，HLS 地址用 media_kit 播放）。
///
/// 从设备详情页抽出，供设备详情页与宠物页复用。
class DeviceStreamView extends StatefulWidget {
  final int homeDeviceId;
  final int refreshKey;

  /// 圆角大小（与外部卡片风格对齐）
  final double borderRadius;

  const DeviceStreamView({
    super.key,
    required this.homeDeviceId,
    this.refreshKey = 0,
    this.borderRadius = 16,
  });

  @override
  State<DeviceStreamView> createState() => _DeviceStreamViewState();
}

class _DeviceStreamViewState extends State<DeviceStreamView>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _controller;
  bool _loading = true;
  bool _failed = false;
  String _errorMsg = '';
  Timer? _expiryTimer;
  int _openSeq = 0;
  bool _audioErrorLogged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initPlayer();
    _loadStream();
  }

  Future<void> _initPlayer() async {
    try {
      final player = Player(
        configuration: const PlayerConfiguration(muted: true),
      );
      _controller = VideoController(player);
      _player = player;
      await player.setVolume(0);
      // 摄像头 HLS 的音频轨常编码异常，禁用音频轨（mpv aid=no），
      // 避免因音频解码失败影响 H.264 视频画面渲染。
      await player.setAudioTrack(AudioTrack.no());
      // 播放出错（地址失效 / 视频编码不支持）时展示占位，避免黑屏
      player.stream.error.listen((e) {
        final msg = e.toString();
        // HLS 直播流的音频解码、seek 提示均为良性告警，不视为画面失败
        final lower = msg.toLowerCase();
        if (lower.contains('audio') ||
            lower.contains('cannot seek') ||
            lower.contains('force-seekable')) {
          if (!_audioErrorLogged) {
            _audioErrorLogged = true;
            debugPrint('[DeviceStream] ignore benign error: $msg');
          }
          return;
        }
        debugPrint('[DeviceStream] error: $msg');
        if (mounted) setState(() => _failed = true);
      });
    } catch (e) {
      debugPrint('[DeviceStream] init failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// 3.4 申请播放地址并打开 HLS 流
  Future<void> _loadStream() async {
    final seq = ++_openSeq;
    setState(() {
      _loading = true;
      _failed = false;
      _errorMsg = '';
    });
    final res = await DeviceService.getStream(id: widget.homeDeviceId);
    if (!mounted || seq != _openSeq) return;
    if (!res.isSuccess || res.hlsUrl.isEmpty) {
      setState(() {
        _loading = false;
        _failed = true;
        _errorMsg = res.message.isEmpty ? '摄像头画面暂不可用' : res.message;
      });
      return;
    }
    _scheduleRefresh(res.expiresAt);
    await _openUrl(res.hlsUrl, seq);
  }

  Future<void> _openUrl(String url, int seq) async {
    final player = _player;
    if (player == null) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    try {
      await player.open(Media(url));
      // open 可能重置音轨选择，重新禁用音频轨
      await player.setAudioTrack(AudioTrack.no());
      if (!mounted || seq != _openSeq) return;
      await player.play();
      if (mounted && seq == _openSeq) {
        setState(() {
          _loading = false;
          _failed = false;
        });
      }
    } catch (e) {
      debugPrint('[DeviceStream] open failed: $e');
      if (mounted && seq == _openSeq) {
        setState(() {
          _loading = false;
          _failed = true;
          _errorMsg = '视频加载失败';
        });
      }
    }
  }

  /// 凭据临近过期时重新申请（已建立的连接不受影响，仅影响新建连接）
  void _scheduleRefresh(int? expiresAt) {
    _expiryTimer?.cancel();
    if (expiresAt == null) return;
    final remain = expiresAt - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (remain <= 0) return;
    final delay = Duration(seconds: remain > 60 ? remain - 30 : remain);
    _expiryTimer = Timer(delay, () {
      if (mounted) _loadStream();
    });
  }

  @override
  void didUpdateWidget(covariant DeviceStreamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshKey != oldWidget.refreshKey ||
        widget.homeDeviceId != oldWidget.homeDeviceId) {
      _loadStream();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = _player;
    if (player == null) return;
    if (state == AppLifecycleState.paused) {
      player.pause();
    } else if (state == AppLifecycleState.resumed && !_failed) {
      player.play();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Container(
        color: const Color(0xFF1E2428),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!_failed && controller != null)
                Video(
                  controller: controller,
                  fit: BoxFit.cover,
                  wakelock: false,
                ),
              if (_loading || _failed)
                Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.videocam_off_outlined,
                                size: 30, color: Colors.white60),
                            const SizedBox(height: 8),
                            Text(
                                _errorMsg.isEmpty ? '视频加载失败' : _errorMsg,
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.white70)),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _loadStream,
                              child: const Text('重试',
                                  style: TextStyle(color: Colors.white)),
                            ),
                          ],
                        )
                      : const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white70),
                          ),
                        ),
                ),
              // 左上角「实时画面」标识
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x99000000),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 6, color: Color(0xFFFF5B5B)),
                      SizedBox(width: 4),
                      Text('实时画面',
                          style: TextStyle(fontSize: 10, color: Colors.white)),
                    ],
                  ),
                ),
              ),
              // 右上角刷新（音频轨已禁用，对讲走 3.5 语音通道）
              if (!_failed)
                Positioned(
                  top: 6,
                  right: 6,
                  child: _streamIconButton(Icons.refresh, _loadStream),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _streamIconButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }
}
