import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../auth/auth_service.dart';
import '../http/api_client.dart';
import 'pet_avatar_cache.dart';
import 'pet_models.dart';

/// 宠物列表与展示状态。
///
/// 登录后由首页触发 [loadPets]：先拉 /app/pet/list，默认选中默认宠物，
/// 再按 petId 查本地缓存（命中直接用本地资源，不再请求接口）；未命中时调
/// /app/pet/queryAvatar/{petId} 拿到数字分身形象，先展示图片、随机一个 action
/// 视频异步加载后切换播放，并在后台异步下载图片与全部视频落盘，下次本地命中。
/// 首页顶部的宠物切换条通过 [selectPet] 切换，切换后重新加载对应宠物的展示信息
/// （并调用 /app/pet/setDefaultPet 持久化默认宠物，与 f-cat 行为一致）。
class PetState extends ChangeNotifier {
  List<PetInfo> _pets = [];
  int _selectedIndex = 0;
  bool _loaded = false;
  bool _loading = false;

  String? _mediaUrl;
  String? _coverUrl;
  List<String> _words = [];

  /// 当前封面 / 视频是否为本地缓存文件（true → Image.file / Media(本地路径)）。
  bool _coverIsLocal = false;
  bool _mediaIsLocal = false;

  /// 展示信息请求序号：快速切换宠物时，用序号丢弃过期响应，避免旧宠物的
  /// 视频/封面覆盖当前选中宠物。
  int _showEpoch = 0;

  PetState() {
    // 登录态变化时（退出登录）重置，便于重新登录后再次拉取
    AuthService.instance.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (!AuthService.instance.loggedIn) {
      _pets = [];
      _selectedIndex = 0;
      _mediaUrl = null;
      _coverUrl = null;
      _words = [];
      _coverIsLocal = false;
      _mediaIsLocal = false;
      _loaded = false;
      _loading = false;
      notifyListeners();
      // 退出登录 / 切换账号：清理本地形象缓存，避免跨账号残留
      PetAvatarCache.instance.clearAll();
      return;
    }
    // 登录态恢复完成（冷启动时 AuthService 异步回填令牌）后再补拉一次：
    // 否则首页 initState 里那一次 loadPets 可能因为令牌还没恢复而空跑，
    // 之后没有任何地方再触发，页面就一直是空的。
    if (_pets.isEmpty && !_loading) loadPets();
  }

  List<PetInfo> get pets => _pets;
  int get selectedIndex => _selectedIndex;
  bool get isLoaded => _loaded;
  bool get isEmpty => _pets.isEmpty;
  bool get isNotEmpty => _pets.isNotEmpty;

  /// 当前选中的宠物（可能为 null）。
  PetInfo? get selectedPet =>
      (_pets.isNotEmpty && _selectedIndex < _pets.length)
          ? _pets[_selectedIndex]
          : null;

  /// 顶部视频地址（本地缓存文件路径或远端 mediaUrl，随机 action）。
  String? get mediaUrl => _mediaUrl;

  /// 封面图地址（本地缓存文件路径或远端 imgUrl，其次列表自带兜底图）。
  String? get coverUrl => _coverUrl;

  /// 封面是否为本地文件（缓存命中）。
  bool get coverIsLocal => _coverIsLocal;

  /// 视频是否为本地文件（缓存命中）。
  bool get mediaIsLocal => _mediaIsLocal;

  List<String> get words => _words;

  /// 切换选中宠物，重新加载对应展示信息并持久化默认宠物。
  void selectPet(int index) {
    if (index < 0 || index >= _pets.length || index == _selectedIndex) return;
    _selectedIndex = index;
    // 立即清掉上一个宠物的展示信息，否则切换瞬间顶部仍是旧宠物的视频，
    // 与新宠物昵称对不上号（先用列表自带封面兜底，请求返回后再补全）。
    _mediaUrl = null;
    _coverUrl = null;
    _coverIsLocal = false;
    _mediaIsLocal = false;
    _words = [];
    // 未就绪 / 下载期间由首页显示 cat.png 占位，不先用真实照片抢占
    notifyListeners();
    _loadShowForSelected();
    _setDefaultPet(_pets[index].id);
  }

  /// 添加/编辑宠物后强制重新拉取列表（loadPets 在加载中时会跳过）。
  Future<void> refresh() async {
    _loaded = false;
    await loadPets();
  }

