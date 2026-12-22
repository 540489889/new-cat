import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/http/api_client.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 消息中心入口：系统消息 / 宠物消息 / 设备消息 三类入口。
/// 视觉对齐设计稿：浅灰背景 + 自定义圆形返回按钮导航栏 + 三张独立白色圆角卡
/// （左侧圆形图标 + 标题/标签 + 副标题，右侧时间 + 未读红点）。
/// 红点按 `/app/msg/count` 的未读统计动态显示：有未读才显示红点。
class NewsPage extends StatefulWidget {
  const NewsPage({super.key});

  static const Color _bg = Color(0xFFF5F5F7);
  static const Color _ink = Color(0xFF1C1C1E);
  static const Color _sub = Color(0xFF9B9BA1);
  static const Color _time = Color(0xFFB3B3B8);
  static const Color _tagBg = Color(0xFFF2F2F4);
  static const Color _tagFg = Color(0xFF86868B);
  static const Color _dot = Color(0xFFE4665B);

  /// 三个分类入口的基础配置（图标 / 标题 / 标签 / 类型）。
  /// 副标题与时间改为从 `/app/msg/list` 动态取最新一条消息，不再写死演示文案。
  static const List<_NewsEntry> _entries = [
    _NewsEntry(
      iconAsset: 'assets/images/icon/ff1.png',
      title: '系统消息',
      tag: '官方',
      type: 'notice',
    ),
    _NewsEntry(
      iconAsset: 'assets/images/icon/ff2.png',
      title: '宠物消息',
      tag: '宠物',
      type: 'pet',
    ),
    _NewsEntry(
      iconAsset: 'assets/images/icon/ff3.png',
      title: '设备消息',
      tag: '设备',
      type: 'device',
    ),
  ];

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  /// 各分类是否有未读消息（key: pet / device / notice）
  Map<String, bool> _unreadByType = const {};

