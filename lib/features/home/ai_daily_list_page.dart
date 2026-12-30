import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/daily/daily_report_api.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/status_bar_style.dart';

/// AI 日报列表页（首页「更多」入口）。
///
/// 接口：`GET /app/dailyReport/list?pageNum=&pageSize=`，
/// 单条数据与 `/today` 同构（createdAt / reportType / summary / tags）。
/// 下拉刷新重置到第 1 页，滚到底部自动加载下一页。
class AiDailyListPage extends StatefulWidget {
  const AiDailyListPage({super.key});

  @override
  State<AiDailyListPage> createState() => _AiDailyListPageState();
}

class _AiDailyListPageState extends State<AiDailyListPage> {
  static const Color _bg = Color(0xFFF7F2EF);
  static const Color _sub = Color(0xFF9A8F93);
  static const Color _theme = Color(0xFF7F6370);
  static const int _pageSize = 10;

  final _scrollCtrl = ScrollController();

  List<DailyReport> _items = const [];
  int _pageNum = 1;
  int? _total;
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _moreError;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _refresh();
  }

  @override
  void dispose() {
    _scrollCtrl
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position;
    // 距底部 200 时提前加载，避免用户等白屏
    if (position.maxScrollExtent - position.pixels < 200) {
      _loadMore();
    }
  }

  /// 首屏 / 下拉刷新：重置到第 1 页
  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
      _moreError = null;
    });
    final res = await DailyReportApi.fetchList(
      pageNum: 1,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _pageNum = 1;
      _items = res.isSuccess ? res.items : const [];
      _total = res.total;
      _error = res.isSuccess ? null : res.message;
      _hasMore = res.isSuccess && _resolveHasMore(res, res.items.length);
    });
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    final next = _pageNum + 1;
    final res = await DailyReportApi.fetchList(
      pageNum: next,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (!res.isSuccess) {
        _moreError = res.message;
        return;
      }
      if (res.items.isEmpty) {
        _hasMore = false;
        return;
      }
      _pageNum = next;
      _items = [..._items, ...res.items];
      _total = res.total ?? _total;
      _hasMore = _resolveHasMore(res, _items.length);
    });
  }

  /// 有 total 时按总数判断，否则按「本页是否满页」判断
  bool _resolveHasMore(DailyReportListResult res, int loadedCount) {
    final total = res.total;
    if (total != null) return loadedCount < total;
    return res.items.length >= _pageSize;
  }

  @override
  Widget build(BuildContext context) {
    // 与消息中心一致：页面底色铺满，不铺白色 AppBar，
    // 顶部用白色圆形返回按钮 + 居中标题（CircleTopBar）。
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        body: Column(
          children: [
            const CircleTopBar(title: 'AI日报'),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(fontSize: 14, color: _sub)),
            const SizedBox(height: 12),
            TButton(
              size: TButtonSize.small,
              onPressed: _refresh,
              child: const Text('重新加载'),
            ),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(
        child: EmptyView(text: '暂无日报'),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      color: _theme,
      child: ListView.separated(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          if (i == _items.length) return _buildFooter();
          return _ReportCard(report: _items[i]);
        },
      ),
    );
  }

  Widget _buildFooter() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: _theme),
          ),
        ),
      );
    }
    if (_moreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _loadMore,
            child: Text(
              '加载失败，点击重试',
              style: const TextStyle(fontSize: 12, color: _theme),
            ),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(fontSize: 12, color: Color(0xFFB8AEB2)),
          ),
        ),
      );
    }
    return const SizedBox(height: 20);
  }
}

/// 单条日报卡：日期 + 类型 + 摘要 + 标签
class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report});

  final DailyReport report;

  static const Color _ink = Color(0xFF3D2E33);
  static const Color _chipBg = Color(0xFFF5F1EF);

  @override
  Widget build(BuildContext context) {
    final timeText = _formatTime(report.createdAt);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                timeText.isEmpty ? '历史日报' : timeText,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF7F6370),
                ),
              ),
              const Spacer(),
              if (_typeLabel.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3ECEA),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _typeLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF7F6370),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            report.summary.isEmpty ? '暂无摘要' : report.summary,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: _ink,
            ),
          ),
          if (report.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final tag in report.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _chipBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      tag,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF7F6370),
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

  /// daily → 每日日报
  String get _typeLabel {
    switch (report.reportType) {
      case 'daily':
        return '每日日报';
      case 'weekly':
        return '每周报告';
      case 'monthly':
        return '每月报告';
      default:
        return '';
    }
  }

  /// `2026-11-30 07:00:00` → `11月30日 07:00`
  String _formatTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final dt = DateTime.tryParse(raw.trim().replaceFirst(' ', 'T'));
    if (dt == null) return raw.trim();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}月${dt.day}日 $hh:$mm';
  }
}