  Future<void> loadPets() async {
    debugPrint('[PetState] loadPets called');
    if (_loading) return;
    _loading = true;
    try {
      // 无 Token 时不发起请求（未登录 / 测试环境），直接结束加载
      final token = await AuthService.getAccessToken();
      if (token == null || token.isEmpty) {
        // 不标记已加载：此时多半是登录态还在恢复，留待 _onAuthChanged 补拉。
        // 早先这里写成 _loaded = true，会让首页后续的「未加载才拉」判断永远跳过，
        // 宠物数据就一直为空。
        debugPrint('[PetState] no access token, skip');
        _loading = false;
        notifyListeners();
        return;
      }
      final res = await ApiClient.instance.get('/app/pet/list');
      debugPrint(
          '[PetState] /app/pet/list isSuccess=${res.isSuccess} msg=${res.message}');
      if (res.isSuccess && res.data is List) {
        final raw = res.data as List;
        // 打印首条原始数据，便于核对后端字段名/类型（列表为空时不打印）
        debugPrint('[PetState] list raw[0]=${raw.isNotEmpty ? raw.first : null}');
        _pets = [];
        for (final e in raw) {
          if (e is! Map) continue;
          try {
            _pets.add(PetInfo.fromJson(Map<String, dynamic>.from(e)));
          } catch (err) {
            // 单条解析失败不再拖垮整个列表
            debugPrint('[PetState] parse pet error: $err item=$e');
          }
        }
        debugPrint('[PetState] pets=${_pets.length}');
        final defaultIdx = _pets.indexWhere((p) => p.isDefault);
        _selectedIndex = defaultIdx >= 0 ? defaultIdx : 0;
        // 列表刷新后展示信息作废，重新拉取，避免残留上一个宠物的视频
        _mediaUrl = null;
        _coverUrl = null;
        _coverIsLocal = false;
        _mediaIsLocal = false;
        _words = [];
        await _loadShowForSelected();
      }
    } catch (e) {
      debugPrint('[PetState] loadPets error: $e');
    }
    _loaded = true;
    _loading = false;
    notifyListeners();
  }

  Future<void> _setDefaultPet(int petId) async {
    try {
      await ApiClient.instance.post('/app/pet/setDefaultPet/$petId');
    } catch (e) {
      debugPrint('[PetState] setDefaultPet error: $e');
    }
  }

  /// 按 petId 加载数字分身形象：
  /// 1) 先查本地缓存，命中则直接用本地图片 + 随机本地视频，不请求接口；
  /// 2) 未命中调 /app/pet/queryAvatar/{petId}，code=200 且 data!=null 时
  ///    立即展示远端图片，随机一个 action 视频异步加载（由 _HeroVideo 执行），
  ///    并后台异步下载图片与全部视频落盘（下次读取命中本地）；
  /// 3) data=null（未就绪）不写缓存，展示兜底图。
  Future<void> _loadShowForSelected() async {
    final pet = selectedPet;
    if (pet == null) return;
    final epoch = ++_showEpoch;
    final petId = pet.id;
    // 未就绪 / 下载期间不设真实照片，由首页显示 cat.png 占位
    _coverUrl = null;
    _coverIsLocal = false;
    _mediaUrl = null;
    _mediaIsLocal = false;
    _words = [];

    // 1) 本地缓存优先
    try {
      final local = await PetAvatarCache.instance.load(petId);
      if (epoch != _showEpoch) return;
      if (local != null) {
        final pick = local.randomVideo();
        _coverUrl = local.imagePath;
        _coverIsLocal = true;
        _mediaUrl = pick?.filePath;
        _mediaIsLocal = pick != null;
        debugPrint(
            '[PetState] avatar local hit petId=$petId video=${pick?.action}');
        notifyListeners();
        return;
      }
    } catch (e) {
      debugPrint('[PetState] load avatar cache error: $e');
    }

    // 2) 本地未命中：请求 queryAvatar
    try {
      final res =
          await ApiClient.instance.get('/app/pet/queryAvatar/$petId');
      debugPrint(
          '[PetState] /app/pet/queryAvatar/$petId isSuccess=${res.isSuccess} '
          'msg=${res.message} data=${res.data}');
      // 响应回来时已切到别的宠物：丢弃，避免旧宠物数据覆盖当前选中项
      if (epoch != _showEpoch) return;
      if (res.isSuccess && res.isMap) {
        final show = PetUserShow.fromJson(res.asMap);
        // data.petId 与请求不一致时以请求 petId 为缓存键并记录告警
        if (show.petId != 0 && show.petId != petId) {
          debugPrint('[PetState] queryAvatar petId mismatch: '
              'expect=$petId got=${show.petId}');
        }
        if (show.imgUrl.isNotEmpty) {
          // 展示异步：先展示图片，视频由 _HeroVideo 随机一个 action 异步加载
          _coverUrl = show.imgUrl;
          _coverIsLocal = false;
          // 预先随机一个视频路径交给 _HeroVideo 打开；失败由播放器保持图片
          if (show.videos.isNotEmpty) {
            final pick = show.videos[Random().nextInt(show.videos.length)];
            _mediaUrl = pick.mediaUrl;
            _mediaIsLocal = false;
          }
          // 保存异步：后台下载图片与全部视频，不阻塞展示
          unawaited(PetAvatarCache.instance.saveAsync(petId, show));
        }
        // 否则（imgUrl 为空）保持兜底图
      } else if (!res.isSuccess) {
        // code=500：宠物不存在 / 无权查看，展示兜底图（不写缓存）
        debugPrint('[PetState] queryAvatar failed: ${res.message}');
      } else {
        // code=200 且 data=null：未就绪，不写缓存、展示兜底图
      }
    } catch (e) {
      debugPrint('[PetState] loadShow error: $e');
    }
    if (epoch != _showEpoch) return;
    debugPrint(
        '[PetState] => mediaUrl=$_mediaUrl coverUrl=$_coverUrl '
        'local=$_coverIsLocal/$_mediaIsLocal');
    notifyListeners();
  }
}