  /// 各分类最新一条消息预览（副标题 + 时间），来自 `/app/msg/list`
  Map<String, ({String subtitle, String time})> _previewByType = const {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadUnread(), _loadPreviews()]);
  }

  Future<void> _loadUnread() async {
    final res = await ApiClient.instance.get('/app/msg/count');
    debugPrint(
      '[MsgCount] success=${res.isSuccess} code=${res.code} '
      'msg=${res.message} data=${res.data}',
    );
    if (!mounted || !res.isSuccess) return;
    setState(() => _unreadByType = _parseUnreadByType(res.data));
  }

  /// 拉取每个分类的最新一条消息，作为卡片副标题与时间。
  Future<void> _loadPreviews() async {
    final previews =
        <String, ({String subtitle, String time})>{};
    await Future.wait(NewsPage._entries.map((entry) async {
      final res = await ApiClient.instance.get(
        '/app/msg/list',
        queryParams: {'page': 1, 'pageSize': 1, 'type': entry.type},
      );
      if (!res.isSuccess) return;
      final data = res.data;
      List<dynamic> records;
      if (data is List) {
        records = data;
      } else if (res.isMap) {
        final m = res.asMap;
        final inner = m['records'] ?? m['list'] ?? m['data'];
        records = inner is List ? inner : const [];
      } else {
        records = const [];
      }
      if (records.isEmpty || records.first is! Map) return;
      final item = Map<String, dynamic>.from(records.first as Map);
      final content =
          (item['content'] ?? item['message'] ?? item['title'] ?? '')
              .toString()
              .trim();
      final rawTime =
          (item['createTime'] ?? item['sendTime'] ?? item['time'] ?? '')
              .toString();
      previews[entry.type] = (
        subtitle: content.isEmpty ? '查看消息详情' : content,
        time: _formatPreviewTime(rawTime),
      );
    }));
    if (!mounted) return;
    setState(() => _previewByType = previews);
  }

  /// 预览时间：当天显示 HH:mm，跨年显示 yyyy-MM-dd，否则 MM-dd；
  /// 解析失败则原样返回（空字符串不显示）。
  String _formatPreviewTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    try {
      final dt = DateTime.parse(s).toLocal();
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        return '${two(dt.hour)}:${two(dt.minute)}';
      }
      if (dt.year == now.year) return '${two(dt.month)}-${two(dt.day)}';
      return '${dt.year}-${two(dt.month)}-${two(dt.day)}';
    } catch (_) {
      return s;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: NewsPage._bg,
        body: Column(
          children: [
            const CircleTopBar(title: '消息'),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: NewsPage._entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final entry = NewsPage._entries[index];
                  final preview = _previewByType[entry.type];
                  return _NewsCard(
                    entry: entry,
                    subtitle: preview?.subtitle ?? '暂无消息',
                    time: preview?.time ?? '',
                    unread: _unreadByType[entry.type] ?? false,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DeviceNewsPage(type: entry.type),
                        ),
                      );
                      // 列表页读完消息返回后重新拉取未读统计与预览
                      if (mounted) _loadAll();
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 解析 `/app/msg/count` 返回，兼容多种统计结构，得到各分类是否有未读：
/// - `[{type: "pet", count: 2}]` / `[{type: "pet", unreadCount: 2}]`
/// - `[{type: "pet", status: 0, count: 2}, ...]`（status=0 视为未读分组）
/// - `{"pet": 2, "device": 0}` / `{"data": [...]}` / `{"rows": [...]}`
Map<String, bool> _parseUnreadByType(dynamic raw) {
  final result = <String, bool>{};
  if (raw == null) return result;

  void applyRows(List list) {
    for (final e in list) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final type = _pickString(m, const [
        'type',
        'msgType',
        'category',
        'classify',
        'messageType',
      ]);
      if (type == null || type.isEmpty) continue;
      final unread = _isUnreadCountEntry(m);
      // 同分类多条分组（如已读/未读各一行）时取「或」
      result[type] = (result[type] ?? false) || unread;
    }
  }

  if (raw is List) {
    applyRows(raw);
  } else if (raw is Map) {
    final m = Map<String, dynamic>.from(raw);
    final nested = m['rows'] ?? m['list'] ?? m['records'] ?? m['data'];
    if (nested is List) {
      applyRows(nested);
    } else if (m.keys.any((k) => const ['pet', 'device', 'notice']
        .contains(k.toString()))) {
      // 直接以分类为 key 的映射：{"pet": 2, "device": 0}
      for (final entry in m.entries) {
        final v = entry.value;
        bool unread = false;
        if (v is num) {
          unread = v > 0;
        } else if (v is bool) {
          unread = v;
        } else if (v is String) {
          unread =
              v.toLowerCase() == 'true' || (int.tryParse(v) ?? 0) > 0;
        } else if (v is Map) {
          unread = _isUnreadCountEntry(Map<String, dynamic>.from(v));
        } else if (v is List) {
          unread = v.any(
            (item) =>
                item is Map &&
                _isUnreadCountEntry(Map<String, dynamic>.from(item)),
          );
        }
        result[entry.key.toString()] = unread;
      }
    }
  }
  return result;
}

String? _pickString(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null && v.toString().isNotEmpty) return v.toString();
  }
  return null;
}

/// 单条统计记录是否表示「存在未读」。
bool _isUnreadCountEntry(Map<String, dynamic> m) {
  // 显式未读字段优先
  for (final k in const [
    'unreadCount',
    'unreadNum',
    'unread',
    'unRead',
    'unReadCount',
    'noRead',
    'noReadCount',
    'notRead',
  ]) {
    if (m.containsKey(k)) {
      final v = m[k];
      if (v is bool) return v;
      final n = v is num ? v : int.tryParse(v?.toString() ?? '');
      if (n != null) return n > 0;
    }
  }
  // 带状态分组：status=0 通常表示未读，status=1 表示已读
  if (m.containsKey('status')) {
    final s = m['status']?.toString();
    final count = _pickCount(m);
    return (s == '0' || s?.toLowerCase() == 'unread') && count > 0;
  }
  // 只有数量字段时按未读数量理解
  return _pickCount(m) > 0;
}

