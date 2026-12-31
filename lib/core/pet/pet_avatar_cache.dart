import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'pet_models.dart';

/// 宠物数字分身形象本地缓存命中结果。
///
/// 所有路径均为本地绝对路径，供图片组件与 media_kit 直接读取。
class LocalPetAvatar {
  const LocalPetAvatar({
    required this.petId,
    required this.imagePath,
    required this.videos,
  });

  final int petId;
  final String imagePath;
  final List<LocalPetAvatarVideo> videos;

  /// 从命中结果中随机选一个动作视频；无视频时返回 null。
  LocalPetAvatarVideo? randomVideo([Random? random]) {
    if (videos.isEmpty) return null;
    final r = random ?? Random();
    return videos[r.nextInt(videos.length)];
  }
}

class LocalPetAvatarVideo {
  const LocalPetAvatarVideo({required this.action, required this.filePath});

  final String action;
  final String filePath;
}

/// 宠物数字分身形象本地缓存（按 petId 分目录）。
///
/// 目录结构：`{appDocuments}/pet_avatar/{petId}/`
/// ├── avatar.{ext}      形象图片
/// ├── {action}.{ext}    各动作视频
/// └── meta.json         本地索引（命中判定的必须文件）
///
/// 写入采用「临时目录下载全部 → 写 meta.json → 整体替换正式目录」，
/// 失败静默丢弃临时目录；同一 petId 的保存任务去重。
class PetAvatarCache {
  PetAvatarCache._();

  static final PetAvatarCache instance = PetAvatarCache._();

  final Set<int> _saving = <int>{};

