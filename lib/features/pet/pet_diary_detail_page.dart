import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/pet/pet_diary.dart';
import '../../core/pet/pet_diary_api.dart';
import '../../shared/widgets/empty_view.dart';
import 'memory_image_preview_page.dart';

/// 冒险日记详情页：数据来自 GET /app/pet/diaries/detail/{diaryId}。
///
/// 支持传入列表里已有的 [initial] 作为首屏占位，详情接口返回后以最新内容覆盖。
class PetDiaryDetailPage extends StatefulWidget {
  const PetDiaryDetailPage({super.key, required this.diaryId, this.initial});

  final String diaryId;
  final PetDiary? initial;

  static const Color bg = Color(0xFFF7F2ED);
  static const Color ink = Color(0xFF3A2E33);
  static const Color sub = Color(0xFF8E8386);
  static const Color faint = Color(0xFFB9AEB2);

  @override
  State<PetDiaryDetailPage> createState() => _PetDiaryDetailPageState();
}

class _PetDiaryDetailPageState extends State<PetDiaryDetailPage> {
  PetDiary? _diary;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _diary = widget.initial;
    _load();
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    final diary = await PetDiaryApi.detail(widget.diaryId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (diary != null) {
        _diary = diary;
        _failed = false;
      } else {
        // 有首屏数据时静默失败，继续展示已有内容；没有才展示失败态
        _failed = _diary == null;
      }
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
        backgroundColor: PetDiaryDetailPage.bg,
        body: Column(
          children: [
            _header(top),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _header(double top) {
    return Container(
      padding: EdgeInsets.only(top: top),
      child: SizedBox(
        height: 56,
        child: Stack(
          alignment: Alignment.center,
          children: [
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
                      color: PetDiaryDetailPage.ink,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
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
                  child: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 16,
                    color: Color(0xFF5A4B52),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final diary = _diary;
    final bottom = MediaQuery.of(context).padding.bottom;
    if (diary == null) {
      if (_loading) {
        return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
      }
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          if (_failed) ...[
            const EmptyView(text: '日记加载失败', iconSize: 84),
            const SizedBox(height: 12),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _load,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '重新加载',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8E6B84),
                    ),
                  ),
                ),
              ),
            ),
          ] else
            const EmptyView(text: '还没有冒险日记', iconSize: 84),
        ],
      );
    }

    final photos = diary.photoUrls.isNotEmpty
        ? diary.photoUrls
        : (diary.coverUrl?.isNotEmpty == true
              ? [diary.coverUrl!]
              : const <String>[]);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottom + 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 封面图（16:9）
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: photos.isNotEmpty
                        ? Image.network(
                            photos.first,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _coverPlaceholder(),
                            loadingBuilder: (context, child, progress) =>
                                progress == null ? child : _coverPlaceholder(),
                          )
                        : _coverPlaceholder(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  diary.title.isEmpty ? '踏上勇气与好奇心的冒险' : diary.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: PetDiaryDetailPage.ink,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                _tagRow(diary),
                const SizedBox(height: 14),
                const Divider(height: 1, color: Color(0xFFF1EAE8)),
                const SizedBox(height: 14),
                Text(
                  diary.summary.isEmpty ? '今天的故事还在路上…' : diary.summary,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.75,
                    color: PetDiaryDetailPage.ink,
                  ),
                ),
              ],
            ),
          ),
          if (photos.length > 1) ...[
            const SizedBox(height: 12),
            _photosCard(photos),
          ],
        ],
      ),
    );
  }

  /// 标签行：气泡 + 周龄 + 时间
  Widget _tagRow(PetDiary diary) {
    final chips = <Widget>[];
    if (diary.bubble.isNotEmpty) chips.add(_pill(diary.bubble));
    if (diary.weekLabel.isNotEmpty) chips.add(_pill(diary.weekLabel));
    if (diary.timeLabel.isNotEmpty) {
      chips.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            diary.timeLabel,
            style: const TextStyle(fontSize: 12, color: Color(0xFF9C918F)),
          ),
        ),
      );
    }
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF6ECEF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFFB08CA0),
        ),
      ),
    );
  }

  /// 多图列表：三列方格，点击进入大图预览（可滑动、缩放）
  Widget _photosCard(List<String> urls) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '冒险照片',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: PetDiaryDetailPage.ink,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < urls.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            MemoryImagePreviewPage(urls: urls, initialIndex: i),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      urls[i],
                      width: 96,
                      height: 96,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 96,
                        height: 96,
                        color: const Color(0xFFEFE7EA),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.image_outlined,
                          size: 22,
                          color: Color(0xFFB7A9AF),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// 无图/加载中占位：蓝色渐变「冒险日记」卡
  Widget _coverPlaceholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8FD0F2), Color(0xFF4FB3E8)],
        ),
      ),
      alignment: Alignment.center,
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '冒险日记',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 10),
          Icon(Icons.cloud_rounded, size: 34, color: Colors.white70),
        ],
      ),
    );
  }
}
