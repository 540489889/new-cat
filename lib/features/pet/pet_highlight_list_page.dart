import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/pet/pet_highlight.dart';
import '../../core/pet/pet_highlight_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/status_bar_style.dart';
import 'memory_video_player_page.dart';

/// 全部集锦列表页：对应「今日集锦」右侧「全部」入口。
///
/// 数据来自 `GET /app/highlight/list`（按当前宠物分页，按创建时间倒序）。
class PetHighlightListPage extends StatefulWidget {
  const PetHighlightListPage({super.key});

  @override
  State<PetHighlightListPage> createState() => _PetHighlightListPageState();
}

class _PetHighlightListPageState extends State<PetHighlightListPage> {
  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF8F6B80);

  static const int _pageSize = 10;

  List<PetHighlight> _items = const [];
  int _pageNum = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  bool _started = false;
  int? _petId;

  Future<void> _load({bool refresh = true}) async {
    if (refresh) {
      if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
          _pageNum = 1;
          _hasMore = true;
        });
      }
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    final page = refresh ? 1 : _pageNum + 1;
    final res = await PetHighlightApi.list(
      petId: _petId,
      pageNum: page,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res != null) {
        _pageNum = page;
        _items = refresh ? res : [..._items, ...res];
        _hasMore = res.length >= _pageSize;
        _error = null;
      } else if (refresh) {
        _error = '加载失败，请稍后重试';
      }
    });
  }

  void _play(PetHighlight item) {
    if (item.url.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MemoryVideoPlayerPage(url: item.url),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _petId) {
      _started = true;
      _petId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    final bottomInset = MediaQuery.of(context).padding.bottom;

    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        body: Column(
          children: [
            Container(
              padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.chevron_left,
                          size: 22,
                          color: _ink,
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Center(
                        child: Text(
                          '全部集锦',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
              ),
            ),
            Expanded(child: _body(bottomInset)),
          ],
        ),
      ),
    );
  }

  Widget _body(double bottomInset) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: _sub),
        ),
      );
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(fontSize: 13, color: _sub)),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _load,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _brand,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '重新加载',
                  style: TextStyle(fontSize: 13, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(child: EmptyView(text: '暂无集锦'));
    }
    return RefreshIndicator(
      color: _brand,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomInset + 24),
        children: [
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _HighlightTile(item: item, onTap: () => _play(item)),
            ),
          if (_hasMore)
            Center(
              child: TextButton(
                onPressed: _loadingMore ? null : () => _load(refresh: false),
                child: Text(_loadingMore ? '加载中...' : '加载更多'),
              ),
            )
          else
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '没有更多了',
                  style: TextStyle(fontSize: 11, color: _sub),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HighlightTile extends StatelessWidget {
  const _HighlightTile({required this.item, required this.onTap});

  final PetHighlight item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Container(
      width: double.infinity,
      height: 180,
      color: const Color(0xFFEFE9EC),
      alignment: Alignment.center,
      child: const Icon(
        Icons.videocam_outlined,
        size: 32,
        color: Color(0xFFBBAEB4),
      ),
    );
    final cover = item.thumbUrl.isEmpty
        ? placeholder()
        : Image.network(
            item.thumbUrl,
            width: double.infinity,
            height: 180,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => placeholder(),
            loadingBuilder: (context, child, progress) =>
                progress == null ? child : placeholder(),
          );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: double.infinity,
                    height: 180,
                    child: cover,
                  ),
                ),
                Positioned.fill(
                  child: Center(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0x66000000),
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Image.asset(
                            'assets/images/icon/vector-ico.png',
                            width: 22,
                            height: 22,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      '纪实',
                      style: TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ),
                if (item.durationSec > 0)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.durationLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            item.title.isEmpty ? '精彩瞬间' : item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF3D2E33),
            ),
          ),
          if (item.dateLabel.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              item.dateLabel,
              style: const TextStyle(fontSize: 11, color: Color(0xFFC0B5B9)),
            ),
          ],
          if (item.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final tag in item.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3E9ED),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      tag,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFFA97F8C),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
