import 'package:flutter/services.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/memory/memory_api.dart';
import '../../core/memory/memory_models.dart';
import '../../core/media/gallery_saver.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/empty_view.dart';
import 'memory_image_preview_page.dart';
import 'memory_video_player_page.dart';
import 'real_memory_edit_page.dart';

/// 真实回忆：渐变头部 + 「全部/视频/图片」分类 + 按时间倒序的回忆卡 + 底部上传按钮。
/// 数据来自 GET /app/memory/list。
class RealMemoryPage extends StatefulWidget {
  const RealMemoryPage({super.key});

  static const Color _bg = Color(0xFFF7F2ED);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _body = Color(0xFF5C4A50);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF8E6B84);

  @override
  State<RealMemoryPage> createState() => _RealMemoryPageState();
}

class _RealMemoryPageState extends State<RealMemoryPage> {
  /// 0 全部 / 1 视频 / 2 图片
  int _type = 0;

  List<MemoryItem> _items = const [];
  bool _loading = true;

  /// 正在保存的媒体地址（用于卡片上的保存中遮罩，同时防重复点击）
  String? _savingUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) setState(() => _loading = true);
    final list = await MemoryApiService.list();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  /// 删除回忆：确认弹窗 → DELETE /app/memory/delete/{capsuleId} → 本地移除
  Future<void> _confirmDelete(MemoryItem item) async {
    final ok = await showConfirmDialog(
      context,
      content: '确定删除这条回忆吗？删除后无法恢复',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;

    final res = await MemoryApiService.delete(item.id);
    if (!mounted) return;
    if (!res.isSuccess) {
      TToast.showText(
        res.message.isEmpty ? '删除失败，请重试' : res.message,
        context: context,
      );
      return;
    }
    setState(() => _items = _items.where((e) => e.id != item.id).toList());
    TToast.showSuccess('已删除', context: context);
  }

  /// 长按媒体：弹出「保存图片/视频到相册」操作面板
  Future<void> _showSaveSheet(MemoryMedia media) async {
    final isVideo = media.video;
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
                    children: [
                      const Icon(
                        Icons.download_rounded,
                        size: 18,
                        color: RealMemoryPage._ink,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isVideo ? '保存视频到相册' : '保存图片到相册',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: RealMemoryPage._ink,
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
                      style: TextStyle(fontSize: 15, color: RealMemoryPage._sub),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) await _saveMedia(media);
  }

  /// 下载并保存到相册
  Future<void> _saveMedia(MemoryMedia media) async {
    final url = media.url.trim();
    if (url.isEmpty || _savingUrl != null) return;
    setState(() => _savingUrl = url);
    final res = media.video
        ? await GallerySaver.saveVideoUrl(url)
        : await GallerySaver.saveImageUrl(url);
    if (!mounted) return;
    setState(() => _savingUrl = null);
    if (res.success) {
      TToast.showSuccess('已保存到相册', context: context);
    } else {
      TToast.showText(res.message, context: context);
    }
  }

  /// 按类型筛选：一条回忆里只要含对应的媒体类型就算命中
  /// （多图卡片归「图片」，带播放标的单条归「视频」）。
  List<MemoryItem> get _visible {
    if (_type == 0) return _items;
    final wantVideo = _type == 1;
    return _items
        .where((m) => m.medias.any((media) => media.video == wantVideo))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    final items = _visible;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: RealMemoryPage._bg,
        body: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 160,
              child: _header(top),
            ),
            // 标题行 top+8~top+52，分类条 top+68~top+100，列表从 top+110 起
            Positioned(
              top: top + 110,
              left: 0,
              right: 0,
              bottom: 0,
              child: _body(items, bottom),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottom + 16,
              child: _uploadButton(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(List<MemoryItem> items, double bottom) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: RealMemoryPage._sub,
            ),
          ),
        ),
      );
    }
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyView(text: '还没有真实回忆', iconSize: 84),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 96),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _card(items[i]),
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
      // 必须包一层 Column（顶部对齐）：头部高度由 Positioned 固定，
      // 单个 SizedBox 会被紧约束拉满整块高度，标题就居中到头部中间
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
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
                        color: RealMemoryPage._ink,
                      ),
                    ),
                  ),
                ),
                const Text(
                  '真实回忆',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // 分类条：全部 / 视频 / 图片（与「精彩瞬间」同一套胶囊样式）
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                _typeChip('全部', 0),
                const SizedBox(width: 8),
                _typeChip('视频', 1),
                const SizedBox(width: 8),
                _typeChip('图片', 2),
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
      onTap: () => setState(() => _type = value),
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: selected ? RealMemoryPage._brand : const Color(0xFFF5EBEE),
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : const Color(0xFF8A6A7E),
          ),
        ),
      ),
    );
  }

  Widget _card(MemoryItem item) {
    final single = item.medias.length == 1;
    // 同一条回忆里的图片共享一组，供大图预览左右滑动
    final imageUrls = item.medias
        .where((m) => !m.video)
        .map((m) => m.url)
        .toList(growable: false);
    // 每个媒体在图片组里的下标（视频为 -1）
    final mediaImageIndex = <int>[];
    var cursor = 0;
    for (final m in item.medias) {
      mediaImageIndex.add(m.video ? -1 : cursor++);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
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
                item.dateLabel,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: RealMemoryPage._ink,
                ),
              ),
              const Spacer(),
              Text(
                item.timeLabel,
                style: const TextStyle(
                  fontSize: 12,
                  color: RealMemoryPage._sub,
                ),
              ),
              // 删除：与朋友圈一致，条目右上角小图标 + 二次确认
              if (item.id > 0)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _confirmDelete(item),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 6, top: 2, bottom: 2),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: Color(0xFFB7A9AF),
                    ),
                  ),
                ),
            ],
          ),
          if (item.medias.isNotEmpty) ...[
            const SizedBox(height: 10),
            // 多张媒体三等分铺满；只有一条时只占一格宽（与设计稿一致）
            if (single)
              FractionallySizedBox(
                widthFactor: 1 / 3,
                alignment: Alignment.centerLeft,
                child: _media(
                  item.medias.first,
                  imageUrls: imageUrls,
                  imageIndex: mediaImageIndex.first,
                ),
              )
            else
              Row(
                children: [
                  for (int i = 0; i < item.medias.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _media(
                        item.medias[i],
                        imageUrls: imageUrls,
                        imageIndex: mediaImageIndex[i],
                      ),
                    ),
                  ],
                ],
              ),
          ],
          if (item.text.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              item.text,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: RealMemoryPage._body,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _media(
    MemoryMedia media, {
    required List<String> imageUrls,
    required int imageIndex,
  }) {
    // 视频优先显示封面；没有封面就用压暗的占位块 + 播放标
    final isVideo = media.video;
    final imageUrl = isVideo ? (media.cover ?? '') : media.url;
    final saving = _savingUrl == media.url.trim();
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: GestureDetector(
          // 视频 → 全屏播放（media_kit）；图片 → 大图预览（可缩放、可左右滑动）
          onTap: () {
            if (isVideo) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MemoryVideoPlayerPage(url: media.url),
                ),
              );
              return;
            }
            if (imageUrls.isEmpty) return;
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MemoryImagePreviewPage(
                  urls: imageUrls,
                  initialIndex: imageIndex < 0 ? 0 : imageIndex,
                ),
              ),
            );
          },
          // 长按保存图片/视频到相册
          onLongPress: () => _showSaveSheet(media),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              if (imageUrl.isNotEmpty)
                Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _mediaPlaceholder(),
                  loadingBuilder: (context, child, progress) =>
                      progress == null ? child : _mediaPlaceholder(),
                )
              else
                _mediaPlaceholder(),
              if (isVideo)
                Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Color(0x5C000000),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              if (saving)
                Container(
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _mediaPlaceholder() {
    return Container(
      color: const Color(0xFFEFE7EA),
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_outlined,
        size: 20,
        color: Color(0xFFB7A9AF),
      ),
    );
  }

  Widget _uploadButton() {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: RealMemoryPage._brand,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: () async {
            final created = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const RealMemoryEditPage()),
            );
            // 创建成功返回后刷新列表
            if (created == true) await _load();
          },
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add, size: 20, color: Colors.white),
              SizedBox(width: 8),
              Text(
                '上传真实回忆',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
