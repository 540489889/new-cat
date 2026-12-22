import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/http/api_client.dart';
import '../../core/memory/memory_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/app_page.dart';

/// 上传真实回忆：照片 1~9 张 或 1 个视频（不可混排）+ 一句话（≤500 字）。
///
/// 媒体先传 `/app/user/file/upload`（scene=memory）拿 URL，
/// 再连同 petId / content 一起提交 `POST /app/memory/create`。
class RealMemoryEditPage extends StatefulWidget {
  const RealMemoryEditPage({super.key});

  @override
  State<RealMemoryEditPage> createState() => _RealMemoryEditPageState();
}

typedef _Picked = ({XFile file, Uint8List bytes});

class _RealMemoryEditPageState extends State<RealMemoryEditPage> {
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF8E6B84);

  /// 照片上限（后端限制 9 张）
  static const int _maxImages = 9;

  final TextEditingController _contentCtrl = TextEditingController();
  final List<_Picked> _images = [];
  _Picked? _video;
  bool _submitting = false;

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  bool get _hasMedia => _images.isNotEmpty || _video != null;

  bool get _canSubmit => _hasMedia && !_submitting;

  Future<void> _showAddSheet() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('选择照片（可多选）'),
                onTap: () => Navigator.of(ctx).pop('gallery'),
              ),
              ListTile(
                title: const Text('拍摄照片'),
                onTap: () => Navigator.of(ctx).pop('camera'),
              ),
              if (_images.isEmpty)
                ListTile(
                  title: const Text('选择视频（1 个）'),
                  onTap: () => Navigator.of(ctx).pop('video'),
                ),
              ListTile(
                title: const Text('取消', style: TextStyle(color: _sub)),
                onTap: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'gallery':
        await _pickImages(multiple: true);
      case 'camera':
        await _pickImages(multiple: false, camera: true);
      case 'video':
        await _pickVideo();
    }
  }

  Future<void> _pickImages({
    required bool multiple,
    bool camera = false,
  }) async {
    if (_video != null) return;
    final picker = ImagePicker();
    final source = camera ? ImageSource.camera : ImageSource.gallery;
    try {
      if (multiple) {
        final rest = _maxImages - _images.length;
        if (rest <= 0) {
          TToast.showText('最多上传 $_maxImages 张照片', context: context);
          return;
        }
        final files = await picker.pickMultiImage(
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
        if (files.isEmpty || !mounted) return;
        for (final f in files.take(rest)) {
          final bytes = await f.readAsBytes();
          if (!mounted) return;
          setState(() => _images.add((file: f, bytes: bytes)));
        }
        if (files.length > rest && mounted) {
          TToast.showText('最多上传 $_maxImages 张照片', context: context);
        }
      } else {
        final f = await picker.pickImage(
          source: source,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
        if (f == null || !mounted) return;
        final bytes = await f.readAsBytes();
        if (!mounted) return;
        setState(() => _images.add((file: f, bytes: bytes)));
      }
    } catch (e) {
      if (!mounted) return;
      TToast.showText('选择照片失败：$e', context: context);
    }
  }

  Future<void> _pickVideo() async {
    if (_images.isNotEmpty) return;
    try {
      final f = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() => _video = (file: f, bytes: bytes));
    } catch (e) {
      if (!mounted) return;
      TToast.showText('选择视频失败：$e', context: context);
    }
  }

  /// 上传单个媒体，返回后端 URL；失败返回 null
  Future<String?> _upload(_Picked picked, String scene) async {
    final res = await ApiClient.instance.uploadFile(
      '/app/user/file/upload',
      bytes: picked.bytes,
      filename: picked.file.name,
      extraFields: {'scene': scene},
    );
    if (!res.isSuccess) {
      if (mounted) {
        TToast.showText(
          res.message.isEmpty ? '上传失败' : '上传失败：${res.message}',
          context: context,
        );
      }
      return null;
    }
    final url = res.data is String
        ? res.data as String
        : (res.asMap['url']?.toString() ?? '');
    if (url.isEmpty && mounted) {
      TToast.showText('上传返回为空', context: context);
      return null;
    }
    return url.isEmpty ? null : url;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final content = _contentCtrl.text.trim();
    if (content.length > 500) {
      TToast.showText('一句话最多 500 字', context: context);
      return;
    }
    // 在第一个 await 之前取好宠物 id，避免 await 之后再碰 BuildContext
    final petId = context.read<PetState>().selectedPet?.id;
    setState(() => _submitting = true);
    try {
      final medias = <MemoryMediaForm>[];
      if (_video != null) {
        final url = await _upload(_video!, 'memory');
        if (url == null) return;
        medias.add(MemoryMediaForm(url: url, video: true));
      } else {
        for (final img in _images) {
          final url = await _upload(img, 'memory');
          if (url == null) return;
          medias.add(MemoryMediaForm(url: url));
        }
      }

      final res = await MemoryApiService.create(
        petId: petId,
        content: content,
        mediaList: medias,
      );
      if (!mounted) return;
      if (!res.isSuccess) {
        TToast.showText(
          res.message.isEmpty ? '发布失败，请重试' : '发布失败：${res.message}',
          context: context,
        );
        return;
      }
      TToast.showText('发布成功', context: context);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      TToast.showText('发布失败：$e', context: context);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: '上传真实回忆',
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('照片 / 视频'),
          const SizedBox(height: 6),
          const Text(
            '照片最多 9 张，或 1 个视频（二者不可混排）',
            style: TextStyle(fontSize: 12, color: _sub),
          ),
          const SizedBox(height: 12),
          _mediaGrid(),
          const SizedBox(height: 22),
          _sectionTitle('一句话'),
          const SizedBox(height: 10),
          _contentField(),
          Text(
            '${_contentCtrl.text.characters.length}/500',
            style: const TextStyle(fontSize: 11, color: _sub),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 50,
          child: Material(
            color: _canSubmit ? _brand : const Color(0xFFD8CCD2),
            borderRadius: BorderRadius.circular(25),
            child: InkWell(
              borderRadius: BorderRadius.circular(25),
              onTap: _canSubmit ? _submit : null,
              child: Center(
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        '发布',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: _ink,
      ),
    );
  }

  Widget _contentField() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: TextField(
        controller: _contentCtrl,
        maxLength: 500,
        maxLines: 4,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: 14, color: _ink, height: 1.5),
        // 主题里可能给 TextField 配了 DefaultInputBorder，
        // 只写 border 不够，各状态都要显式设成 none，否则聚焦/默认态仍会画下划线
        decoration: const InputDecoration(
          hintText: '记录这一刻…',
          hintStyle: TextStyle(fontSize: 14, color: _sub),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          counterText: '',
          isCollapsed: true,
        ),
      ),
    );
  }

  Widget _mediaGrid() {
    final tiles = <Widget>[
      for (int i = 0; i < _images.length; i++) _imageTile(i),
      if (_video != null) _videoTile(),
      if ((_images.isNotEmpty && _images.length < _maxImages) || !_hasMedia)
        _addTile(),
    ];
    return GridView.count(
      crossAxisCount: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: tiles,
    );
  }

  Widget _imageTile(int index) {
    final img = _images[index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(img.bytes, fit: BoxFit.cover),
          Positioned(
            right: 4,
            top: 4,
            child: GestureDetector(
              onTap: () => setState(() => _images.removeAt(index)),
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: Color(0x99000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 13, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videoTile() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        color: const Color(0xFF3D2E33),
        alignment: Alignment.center,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Icon(
              Icons.play_circle_outline,
              size: 30,
              color: Colors.white,
            ),
            Positioned(
              right: 4,
              top: 4,
              child: GestureDetector(
                onTap: () => setState(() => _video = null),
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(
                    color: Color(0x99000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, size: 13, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addTile() {
    return GestureDetector(
      onTap: _submitting ? null : _showAddSheet,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF1E9EB),
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: const Icon(Icons.add, size: 26, color: Color(0xFFB7A9AF)),
      ),
    );
  }
}
