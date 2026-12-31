import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../core/media/gallery_saver.dart';
import '../../core/moment/moment_api.dart';
import '../../core/moment/moment_models.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'memory_video_player_page.dart';

/// 精彩瞬间：渐变头部 + 时间筛选 + 三列瞬间网格（单卡展示，不再分「今日/更多瞬间」）。
/// 数据来自 GET /app/moment/list（仅视频，timeRange 筛选 + pageNum/pageSize 分页）。
class HighlightsPage extends StatefulWidget {
  const HighlightsPage({super.key});

  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF8E6B84);
  static const Color _chipInk = Color(0xFF8A6A7E);

  @override
  State<HighlightsPage> createState() => _HighlightsPageState();
}

class _HighlightsPageState extends State<HighlightsPage> {
  /// 时间筛选：TODAY 今日 / DAYS7 近七天 / DAYS30 近一月 / ALL 全部（缺省）
  static const List<({String label, String value})> _ranges = [
    (label: '全部', value: 'ALL'),
    (label: '今日', value: 'TODAY'),
    (label: '近七天', value: 'DAYS7'),
    (label: '近一月', value: 'DAYS30'),
  ];
  String _timeRange = 'ALL';

  /// 平铺的视频列表（今日与更早的瞬间合并在同一张卡里展示）
  List<MomentItem> _items = const [];
  int _total = 0;
  int _pageNum = 1;
  bool _hasMore = false;

  bool _loading = true;
  bool _loadingMore = false;

  /// 空态文案：接口空页时可能带服务端提示（如宠物尚未同步 IoT）
  String _emptyText = '暂无内容';

  static const int _pageSize = 20;

  /// 临时播放地址内存缓存（key = momentId，有效期内复用，最长 5 分钟）
  final Map<String, MomentMediaUrl> _urlCache = {};

  /// 正在换取播放地址的 momentId（用于卡片 loading 态）
  String? _openingId;

  /// 当前在卡片内直接播放的 momentId 与地址（为空表示都处于封面态）
  String? _playingId;
  String _playingUrl = '';

  /// 正在保存到相册的 momentId（卡片保存中遮罩 + 防重复点击）
  String? _savingId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  /// 当前宠物 ID（接口必需参数 petId）：PetState 尚未加载时先拉一次宠物列表
  Future<int?> _resolvePetId() async {
    final petState = context.read<PetState>();
    var petId = petState.selectedPet?.id;
    if (petId == null || petId <= 0) {
      if (!petState.isLoaded) {
        await petState.loadPets();
      }
      petId = petState.selectedPet?.id;
    }
    return petId;
  }

