import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/moment/moment_api.dart';
import '../../core/moment/moment_models.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'memory_image_preview_page.dart';
import 'memory_video_player_page.dart';

/// 精彩瞬间：渐变头部 + 类型筛选 + 今日/更多瞬间三列网格。
/// 数据来自 GET /app/moment/list。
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
  int _type = 0; // 0 全部 / 1 视频 / 2 照片
  int _time = 0; // 0 近七天 / 1 近一月 / 2 全部

  // 接口返回：今日分组 + 往期分页（游标分页）
  List<MomentItem> _today = const [];
  List<MomentItem> _earlier = const [];
  String? _cursor;
  bool _hasMore = false;

  bool _loading = true;
  bool _loadingMore = false;

  static const int _pageSize = 20;

  String get _mediaTypeValue => switch (_type) {
        1 => 'VIDEO',
        2 => 'PHOTO',
        _ => 'ALL',
      };

  String get _timeRangeValue => switch (_time) {
        0 => 'DAYS7',
        1 => 'DAYS30',
        _ => 'ALL',
      };

  @override
  void initState() {
    super.initState();
    _reload();
  }

  int? _selectedPetId() => context.read<PetState>().selectedPet?.id;

  /// 首屏 / 切换筛选 / 下拉刷新：游标传空重新取第一页
  Future<void> _reload() async {
    if (!_loading && mounted) setState(() => _loading = true);
    final page = await MomentApiService.query(
      petId: _selectedPetId(),
      mediaType: _mediaTypeValue,
      timeRange: _timeRangeValue,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      if (page != null) {
        _today = page.today;
        _earlier = page.earlier;
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      }
      _loading = false;
    });
  }

  /// 加载更多往期瞬间：带上一页返回的 cursor，结果追加到列表尾
  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || cursor.isEmpty || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final page = await MomentApiService.query(
      petId: _selectedPetId(),
      mediaType: _mediaTypeValue,
      timeRange: _timeRangeValue,
      cursor: cursor,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      if (page != null) {
        _earlier = [..._earlier, ...page.earlier];
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      } else {
        // 失败保留游标，可再次点击重试
        _loadingMore = false;
        return;
      }
      _loadingMore = false;
    });
  }

  void _setType(int v) {
    if (_type == v) return;
    setState(() => _type = v);
    _reload();
  }

  void _setTime(int v) {
    if (_time == v) return;
    setState(() => _time = v);
    _reload();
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
                      child:                       SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 24),
                        child: Column(
                          children: [
                            _section('今日', _today),
                            const SizedBox(height: 12),
                            _section('更多瞬间', _earlier, withTime: true),
                            if (_hasMore) ...[
                              const SizedBox(height: 10),
                              _loadMoreButton(),
                            ],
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
                const Positioned(
                  right: 18,
                  child: Icon(Icons.more_horiz, size: 22, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                _typeChip('全部', 0),
                const SizedBox(width: 8),
                _typeChip('视频', 1),
                const SizedBox(width: 8),
                _typeChip('照片', 2),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _typeChip(String label, int value) {
    final selected = _type == value;
    return GestureDetector(
      onTap: () => _setType(value),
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

  Widget _section(String title, List<MomentItem> items, {bool withTime = false}) {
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
              const Spacer(),
              if (withTime) _timeTabs(),
            ],
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: EmptyView(text: '暂无内容', compact: true),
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

  Widget _timeTabs() {
    const labels = ['近七天', '近一月', '全部'];
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F4F2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => _setTime(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _time == i ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: _time == i
                      ? const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 11,
                    color: _time == i
                        ? HighlightsPage._ink
                        : HighlightsPage._sub,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(MomentItem item) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (item.video) {
          final url = item.videoUrl;
          if (url == null || url.isEmpty) return;
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MemoryVideoPlayerPage(url: url),
            ),
          );
          return;
        }
        if (item.imageUrl.isEmpty) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MemoryImagePreviewPage(
              urls: [item.imageUrl],
              initialIndex: 0,
            ),
          ),
        );
      },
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
                  if (item.video)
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
            item.title.isEmpty
                ? (item.tag.isEmpty ? '精彩瞬间' : item.tag)
                : item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: HighlightsPage._ink),
          ),
          if (item.tag.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFF1E9ED),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.tag,
                style: const TextStyle(
                  fontSize: 10,
                  color: HighlightsPage._chipInk,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cover(MomentItem item) {
    final placeholder = Container(
      color: const Color(0xFFEFE7EA),
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_outlined,
        size: 22,
        color: Color(0xFFB7A9AF),
      ),
    );
    final url = item.imageUrl;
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