  Future<Directory> _rootDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/pet_avatar');
  }

  Directory _petDir(String root, int petId) => Directory('$root/$petId');

  Directory _tmpDir(String root, int petId) => Directory('$root/$petId.tmp');

  /// 读取本地缓存并校验完整性（meta.json + 图片 + 全部视频文件存在且 > 0）。
  /// 任一条件不满足返回 null（视为未命中）。
  Future<LocalPetAvatar?> load(int petId) async {
    try {
      final root = await _rootDir();
      final dir = _petDir(root.path, petId);
      final metaFile = File('${dir.path}/meta.json');
      if (!await metaFile.exists()) return null;
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map) return null;
      final metaPetId = meta['petId'];
      final parsedPetId = metaPetId is num
          ? metaPetId.toInt()
          : int.tryParse('$metaPetId');
      if (parsedPetId != petId) return null;

      final imgFile = meta['imgFile']?.toString() ?? '';
      if (imgFile.isEmpty) return null;
      final imagePath = '${dir.path}/$imgFile';
      if (!await _isNonEmptyFile(imagePath)) return null;

      final rawVideos = meta['videos'];
      final videos = <LocalPetAvatarVideo>[];
      if (rawVideos is List) {
        for (final e in rawVideos) {
          if (e is! Map) return null;
          final action = e['action']?.toString() ?? '';
          final file = e['file']?.toString() ?? '';
          if (action.isEmpty || file.isEmpty) return null;
          final path = '${dir.path}/$file';
          if (!await _isNonEmptyFile(path)) return null;
          videos.add(LocalPetAvatarVideo(action: action, filePath: path));
        }
      }
      return LocalPetAvatar(
        petId: petId,
        imagePath: imagePath,
        videos: videos,
      );
    } catch (e) {
      debugPrint('[PetAvatarCache] load($petId) error: $e');
      return null;
    }
  }

  Future<bool> _isNonEmptyFile(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return false;
      return (await f.length()) > 0;
    } catch (_) {
      return false;
    }
  }

  /// 后台异步保存：下载图片与全部 action 视频到临时目录，成功后写 meta.json
  /// 并整体替换正式目录。不抛异常，失败静默丢弃临时目录。
  /// 同一 petId 已有保存进行中时跳过。
  Future<void> saveAsync(int petId, PetUserShow data) async {
    if (!_saving.add(petId)) {
      debugPrint('[PetAvatarCache] saveAsync($petId) already running, skip');
      return;
    }
    Directory? tmp;
    try {
      final root = await _rootDir();
      if (!await root.exists()) await root.create(recursive: true);
      final dir = _petDir(root.path, petId);
      tmp = _tmpDir(root.path, petId);
      if (await tmp.exists()) await tmp.delete(recursive: true);
      await tmp.create(recursive: true);

      // 图片
      final imgName = 'avatar${_extFromUrl(data.imgUrl, '.png')}';
      if (!await _download(data.imgUrl, '${tmp.path}/$imgName')) return;

      // 全部动作视频
      final videoEntries = <Map<String, dynamic>>[];
      for (final v in data.videos) {
        final name = '${_safeName(v.action)}${_extFromUrl(v.mediaUrl, '.mp4')}';
        if (!await _download(v.mediaUrl, '${tmp.path}/$name')) return;
        videoEntries.add({'action': v.action, 'file': name});
      }

      // 全部下载成功才写 meta.json
      final meta = {
        'petId': petId,
        'savedAt': DateTime.now().toIso8601String(),
        'imgFile': imgName,
        'videos': videoEntries,
      };
      await File('${tmp.path}/meta.json')
          .writeAsString(jsonEncode(meta));

      // 原子替换：旧目录先挪开，临时目录转正，再删旧目录
      final backup = Directory('$root/$petId.old');
      if (await backup.exists()) await backup.delete(recursive: true);
      if (await dir.exists()) await dir.rename(backup.path);
      await tmp.rename(dir.path);
      if (await backup.exists()) await backup.delete(recursive: true);
      tmp = null;
      debugPrint('[PetAvatarCache] saveAsync($petId) done, '
          'videos=${videoEntries.length}');
    } catch (e) {
      debugPrint('[PetAvatarCache] saveAsync($petId) failed: $e');
    } finally {
      if (tmp != null && await tmp.exists()) {
        try {
          await tmp.delete(recursive: true);
        } catch (_) {}
      }
      _saving.remove(petId);
    }
  }

  /// URL 直连 GET 下载到指定文件；404/403/空响应视为失败。
  Future<bool> _download(String url, String destPath) async {
    if (url.trim().isEmpty) return false;
    try {
      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        debugPrint('[PetAvatarCache] download failed status=${resp.statusCode} '
            'url=$url');
        return false;
      }
      await File(destPath).writeAsBytes(resp.bodyBytes);
      return true;
    } catch (e) {
      debugPrint('[PetAvatarCache] download error url=$url err=$e');
      return false;
    }
  }

  /// 取 URL 路径后缀（含点号），无有效后缀时返回默认值。
  String _extFromUrl(String url, String fallback) {
    try {
      final path = Uri.parse(url).path;
      final dot = path.lastIndexOf('.');
      if (dot >= 0) {
        final ext = path.substring(dot).toLowerCase();
        // 只接受常见图片/视频扩展名，避免异常后缀
        if (RegExp(r'^\.(png|jpg|jpeg|webp|gif|mp4|mov|m4v|webm)$')
            .hasMatch(ext)) {
          return ext;
        }
      }
    } catch (_) {}
    return fallback;
  }

  String _safeName(String action) =>
      action.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  /// 清理单个 petId 的本地缓存（含临时目录）。
  Future<void> clear(int petId) async {
    try {
      final root = await _rootDir();
      for (final d in [_petDir(root.path, petId), _tmpDir(root.path, petId)]) {
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[PetAvatarCache] clear($petId) error: $e');
    }
  }

  /// 清理全部本地缓存（退出登录 / 切换账号）。
  Future<void> clearAll() async {
    try {
      final root = await _rootDir();
      if (await root.exists()) await root.delete(recursive: true);
    } catch (e) {
      debugPrint('[PetAvatarCache] clearAll error: $e');
    }
  }
}
