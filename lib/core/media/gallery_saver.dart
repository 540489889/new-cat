import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 保存到相册的结果
class GallerySaveResult {
  const GallerySaveResult.ok() : success = true, message = '';

  const GallerySaveResult.fail(this.message) : success = false;

  final bool success;
  final String message;
}

/// 把远程图片/视频保存到系统相册（Android / iOS 通用）。
///
/// 下载到临时文件（带正确扩展名）后交给成熟插件 [Gal] 写入相册；
/// 权限、存储空间、格式等错误由 [GalException] 统一映射成中文提示。
class GallerySaver {
  GallerySaver._();

  /// 保存网络图片到相册
  static Future<GallerySaveResult> saveImageUrl(
    String url, {
    String? fileName,
  }) => _saveFromUrl(url, isVideo: false, fileName: fileName);

  /// 保存网络视频到相册
  static Future<GallerySaveResult> saveVideoUrl(
    String url, {
    String? fileName,
  }) => _saveFromUrl(url, isVideo: true, fileName: fileName);

  static Future<GallerySaveResult> _saveFromUrl(
    String url, {
    required bool isVideo,
    String? fileName,
  }) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty || uri == null) {
      return const GallerySaveResult.fail('文件地址无效，无法保存');
    }

    File? temp;
    try {
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final base = (fileName == null || fileName.trim().isEmpty)
          ? (isVideo ? 'pet_video_$stamp' : 'pet_image_$stamp')
          : fileName.trim();
      // 先以 .tmp 下载（此时还不知道真实格式），拿到 content-type 后改为正确后缀：
      // Gal 要求文件路径必须带扩展名
      final downloading = File('${dir.path}${Platform.pathSeparator}$base.tmp');
      temp = downloading;

      // 流式下载：视频体积大，不整块读进内存
      final client = http.Client();
      String contentType;
      try {
        final response = await client
            .send(http.Request('GET', uri))
            .timeout(Duration(seconds: isVideo ? 180 : 40));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return GallerySaveResult.fail('下载失败（${response.statusCode}）');
        }
        final sink = downloading.openWrite();
        await sink.addStream(response.stream);
        await sink.flush();
        await sink.close();
        contentType = (response.headers['content-type'] ?? '').toLowerCase();
      } finally {
        client.close();
      }

      final mime = _resolveMime(contentType, uri, isVideo);
      final ext = _extFor(mime, isVideo);
      final ready = File('${dir.path}${Platform.pathSeparator}$base.$ext');
      await downloading.rename(ready.path);
      temp = ready;

      // 权限：iOS 首次会弹相册授权；Android 10+ 不需要权限（hasPermission 恒为 true）
      var granted = await Gal.hasPermission();
      if (!granted) granted = await Gal.requestPermission();
      if (!granted) {
        return const GallerySaveResult.fail('未授予相册权限，无法保存到相册');
      }

      if (isVideo) {
        await Gal.putVideo(ready.path);
      } else {
        await Gal.putImage(ready.path);
      }
      return const GallerySaveResult.ok();
    } on TimeoutException {
      return const GallerySaveResult.fail('下载超时，请稍后重试');
    } on GalException catch (e) {
      debugPrint('[GallerySaver] gal error: $e');
      return GallerySaveResult.fail(_galMessage(e.type));
    } catch (e) {
      debugPrint('[GallerySaver] save failed: $e');
      return const GallerySaveResult.fail('保存失败，请稍后重试');
    } finally {
      try {
        if (temp != null && temp.existsSync()) temp.deleteSync();
      } catch (_) {}
    }
  }

  static String _galMessage(GalExceptionType type) {
    switch (type) {
      case GalExceptionType.permissionDenied:
        return '未授予相册权限，请在系统设置中允许后重试';
      case GalExceptionType.notEnoughSpace:
        return '存储空间不足，无法保存';
      case GalExceptionType.notSupportedFormat:
        return '不支持该文件格式，无法保存到相册';
      case GalExceptionType.unexpected:
        return '保存失败，请稍后重试';
    }
  }

  /// 优先用服务端 content-type，取不到再按 URL 后缀推断，最后按媒体类型兜底
  static String _resolveMime(String contentType, Uri uri, bool isVideo) {
    final mime = contentType.split(';').first.trim();
    if (mime.startsWith('image/') || mime.startsWith('video/')) return mime;
    final path = uri.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    switch (dot >= 0 ? path.substring(dot + 1) : '') {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'jpeg':
      case 'jpg':
        return 'image/jpeg';
      case 'webm':
        return 'video/webm';
      case 'mov':
        return 'video/quicktime';
      case 'm4v':
      case 'mp4':
        return 'video/mp4';
    }
    return isVideo ? 'video/mp4' : 'image/jpeg';
  }

  static String _extFor(String mime, bool isVideo) {
    switch (mime) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/gif':
        return 'gif';
      case 'video/webm':
        return 'webm';
      case 'video/quicktime':
        return 'mov';
      case 'image/jpeg':
        return 'jpg';
      case 'video/mp4':
        return 'mp4';
      default:
        return isVideo ? 'mp4' : 'jpg';
    }
  }
}
