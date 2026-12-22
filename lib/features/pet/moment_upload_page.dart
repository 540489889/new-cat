import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/http/api_client.dart';
import '../../core/moment/moment_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/app_page.dart';

/// 上传精彩瞬间：选择 1 张照片 或 1 个视频 + 一句话（可选）。
///
/// 媒体先传 `/app/user/file/upload`（scene=moment）拿 URL，
/// 再连同 petId / mediaType(PHOTO|VIDEO) 提交 `POST /app/moment/create`。
class MomentUploadPage extends StatefulWidget {
  const MomentUploadPage({super.key});

  @override
  State<MomentUploadPage> createState() => _MomentUploadPageState();
}

typedef _Picked = ({XFile file, Uint8List bytes});

class _MomentUploadPageState extends State<MomentUploadPage> {
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _brand = Color(0xFF8E6B84);

  final TextEditingController _contentCtrl = TextEditingController();
  _Picked? _image;
  _Picked? _video;
  bool _submitting = false;

  @override
  void dispose() {
    _contentCtrl.dispose();
    super.dispose();
  }

  bool get _hasMedia => _image != null || _video != null;

  bool get _canSubmit => _hasMedia && !_submitting;

  Future<void> _showPickSheet() async {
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
                title: const Text('选择照片'),
                onTap: () => Navigator.of(ctx).pop('photo'),
              ),
              ListTile(
                title: const Text('拍摄照片'),
                onTap: () => Navigator.of(ctx).pop('camera'),
              ),
              ListTile(
                title: const Text('选择视频'),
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
      case 'photo':
        await _pickImage(ImageSource.gallery);
      case 'camera':
        await _pickImage(ImageSource.camera);
      case 'video':
        await _pickVideo();
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        _video = null;
        _image = (file: f, bytes: bytes);
      });
    } catch (e) {
      if (!mounted) return;
      TToast.showText('选择照片失败：$e', context: context);
    }
  }

  Future<void> _pickVideo() async {
    try {
      final f = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        _image = null;
        _video = (file: f, bytes: bytes);
      });
    } catch (e) {
      if (!mounted) return;
      TToast.showText('选择视频失败：$e', context: context);
    }
  }

  /// 上传媒体，返回后端 URL；失败返回 null
  Future<String?> _upload(_Picked picked) async {
    final res = await ApiClient.instance.uploadFile(
      '/app/user/file/upload',
      bytes: picked.bytes,
      filename: picked.file.name,
      extraFields: const {'scene': 'moment'},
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
    if (content.length > 200) {
      TToast.showText('一句话最多 200 字', context: context);
      return;
    }
    // 在第一个 await 之前取好宠物 id
    final petId = context.read<PetState>().selectedPet?.id;
    final isVideo = _video != null;
    final picked = _video ?? _image;
    if (picked == null) return;

    setState(() => _submitting = true);
    try {
      final url = await _upload(picked);
      if (url == null) return;

      final res = await MomentApiService.create(
        petId: petId,
        mediaType: isVideo ? 'VIDEO' : 'PHOTO',
        url: url,
        content: content.isEmpty ? null : content,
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
      title: '上传精彩瞬间',
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '照片 / 视频',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '选择 1 张照片 或 1 个视频',
            style: TextStyle(fontSize: 12, color: _sub),
          ),
          const SizedBox(height: 12),
          _mediaArea(),
          const SizedBox(height: 22),
          const Text(
            '这一刻想说',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 10),
          _contentField(),
          Text(
            '${_contentCtrl.text.characters.length}/200',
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

  Widget _mediaArea() {
    final picked = _video ?? _image;
    if (picked == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _submitting ? null : _showPickSheet,
        child: Container(
          height: 150,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                size: 34,
                color: Color(0xFFB7A9AF),
              ),
              SizedBox(height: 8),
              Text(
                '点击选择照片或视频',
                style: TextStyle(fontSize: 13, color: _sub),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: _video != null
                ? Container(
                    color: const Color(0xFF3D2E33),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.play_circle_outline,
                      size: 44,
                      color: Colors.white,
                    ),
                  )
                : Image.memory(_image!.bytes, fit: BoxFit.cover),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: GestureDetector(
              onTap: _submitting
                  ? null
                  : () => setState(() {
                        _image = null;
                        _video = null;
                      }),
              child: Container(
                width: 26,
                height: 26,
                decoration: const BoxDecoration(
                  color: Color(0x99000000),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 16, color: Colors.white),
              ),
            ),
          ),
        ],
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
        maxLength: 200,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: 14, color: _ink, height: 1.5),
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
}