  /// 首屏 / 切换筛选 / 下拉刷新：重置 pageNum=1 重新查询
  Future<void> _reload() async {
    // 列表重新加载时停止卡片内播放，避免播放到已被替换的旧条目
    if (_playingId != null || _openingId != null) {
      _playingId = null;
      _playingUrl = '';
      _openingId = null;
    }
    if (!_loading && mounted) setState(() => _loading = true);
    final petId = await _resolvePetId();
    if (!mounted) return;
    final res = await MomentApiService.query(
      petId: petId,
      timeRange: _timeRange,
      pageNum: 1,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.success) {
        _items = res.items;
        _total = res.total;
        _pageNum = 1;
        _hasMore =
            res.items.length >= _pageSize && res.total > res.items.length;
        _emptyText = res.message.isNotEmpty ? res.message : '暂无内容';
      }
    });
    if (!res.success && res.message.isNotEmpty) _toast(res.message);
  }

  /// 加载更多：pageNum 递增，已加载数量达到 total 或本页不足 pageSize 即停止
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final next = _pageNum + 1;
    setState(() => _loadingMore = true);
    final petId = await _resolvePetId();
    if (!mounted) return;
    final res = await MomentApiService.query(
      petId: petId,
      timeRange: _timeRange,
      pageNum: next,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (!res.success) return; // 失败保留状态，可再次点击重试
      _pageNum = next;
      _items = [..._items, ...res.items];
      _total = res.total;
      _hasMore = res.items.length >= _pageSize && _items.length < _total;
    });
    if (!res.success && res.message.isNotEmpty) _toast(res.message);
  }

  void _setRange(String value) {
    if (_timeRange == value) return;
    setState(() => _timeRange = value);
    _reload();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF3D2E33),
      ),
    );
  }

  List<MomentItem> _todayItems() {
    final now = DateTime.now();
    return _items.where((m) {
      final t = m.occurredAt?.toLocal();
      return t != null &&
          t.year == now.year &&
          t.month == now.month &&
          t.day == now.day;
    }).toList();
  }

  /// 点击卡片：先取临时播放地址（有效期内复用缓存），随后在卡片内直接播放；
  /// 点全屏图标才进入全屏播放页。
  Future<void> _play(MomentItem item) async {
    final id = item.momentId;
    if (id.isEmpty || _openingId != null) return;
    // 已在该卡片内播放：点击由内嵌播放器自己处理（播放/暂停）
    if (_playingId == id) return;
    final cached = _urlCache[id];
    if (cached != null && !cached.isExpired) {
      setState(() {
        _playingId = id;
        _playingUrl = cached.url;
      });
      return;
    }
    setState(() => _openingId = id);
    final url = await _fetchPlayUrl(id);
    if (!mounted) return;
    setState(() => _openingId = null);
    if (url != null && url.isNotEmpty) {
      setState(() {
        _playingId = id;
        _playingUrl = url;
      });
    }
  }

  /// 换取临时播放地址并写入内存缓存；失败 toast 提示服务端 msg 并返回 null
  Future<String?> _fetchPlayUrl(String momentId) async {
    final res = await MomentApiService.fetchPlayUrl(momentId);
    final data = res.data;
    if (data == null || data.url.isEmpty) {
      _toast(res.error ?? '获取视频播放地址失败，请稍后重试');
      return null;
    }
    _urlCache[momentId] = data;
    return data.url;
  }

  void _openPlayer(String momentId, String url) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MemoryVideoPlayerPage(
          url: url,
          // 播放中地址过期/加载失败时重新换取临时地址
          onRefreshUrl: () => _fetchPlayUrl(momentId),
        ),
      ),
    );
  }

  /// 长按卡片：弹出「保存视频到相册」操作面板
  Future<void> _showSaveSheet(MomentItem item) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(ctx).pop(true),
                child: SizedBox(
                  height: 52,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(
                        Icons.download_rounded,
                        size: 18,
                        color: HighlightsPage._ink,
                      ),
                      SizedBox(width: 8),
                      Text(
                        '保存视频到相册',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: HighlightsPage._ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF0EAEC)),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(ctx).pop(false),
                child: const SizedBox(
                  height: 52,
                  child: Center(
                    child: Text(
                      '取消',
                      style: TextStyle(
                        fontSize: 15,
                        color: HighlightsPage._sub,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) await _saveVideo(item);
  }

  /// 换取（或复用缓存）播放地址后下载，保存视频到相册
  Future<void> _saveVideo(MomentItem item) async {
    final id = item.momentId;
    if (id.isEmpty || _savingId != null) return;
    setState(() => _savingId = id);
    final cached = _urlCache[id];
    final url = (cached != null && !cached.isExpired)
        ? cached.url
        : await _fetchPlayUrl(id);
    if (url == null || url.isEmpty) {
      if (mounted) setState(() => _savingId = null);
      return;
    }
    final res = await GallerySaver.saveVideoUrl(url);
    if (!mounted) return;
    setState(() => _savingId = null);
    _toast(res.success ? '已保存到相册' : res.message);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: HighlightsPage._bg,
        body: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 140,
              child: _header(top),
            ),
            Positioned(
              top: top + 118,
              left: 0,
              right: 0,
              bottom: 0,
              child: _loading
                  ? const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: HighlightsPage._sub,
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _reload,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 24),
                        child: Column(
                          children: [
                            if (_items.isEmpty)
                              _section('精彩瞬间', const [])
                            else ...[
                              // 不再拆成「今日 / 更多瞬间」两块：全部瞬间一张卡展示，
                              // 标题按是否全为今日动态取「今日」或「全部瞬间」
                              _section(
                                _todayItems().length == _items.length
                                    ? '今日'
                                    : '全部瞬间',
                                _items,
                              ),
                              if (_hasMore) ...[
                                const SizedBox(height: 10),
                                _loadMoreButton(),
                              ],
                              if (!_hasMore) ...[
                                const SizedBox(height: 18),
                                const Row(
                                  children: [
                                    Expanded(
                                      child: Divider(
                                        color: Color(0xFFE6DEE1),
                                        height: 1,
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    Text(
                                      '暂无更多数据',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: HighlightsPage._sub,
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Divider(
                                        color: Color(0xFFE6DEE1),
                                        height: 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(double top) {
    return Container(
      padding: EdgeInsets.only(top: top + 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF8E6B84),
            Color(0xFFB48CA3),
            Color(0xFFE5D2DC),
            Color(0x00E5D2DC),
          ],
          stops: [0, 0.42, 0.72, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            // 必须撑满宽度：父级 Column 是 start 对齐，否则本行只有标题文字宽，
            // 居中的标题会和 Positioned(left:16) 的返回按钮重叠
            width: double.infinity,
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 16,
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.arrow_back_ios_new,
                        size: 16,
                        color: HighlightsPage._ink,
                      ),
                    ),
                  ),
                ),
                const Text(
                  '精彩瞬间',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 16, right: 16),
            child: Row(
              children: [
                for (final r in _ranges) ...[
                  if (r != _ranges.first) const SizedBox(width: 8),
                  _rangeChip(r.label, r.value),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rangeChip(String label, String value) {
    final selected = _timeRange == value;
    return GestureDetector(
      onTap: () => _setRange(value),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: selected ? HighlightsPage._brand : const Color(0xFFF5EBEE),
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : HighlightsPage._chipInk,
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<MomentItem> items) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F3D2E33),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: HighlightsPage._ink,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${items.length}',
                style: const TextStyle(
                  fontSize: 12,
                  color: HighlightsPage._sub,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: EmptyView(
                  text: _items.isEmpty ? _emptyText : '暂无内容',
                  compact: true,
                ),
              ),
            )
          else
            // 每行一个全宽视频卡
            Column(
              children: [
                for (int i = 0; i < items.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                    child: _tile(items[i]),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _tile(MomentItem item) {
    final opening = _openingId == item.momentId;
    final saving = _savingId == item.momentId;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _play(item),
      // 长按保存视频到相册
      onLongPress: () => _showSaveSheet(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: _playingId == item.momentId
                  // 卡片内直接播放；点全屏图标才进全屏播放页
                  ? _InlineVideo(
                      key: ValueKey(item.momentId),
                      url: _playingUrl,
                      onFullscreen: () {
                        final id = item.momentId;
                        final url = _playingUrl;
                        setState(() {
                          _playingId = null;
                          _playingUrl = '';
                        });
                        _openPlayer(id, url);
                      },
                    )
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        _cover(item),
                        // 右下角时长角标
                        if (item.durationSec > 0)
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x99000000),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                item.durationLabel,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        if (opening)
                          // 换取播放地址中的 loading 态
                          Positioned.fill(
                            child: Container(
                              color: const Color(0x66000000),
                              alignment: Alignment.center,
                              child: const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 48,
                            height: 48,
                            // 必须有 alignment：否则 Container 的固定宽高会把 child
                            // 强制拉到固定尺寸，图片尺寸设置失效、三角铺满并盖住圆形遮罩
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: Color(0x5C000000),
                              shape: BoxShape.circle,
                            ),
                            child: Image.asset(
                              'assets/images/icon/vector-ico.png',
                              width: 18,
                              height: 18,
                              fit: BoxFit.contain,
                            ),
                          ),
                        if (saving)
                          // 下载并写入相册中的遮罩
                          Positioned.fill(
                            child: Container(
                              color: const Color(0x66000000),
                              alignment: Alignment.center,
                              child: const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: HighlightsPage._ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(MomentItem item) {
    // 占位封面：thumbUrl 为空时展示深色底（时长角标仍可叠加）
    final placeholder = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4B3A40), Color(0xFF2F2429)],
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.videocam_outlined,
        size: 22,
        color: Color(0x99FFFFFF),
      ),
    );
    final url = (item.thumbUrl ?? '').trim();
    if (url.isEmpty) return placeholder;
    return Image.network(
      url,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder,
    );
  }

  Widget _loadMoreButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _loadingMore ? null : _loadMore,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _loadingMore
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: HighlightsPage._sub,
                ),
              )
            : const Text(
                '加载更多',
                style: TextStyle(
                  fontSize: 12,
                  color: HighlightsPage._brand,
                  fontWeight: FontWeight.w500,
                ),
              ),
      ),
    );
  }
}

/// 卡片内嵌视频播放器：自动播放，点击画面切换播放/暂停，
/// 点右下角全屏图标才进入全屏播放页。
class _InlineVideo extends StatefulWidget {
  const _InlineVideo({
    super.key,
    required this.url,
    required this.onFullscreen,
  });

  final String url;
  final VoidCallback onFullscreen;

  @override
  State<_InlineVideo> createState() => _InlineVideoState();
}

class _InlineVideoState extends State<_InlineVideo> {
  Player? _player;
  VideoController? _controller;
  bool _failed = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final player = Player();
      _player = player;
      _controller = VideoController(player);
      player.stream.playing.listen((p) {
        if (mounted) setState(() => _playing = p);
      });
      player.stream.error.listen((e) {
        final msg = e.toString();
        final lower = msg.toLowerCase();
        // 音频轨/seek 类告警不影响画面，忽略
        if (lower.contains('audio') ||
            lower.contains('cannot seek') ||
            lower.contains('force-seekable')) {
          return;
        }
        debugPrint('[InlineVideo] error: $msg');
        if (mounted) setState(() => _failed = true);
      });
      await player.open(Media(widget.url));
      await player.play();
    } catch (e) {
      debugPrint('[InlineVideo] init failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _togglePlay() {
    final player = _player;
    if (player == null || _failed) return;
    if (_playing) {
      player.pause();
    } else {
      player.play();
    }
  }

  Future<void> _retry() async {
    final player = _player;
    if (player == null) return;
    setState(() => _failed = false);
    try {
      await player.open(Media(widget.url));
      await player.play();
    } catch (e) {
      debugPrint('[InlineVideo] retry failed: $e');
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
    return Container(
      color: const Color(0xFF1E2428),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_failed && controller != null)
            Video(
              controller: controller,
              fit: BoxFit.cover,
              controls: null,
              wakelock: false,
            ),
          // 点击画面任意处：播放 / 暂停
          if (!_failed)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _togglePlay,
            ),
          if (_failed)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_off_outlined,
                    size: 28,
                    color: Colors.white60,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '视频加载失败',
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _retry,
                    child: const Text(
                      '重试',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (!_playing)
            // 暂停时居中显示播放图标（不拦截点击）
            const IgnorePointer(
              child: Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 52,
                  color: Color(0xCCFFFFFF),
                ),
              ),
            ),
          // 右下角全屏入口
          Positioned(
            right: 10,
            bottom: 10,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onFullscreen,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0x80000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.fullscreen_rounded,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
