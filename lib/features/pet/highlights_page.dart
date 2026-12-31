import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/moment/moment_api.dart';
import '../../core/moment/moment_models.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'memory_video_player_page.dart';

/// 精彩瞬间：渐变头部 + 时间筛选 + 今日/更多瞬间三列网格。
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

  /// 平铺的视频列表（按 occurredAt 在前端分「今日 / 更多瞬间」）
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

  List<MomentItem> _earlierItems() {
    final today = _todayItems();
    return _items.where((m) => !today.contains(m)).toList();
  }

  /// 点击卡片播放：先取临时播放地址（有效期内复用缓存），再进入播放页
  Future<void> _play(MomentItem item) async {
    final id = item.momentId;
    if (id.isEmpty || _openingId != null) return;
    final cached = _urlCache[id];
    if (cached != null && !cached.isExpired) {
      _openPlayer(id, cached.url);
      return;
    }
    setState(() => _openingId = id);
    final url = await _fetchPlayUrl(id);
    if (!mounted) return;
    setState(() => _openingId = null);
    if (url != null && url.isNotEmpty) _openPlayer(id, url);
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
                              _section('今日', _todayItems()),
                              const SizedBox(height: 12),
                              _section('更多瞬间', _earlierItems()),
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
            // 三列网格（每行最多 3 个，空位用占位撑齐列宽）
            Column(
              children: [
                for (int i = 0; i < items.length; i += 3)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int j = 0; j < 3; j++) ...[
                          if (j > 0) const SizedBox(width: 8),
                          Expanded(
                            child: i + j < items.length
                                ? _tile(items[i + j])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _tile(MomentItem item) {
    final opening = _openingId == item.momentId;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _play(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _cover(item),
                  // 右下角时长角标
                  if (item.durationSec > 0)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x99000000),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.durationLabel,
                          style: const TextStyle(
                            fontSize: 10,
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
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 34,
                      height: 34,
                      // 必须有 alignment：否则 Container 的固定宽高会把 child
                      // 强制拉到 34×34，图片尺寸设置失效、三角铺满并盖住圆形遮罩
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Color(0x5C000000),
                        shape: BoxShape.circle,
                      ),
                      child: Image.asset(
                        'assets/images/icon/vector-ico.png',
                        width: 12,
                        height: 12,
                        fit: BoxFit.contain,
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
            style: const TextStyle(fontSize: 12, color: HighlightsPage._ink),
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
