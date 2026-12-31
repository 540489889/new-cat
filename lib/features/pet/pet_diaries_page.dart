import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/pet/pet_diary.dart';
import '../../core/pet/pet_diary_api.dart';
import '../../shared/widgets/empty_view.dart';
import 'pet_diary_detail_page.dart';

/// 冒险日记列表：数据来自 GET /app/pet/diaries/list。
///
/// 布局对齐设计稿：渐变头部 + 「最新故事」卡 + 「往期故事」卡 + 暂无更多数据。
class PetDiariesPage extends StatefulWidget {
  const PetDiariesPage({super.key, this.petId});

  /// 可选宠物 id，为空时后端按当前家庭默认宠物返回
  final int? petId;

  static const Color bg = Color(0xFFF7F2ED);
  static const Color ink = Color(0xFF3A2E33);
  static const Color sub = Color(0xFF8E8386);
  static const Color faint = Color(0xFFB9AEB2);

  @override
  State<PetDiariesPage> createState() => _PetDiariesPageState();
}

class _PetDiariesPageState extends State<PetDiariesPage> {
  List<PetDiary> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await PetDiaryApi.list(petId: widget.petId);
    if (!mounted) return;
    setState(() {
      // 按时间倒序，保证第一条是「最新故事」
      final sorted = [...items];
      sorted.sort((a, b) {
        final ta = a.time;
        final tb = b.time;
        if (ta == null && tb == null) return 0;
        if (ta == null) return 1;
        if (tb == null) return -1;
        return tb.compareTo(ta);
      });
      _items = sorted;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: PetDiariesPage.bg,
        body: Column(
          children: [
            _header(top),
            Expanded(
              child: RefreshIndicator(onRefresh: _load, child: _buildBody()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(double top) {
    return Container(
      padding: EdgeInsets.only(top: top),
      // 标题栏不再使用背景渐变，与页面底色保持一致
      child: SizedBox(
        height: 60,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 标题单独占满一行并留出两侧按钮空间，避免与返回按钮重叠
            const Positioned.fill(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 56),
                child: Center(
                  child: Text(
                    '冒险日记',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: PetDiariesPage.ink,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              child: _roundButton(
                Icons.arrow_back_ios_new_rounded,
                () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x1A000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Icon(icon, size: 16, color: const Color(0xFF5A4B52)),
      ),
    );
  }

  Widget _buildBody() {
    final bottom = MediaQuery.of(context).padding.bottom;
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 140),
          EmptyView(text: '还没有冒险日记', iconSize: 84),
        ],
      );
    }
    final latest = _items.first;
    final history = _items.skip(1).toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottom + 24),
      children: [
        _sectionCard('最新故事', [latest], isLatest: true),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionCard('往期故事', history),
        ],
        const SizedBox(height: 20),
        _emptyTail(),
      ],
    );
  }

  Widget _sectionCard(
    String title,
    List<PetDiary> items, {
    bool isLatest = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: PetDiariesPage.ink,
            ),
          ),
          const SizedBox(height: 14),
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) ...[
              const Divider(height: 20, color: Color(0xFFF1EAE8)),
              const SizedBox(height: 2),
            ],
            _storyRow(items[i], isLatest: isLatest),
          ],
        ],
      ),
    );
  }

  Widget _storyRow(PetDiary diary, {bool isLatest = false}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // 点击进入详情页：detail 接口拉取完整内容（列表项先作首屏占位）
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PetDiaryDetailPage(diaryId: diary.id, initial: diary),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _cover(diary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  diary.title.isEmpty ? '踏上勇气与好奇心的冒险' : diary.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: PetDiariesPage.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  diary.summary.isEmpty ? '今天的故事还在路上…' : diary.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: PetDiariesPage.sub,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _meta(diary, isLatest),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF9C918F),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 最新：第12周 09-28 10:30；往期：共8周 09-28 10:30
  String _meta(PetDiary diary, bool isLatest) {
    final parts = <String>[];
    final week = diary.week;
    if (week != null && week > 0) {
      parts.add(isLatest ? '第$week周' : '共$week周');
    }
    if (diary.timeLabel.isNotEmpty) parts.add(diary.timeLabel);
    return parts.join('  ');
  }

  /// 封面：有图用图；无图/失败绘制蓝色「冒险日记」占位卡
  Widget _cover(PetDiary diary) {
    const w = 88.0;
    const h = 104.0;
    final placeholder = Container(
      width: w,
      height: h,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8FD0F2), Color(0xFF4FB3E8)],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Text(
            '冒险日记',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 8),
          Icon(Icons.cloud_rounded, size: 26, color: Colors.white70),
        ],
      ),
    );
    final url = diary.coverUrl;
    if (url == null || url.isEmpty) return placeholder;
    return Image.network(
      url,
      width: w,
      height: h,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder,
    );
  }

  Widget _emptyTail() {
    return const Row(
      children: [
        Expanded(child: Divider(color: Color(0xFFE6DEE1), height: 1)),
        SizedBox(width: 10),
        Text(
          '暂无更多数据',
          style: TextStyle(fontSize: 11, color: PetDiariesPage.faint),
        ),
        SizedBox(width: 10),
        Expanded(child: Divider(color: Color(0xFFE6DEE1), height: 1)),
      ],
    );
  }
}