int _pickCount(Map<String, dynamic> m) {
  for (final k in const ['count', 'total', 'num', 'number', 'cnt']) {
    final v = m[k];
    if (v is num) return v.toInt();
    final n = int.tryParse(v?.toString() ?? '');
    if (n != null) return n;
  }
  return 0;
}

/// 消息中心单条入口数据（静态配置部分）。
class _NewsEntry {
  final String iconAsset;
  final String title;
  final String tag;
  final String type;

  const _NewsEntry({
    required this.iconAsset,
    required this.title,
    required this.tag,
    required this.type,
  });
}

/// 消息分类卡片：图标 + 标题/标签 + 副标题 + 右侧时间/未读红点。
class _NewsCard extends StatelessWidget {
  final _NewsEntry entry;
  final String subtitle;
  final String time;
  final bool unread;
  final VoidCallback onTap;

  const _NewsCard({
    required this.entry,
    required this.subtitle,
    required this.time,
    required this.unread,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Image.asset(
              entry.iconAsset,
              width: 46,
              height: 46,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        entry.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: NewsPage._ink,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: NewsPage._tagBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          entry.tag,
                          style: const TextStyle(
                            fontSize: 11,
                            color: NewsPage._tagFg,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: NewsPage._sub,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    time,
                    style: const TextStyle(
                      fontSize: 12,
                      color: NewsPage._time,
                    ),
                  ),
                  if (unread)
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: NewsPage._dot,
                        shape: BoxShape.circle,
                      ),
                    )
                  else
                    const SizedBox(height: 6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 消息列表页（对齐参考项目 f-cat 的 device_news.dart）：
/// 分页加载 `GET /app/msg/list`，支持全部已读、单条已读。
class DeviceNewsPage extends StatefulWidget {
  /// pet / device / notice
  final String type;

  const DeviceNewsPage({super.key, required this.type});

  @override
  State<DeviceNewsPage> createState() => _DeviceNewsPageState();
}

class _DeviceNewsPageState extends State<DeviceNewsPage> {
  static const Color _bg = Color(0xFFF5F5F7);
  static const Color _ink = Color(0xFF1C1C1E);
  static const Color _sub = Color(0xFF9B9BA1);
  static const Color _timeColor = Color(0xFFB3B3B8);
  static const Color _bubbleText = Color(0xFF333333);

  static const int _pageSize = 20;

  final List<Map<String, dynamic>> _items = [];
  final ScrollController _scrollCtrl = ScrollController();
  int _page = 1;
  bool _loading = false;
  bool _hasMore = true;
  bool _initialLoading = true;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 120) {
      if (!_loading && _hasMore) _load();
    }
  }

  String get _title => switch (widget.type) {
        'pet' => '宠物消息',
        'device' => '设备消息',
        'notice' => '系统消息',
        _ => '消息',
      };

  /// 左侧圆形头像图标（沿用消息中心的三张切图）
  String get _iconAsset => switch (widget.type) {
        'pet' => 'assets/images/icon/ff2.png',
        'device' => 'assets/images/icon/ff3.png',
        _ => 'assets/images/icon/ff1.png',
      };

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _page = 1;
        _hasMore = true;
        _items.clear();
      }
    });
    final res = await ApiClient.instance.get(
      '/app/msg/list',
      queryParams: {
        'page': _page,
        'pageSize': _pageSize,
        'type': widget.type,
      },
    );
    if (!mounted) return;
    if (res.isSuccess) {
      final List<dynamic> records;
      final data = res.data;
      if (data is List) {
        records = data;
      } else if (res.isMap) {
        final m = res.asMap;
        final inner = m['records'] ?? m['list'] ?? m['data'];
        records = inner is List ? inner : const [];
      } else {
        records = const [];
      }
      setState(() {
        _items.addAll(
          records.whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
        );
        _hasMore = records.length >= _pageSize;
        if (_hasMore) _page += 1;
        _loading = false;
        _initialLoading = false;
      });
    } else {
      setState(() {
        _loading = false;
        _initialLoading = false;
        _hasMore = false;
      });
      TToast.showText(res.message, context: context);
    }
  }

  /// 全部已读
  Future<void> _readAll() async {
    final res = await ApiClient.instance.post(
      '/app/msg/read/all',
      body: {'type': widget.type},
    );
    if (!mounted) return;
    if (res.isSuccess) {
      setState(() {
        for (final item in _items) {
          item['isRead'] = 1;
        }
      });
      TToast.showSuccess('已全部标记为已读', context: context);
    } else {
      TToast.showText(res.message, context: context);
    }
  }

  /// 单条已读
  Future<void> _readOne(Map<String, dynamic> item) async {
    if (_isRead(item)) return;
    final id = item['id'];
    if (id == null) return;
    final res = await ApiClient.instance.post('/app/msg/read/$id');
    if (!mounted) return;
    if (res.isSuccess) {
      setState(() => item['isRead'] = 1);
    }
  }

  bool _isRead(Map<String, dynamic> item) {
    final v = item['isRead'];
    return v == 1 || v == true || v == '1';
  }

  String _titleOf(Map<String, dynamic> item) =>
      (item['title'] ?? item['deviceName'] ?? '通知').toString();

  String _contentOf(Map<String, dynamic> item) =>
      (item['content'] ?? item['message'] ?? '').toString();

  String _timeOf(Map<String, dynamic> item) =>
      (item['createTime'] ?? item['sendTime'] ?? item['time'] ?? '').toString();

  /// `2026-11-09 08:35:13` / ISO 时间 → `2026年11月9日 08:35:13`
  String _formatTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    try {
      final dt = DateTime.parse(s).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}年${dt.month}月${dt.day}日 '
          '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    } catch (_) {
      return s;
    }
  }

  /// 顶部右侧「…」按钮，点击弹出操作面板（全部已读 / 取消）
  Widget _buildMoreButton() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _showMoreMenu,
      child: Container(
        width: 40,
        height: 40,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 10,
              offset: Offset(0, 2),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.more_horiz,
          size: 20,
          color: Color(0xFF2C2C2E),
        ),
      ),
    );
  }

  void _showMoreMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  _readAll();
                },
                child: const SizedBox(
                  height: 52,
                  child: Center(
                    child: Text(
                      '全部已读',
                      style: TextStyle(fontSize: 15, color: _ink),
                    ),
                  ),
                ),
              ),
              Container(height: 1, color: const Color(0xFFF0F0F2)),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(sheetCtx).pop(),
                child: const SizedBox(
                  height: 52,
                  child: Center(
                    child: Text(
                      '取消',
                      style: TextStyle(fontSize: 15, color: _sub),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        body: Column(
          children: [
            CircleTopBar(title: _title, trailing: _buildMoreButton()),
            Expanded(
              child: _initialLoading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : _items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 60),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Image.asset(
                                  'assets/images/icon/f-none.png',
                                  width: 60,
                                  height: 60,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 18),
                                const Text(
                                  '你没有任何消息',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF2C2C2E),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  '你收到的消息将显示在这里。',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: _sub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 28),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            final time = _formatTime(_timeOf(item));
                            final content = _contentOf(item);
                            final bodyText = content.isNotEmpty
                                ? content
                                : _titleOf(item);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (time.isNotEmpty) ...[
                                  Center(
                                    child: Text(
                                      time,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _timeColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _readOne(item),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Image.asset(
                                        _iconAsset,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.contain,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.fromLTRB(
                                              16, 14, 16, 14),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                          ),
                                          child: Text(
                                            bodyText,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              height: 1.65,
                                              color: _bubbleText,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
