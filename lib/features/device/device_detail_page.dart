import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../core/device/device_service.dart';
import '../../core/device/home_device.dart';
import '../../core/device/voice_client.dart';
import '../../core/home/home_timeline_api.dart';
import '../../core/pet/pet_models.dart';
import '../../core/pet/pet_state.dart';
import '../pet/memory_video_player_page.dart';
import '../../shared/widgets/circle_top_bar.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/status_bar_style.dart';
import 'device_theme.dart';

/// 智能饮水机详情页（对齐设计稿）
///
/// 按《JoliPaw 家庭设备接口前端对接文档》对接：
/// - 设备详情：GET /app/home/device/detail/{id}
/// - 运行状态遥测：GET /app/home/device/telemetry/{id}（snake_case 原始 payload）
/// - 云端设备配置：GET / PATCH /app/home/device/iot/config/{homeDeviceId}（单字段）
/// - 标准控制指令：POST /app/home/device/iot/control/by-id/{homeDeviceId}
///   （仅 set_ircut / query_data / clear_alarm / clear_drink）
/// - 设备事件记录：GET /app/home/device/events/{id}?range=7d|30d（近7天/近一个月）
/// - 事件录像：GET /app/home/timeline/media/{mediaId}/url
class DeviceDetailPage extends StatefulWidget {
  final int homeDeviceId;
  final String? initialTitle;

  const DeviceDetailPage({
    super.key,
    required this.homeDeviceId,
    this.initialTitle,
  });

  @override
  State<DeviceDetailPage> createState() => _DeviceDetailPageState();
}

enum _EventRange { week, month }

enum _VoiceState { idle, requesting, active }

class _DeviceDetailPageState extends State<DeviceDetailPage>
    with SingleTickerProviderStateMixin {
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFF9E9699);
  static const Color _blue = Color(0xFF62B6D6);
  static const Color _blueDeep = Color(0xFF4A9FC2);
  static const Color _waterEmpty = Color(0xFFE6E9EB);
  static const Color _cardShadow = Color(0x14000000);
  static const Color _chipBg = Color(0xFFF4F1EE);

  HomeDevice? _device;
  bool _loading = true;
  String? _error;

  /// 遥测 payload（iot 原始下划线字段名 -> 实际值）
  final Map<String, dynamic> _readings = {};

  /// 云端已确认的设备配置（GET/PATCH config），与遥测是两套数据
  final Map<String, dynamic> _config = {};
  bool _controlling = false;

  /// 今日事件时间线
  List<HomeTimelineEvent> _events = [];
  _EventRange _eventRange = _EventRange.week;

  /// 下拉刷新时递增，触发摄像头画面重新取址（凭据可能已过期）
  int _streamRefreshKey = 0;

  /// 3.5 语音对话状态
  _VoiceState _voiceState = _VoiceState.idle;
  VoiceClient? _voiceClient;

  /// 语音对话持续动效（波形跳动）与通话计时
  late final AnimationController _voiceWave;
  Timer? _voiceTimer;
  int _voiceSeconds = 0;

  /// 页面是否已滚动（滚动时给顶部标题栏加阴影区隔内容）
  bool _scrolled = false;

  /// 设备已离线：允许进入详情查看设备信息与历史数据，但控制功能不可用
  bool get _offline => _device != null && !_device!.isOnline;

  @override
  void initState() {
    super.initState();
    _voiceWave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _loadAll();
  }

  /// 更新语音对话状态并联动动效/计时器
  void _setVoiceState(_VoiceState next) {
    if (!mounted) return;
    setState(() {
      _voiceState = next;
      if (next != _VoiceState.active) _voiceSeconds = 0;
    });
    if (next == _VoiceState.idle) {
      _voiceWave.stop();
      _voiceTimer?.cancel();
      _voiceTimer = null;
    } else {
      if (!_voiceWave.isAnimating) _voiceWave.repeat();
      if (next == _VoiceState.active) {
        _voiceTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() => _voiceSeconds++);
        });
      } else {
        _voiceTimer?.cancel();
        _voiceTimer = null;
      }
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
      _streamRefreshKey++;
    });
    await _loadDetail();
    if (!mounted) return;
    await Future.wait([
      _loadTelemetry(),
      _loadConfig(),
      _loadEvents(),
    ]);
  }

  Future<void> _loadDetail() async {
    try {
      final result =
          await DeviceService.getDeviceDetail(id: widget.homeDeviceId);
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (result.isSuccess) {
          _device = result.device;
        } else {
          _error = result.message;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '设备详情解析失败：$e';
      });
    }
  }

  /// 3.3 最新遥测 payload（snake_case 原始字段）
  Future<void> _loadTelemetry() async {
    final result = await DeviceService.getTelemetry(id: widget.homeDeviceId);
    if (!mounted || !result.isSuccess) return;
    setState(() => _readings
      ..clear()
      ..addAll(result.payload));
  }

  /// 3.6 读取云端已确认的设备配置
  Future<void> _loadConfig() async {
    final result =
        await DeviceService.getConfig(homeDeviceId: widget.homeDeviceId);
    if (!mounted || !result.isSuccess) return;
    setState(() => _config
      ..clear()
      ..addAll(result.config));
  }

  /// 3.10 拉取设备事件记录（近7天 / 近一个月），服务端已按发生时间倒序分页
  Future<void> _loadEvents() async {
    final range = _eventRange == _EventRange.week ? '7d' : '30d';
    final page = await DeviceService.getDeviceEvents(
      id: widget.homeDeviceId,
      range: range,
      eventType: '${HomeTimelineApi.defaultEventTypes},cat_detected',
      pageNum: 1,
      pageSize: 100,
    );
    if (!mounted) return;
    setState(() => _events = page?.rows ?? const []);
  }

  /// 3.7 修改一项设备配置（单字段提交，成功后重新读取确认，不乐观更新）
  ///
  /// [silentSuccess] 为 true 时成功不弹提示（底部常驻按钮已有选中态变化），失败仍提示。
  Future<void> _patchConfig(String key, dynamic value,
      {bool silentSuccess = false}) async {
    if (_controlling) return;
    if (_device != null && !_device!.isOnline) {
      _toast('设备离线，无法修改配置');
      return;
    }
    setState(() => _controlling = true);
    final result = await DeviceService.patchConfig(
      homeDeviceId: widget.homeDeviceId,
      key: key,
      value: value,
    );
    if (!mounted) return;
    setState(() => _controlling = false);
    if (result.isSuccess) {
      if (!silentSuccess) _toast('已提交配置，等待设备确认');
      await _loadConfig();
    } else {
      _toast(result.message);
    }
  }

  /// 底部模式 tab：点击在智能模式(auto) / 手动模式(cont) 间切换
  void _toggleMode() {
    final current = _config['mode'] as String?;
    final target = current == 'auto' ? 'cont' : 'auto';
    _patchConfig('mode', target, silentSuccess: true);
  }

  bool get _autoDrainOn {
    final raw = _config['auto_drain'];
    return raw == true || raw.toString().toLowerCase() == 'true';
  }

  /// 底部自动排水 tab：点击切换云端 auto_drain 开关
  void _toggleAutoDrain() =>
      _patchConfig('auto_drain', !_autoDrainOn, silentSuccess: true);

  /// 3.8 下发标准控制指令，按 CommandResult.status 区分提示
  Future<void> _sendCommand(String command,
      {Map<String, dynamic>? params}) async {
    if (_controlling) return;
    if (_device != null && !_device!.isOnline) {
      _toast('设备离线，无法下发指令');
      return;
    }
    setState(() => _controlling = true);
    final result = await DeviceService.sendCommand(
      homeDeviceId: widget.homeDeviceId,
      command: command,
      params: params,
    );
    if (!mounted) return;
    setState(() => _controlling = false);
    _toast(result.message);
    if (result.isSuccess) {
      if (command == 'query_data') {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (mounted) await _loadTelemetry();
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor:
            msg.contains('失败') || msg.contains('离线') || msg.contains('无法')
                ? DeviceColors.error
                : _ink,
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool get _isR2 =>
      (_device?.deviceModel?.toLowerCase() ?? '').contains('r2');

  /// 数值字段安全读取（后端可能返回数字字符串）
  num? _num(String key) {
    final v = _readings[key];
    if (v == null) return null;
    if (v is num) return v;
    return num.tryParse(v.toString().trim());
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.initialTitle ?? _device?.displayName ?? '智能饮水机';
    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: const Color(0xFFF7F8FA),
        extendBodyBehindAppBar: true,
        appBar: CircleTopBar(
          title: title,
          inAppBar: true,
          trailing: _roundAction(Icons.info_outlined, _openInfoSheet),
        ),
        bottomNavigationBar: _buildBottomBar(),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: _sub, fontSize: 14)),
                          const SizedBox(height: 16),
                          TextButton(onPressed: _loadAll, child: const Text('重试')),
                        ],
                      ),
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n is ScrollUpdateNotification) {
                        final scrolled = n.metrics.pixels > 4;
                        if (scrolled != _scrolled) {
                          setState(() => _scrolled = scrolled);
                          return true;
                        }
                      }
                      return false;
                    },
                    child: RefreshIndicator(
                      onRefresh: _loadAll,
                      child: Stack(
                        children: [
                          ListView(
                            padding: EdgeInsets.fromLTRB(
                                16, MediaQuery.of(context).padding.top + 56 + 8, 16, 32),
                            children: [
                              if (_offline) ...[
                                _buildOfflineBanner(),
                                const SizedBox(height: 12),
                              ],
                              _DeviceStreamView(
                                homeDeviceId: widget.homeDeviceId,
                                refreshKey: _streamRefreshKey,
                              ),
                              const SizedBox(height: 16),
                              _buildMetricsGrid(),
                              const SizedBox(height: 16),
                              _buildEventsCard(),
                            ],
                          ),
                          // 顶部青蓝渐变盖在列表之上，滚动时遮住滑上来的内容，
                          // 避免与透明标题栏文字重叠；IgnorePointer 不拦截列表手势
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Container(
                                height:
                                    MediaQuery.of(context).padding.top + 56 + 8,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: _scrolled
                                        ? const [
                                            Color(0xFF9BCBD9),
                                            Color(0xFFBBD8E1),
                                            Color(0xFFC7E0E7),
                                          ]
                                        : const [
                                            Color(0xFF9BCBD9),
                                            Color(0xFFC7E0E7),
                                            Color(0xFFF7F8FA),
                                          ],
                                  ),
                                  boxShadow: _scrolled
                                      ? const [
                                          BoxShadow(
                                            color: Color(0x12000000),
                                            blurRadius: 8,
                                            offset: Offset(0, 3),
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }

  /// 离线横幅：说明当前仅可查看历史数据与设备信息，并提供刷新入口。
  Widget _buildOfflineBanner() {
    final lastOnline = _device?.lastOnline;
    final sub = (lastOnline != null && lastOnline.isNotEmpty)
        ? '上次在线：$lastOnline · 仅可查看设备信息与历史数据'
        : '设备暂不可连接，仅可查看设备信息与历史数据';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF6D8B8)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFFFCE3C8),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.wifi_off_rounded,
              size: 19,
              color: Color(0xFFD98324),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '设备已离线',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB4631B),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sub,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: Color(0xFFB47845),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _bannerAction('刷新', () => _loadAll()),
        ],
      ),
    );
  }

  Widget _bannerAction(String label, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFFECC7A0)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFFB4631B),
          ),
        ),
      ),
    );
  }

  Widget _roundAction(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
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
        child: Icon(icon, size: 17, color: const Color(0xFF2C2C2E)),
      ),
    );
  }

  Widget _metricCard({required Widget child}) {
    return Container(
      height: 116,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _cardShadow,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  /// 2×2 指标卡：水位 / TDS / 今日出水 / 剩余电量
  Widget _buildMetricsGrid() {
    final level = _num('circulation_water_level')?.toInt() ?? 0;
    final tds = _num('tds');
    final intake = _num('water_intake_24h_ml');
    final battery = _num('battery') ?? _device?.battery;
    final pct = (level.clamp(0, 5) * 20);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _metricCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 5; i++) ...[
                          if (i > 0) const SizedBox(width: 3),
                          Icon(
                            Icons.water_drop,
                            size: 18,
                            color: i < level ? _blue : _waterEmpty,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('水位（$pct%）',
                        style: const TextStyle(fontSize: 13, color: _sub)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _metricCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bigValue(tds == null ? '--' : tds.toString(), 'ppm'),
                    const SizedBox(height: 10),
                    const Text('TDS水质',
                        style: TextStyle(fontSize: 13, color: _sub)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _metricCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bigValue(intake == null ? '--' : intake.toString(), 'ml'),
                    const SizedBox(height: 10),
                    const Text('今日出水',
                        style: TextStyle(fontSize: 13, color: _sub)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _metricCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bigValue(battery == null ? '--' : battery.toString(), '%'),
                    const SizedBox(height: 10),
                    const Text('剩余电量',
                        style: TextStyle(fontSize: 13, color: _sub)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _bigValue(String value, String unit) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(value,
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.w600, color: _ink)),
        const SizedBox(width: 3),
        Text(unit,
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w400, color: _ink)),
      ],
    );
  }

  /// 今日事件大卡：标题 + 近七天/近一月切换 + 事件列表
  Widget _buildEventsCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _cardShadow,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('今日事件',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
              ),
              _rangeChip('近七天', _EventRange.week),
              const SizedBox(width: 4),
              _rangeChip('近一月', _EventRange.month),
            ],
          ),
          const SizedBox(height: 8),
          if (_events.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text('暂无事件记录',
                    style: TextStyle(fontSize: 13, color: _sub)),
              ),
            )
          else
            for (var i = 0; i < _events.length; i++) ...[
              _eventRow(_events[i]),
              if (i < _events.length - 1)
                const Divider(height: 1, color: Color(0xFFF0F0F2)),
            ],
        ],
      ),
    );
  }

  Widget _rangeChip(String label, _EventRange range) {
    final selected = _eventRange == range;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: selected
          ? null
          : () {
              setState(() => _eventRange = range);
              _loadEvents();
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? _chipBg : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 12,
                color: selected ? _ink : _sub,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
      ),
    );
  }

  Widget _eventRow(HomeTimelineEvent e) {
    final pets = context.read<PetState>().pets;
    final pet = _matchPet(pets, e.payload.petId ?? e.payload.recognizedId);
    final time = e.occurredAt.length >= 16
        ? e.occurredAt.substring(0, 16)
        : e.occurredAt;
    final media = e.media;
    return Tooltip(
      message: e.description,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: const BoxDecoration(
                color: Color(0xFFEAF6FA),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.water_drop_rounded,
                  size: 12, color: _blueDeep),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 64,
              child: Text(_eventAmount(e),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
            ),
            Expanded(
              child: Text(time,
                  style: const TextStyle(fontSize: 12, color: _sub)),
            ),
            if (media != null && media.mediaId > 0) ...[
              _buildMediaBadge(media),
              const SizedBox(width: 8),
            ],
            _petAvatar(pet?.headimg),
          ],
        ),
      ),
    );
  }

  /// 事件录像角标：点击换取临时播放地址并打开播放器（首页时间线同一套链路）
  Widget _buildMediaBadge(HomeTimelineMedia media) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openEventMedia(media.mediaId),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF3EFF1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.play_arrow_rounded, size: 13, color: _blueDeep),
            const SizedBox(width: 2),
            Text(media.durationLabel,
                style: const TextStyle(fontSize: 10, color: _ink)),
          ],
        ),
      ),
    );
  }

  Future<void> _openEventMedia(int mediaId) async {
    final res = await HomeTimelineApi.fetchMediaUrl(mediaId);
    if (!mounted) return;
    if (!res.isSuccess || res.url.isEmpty) {
      _toast(res.message);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoryVideoPlayerPage(url: res.url),
      ),
    );
  }

  PetInfo? _matchPet(List<PetInfo> pets, String? petId) {
    if (petId == null || petId.isEmpty) return null;
    for (final p in pets) {
      if (p.id.toString() == petId) return p;
    }
    return null;
  }

  /// 行内左侧简短摘要：优先「150ml」数值，否则显示事件类型标签
  String _eventAmount(HomeTimelineEvent e) {
    final m = RegExp(r'(\d+(?:\.\d+)?\s*ml)', caseSensitive: false)
        .firstMatch(e.description);
    if (m != null) return m.group(1)!.replaceAll(' ', '');
    return homeEventTypeLabel(e.eventType);
  }

  Widget _petAvatar(String? url) {
    final fallback = ClipOval(
      child: Image.asset('assets/images/group-1.png',
          width: 34, height: 34, fit: BoxFit.cover),
    );
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: Image.network(
        url,
        width: 34,
        height: 34,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }

  // ==================== 常驻底部控制栏 ====================

  /// 底部常驻控制栏：圆角方块图标 + 明显选中态，对齐设计稿
  Widget _buildBottomBar() {
    final isAuto = (_config['mode'] as String?) != 'cont';
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 12,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_voiceState != _VoiceState.idle) _buildVoiceBanner(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  _buildBarButton(
                    isAuto ? '智能模式' : '手动模式',
                    isAuto ? Icons.auto_awesome : Icons.touch_app_outlined,
                    true,
                    _toggleMode,
                    disabled: _offline,
                  ),
                  _buildBarButton(
                    '语音对话',
                    Icons.mic_none,
                    _voiceState == _VoiceState.active ||
                        _voiceState == _VoiceState.requesting,
                    _toggleVoice,
                    disabled: _offline,
                  ),
                  _buildBarButton(
                    '自动排水',
                    Icons.water_drop_outlined,
                    _autoDrainOn,
                    _toggleAutoDrain,
                    disabled: _offline,
                  ),
                  _buildBarButton(
                    '更多',
                    Icons.expand_more,
                    false,
                    _openMoreSheet,
                    disabled: _offline,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 语音对话持续状态条：连接中显示加载脉冲，通话中显示跳动波形 + 计时
  Widget _buildVoiceBanner() {
    final active = _voiceState == _VoiceState.active;
    final label = active
        ? '语音对话中  ${_formatVoiceDuration(_voiceSeconds)}'
        : '正在连接语音…';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7EEF0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEAD8DD)),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _voiceWave,
            builder: (_, _) => SizedBox(
              width: 30,
              height: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(5, (i) {
                  final phase = (_voiceWave.value + i * 0.18) % 1.0;
                  final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
                  final h = active ? 4.0 + 14.0 * wave : 5.0 + 5.0 * wave;
                  return Container(
                    width: 3,
                    height: h,
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFF8D6778)
                          : const Color(0xFFC5B5BB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: active ? const Color(0xFF8D6778) : _sub,
              ),
            ),
          ),
          if (active)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleVoice,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF8D6778),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text('结束',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  String _formatVoiceDuration(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _buildBarButton(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap, {
    bool disabled = false,
  }) {
    const active = Color(0xFF8D6778);
    final disabledInk = const Color(0xFFC8C2C4);
    final effectiveSelected = selected && !disabled;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _controlling
            ? null
            : (disabled
                ? () => _toast('设备离线，无法控制')
                : onTap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 50,
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: disabled
                    ? const Color(0xFFF3F1F1)
                    : (effectiveSelected ? active : Colors.white),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: effectiveSelected
                        ? const Color(0x338D6778)
                        : const Color(0x14000000),
                    blurRadius: effectiveSelected ? 10 : 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                icon,
                size: 22,
                color: disabled
                    ? disabledInk
                    : (effectiveSelected ? Colors.white : const Color(0xFF9C8E94)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: effectiveSelected ? FontWeight.w600 : FontWeight.w400,
                color: disabled ? disabledInk : (effectiveSelected ? active : _sub),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 3.5 语音对话：申请票据 → 建立 WebRTC 单向喊话 → 维护会话状态
  Future<void> _toggleVoice() async {
    if (_offline) {
      _toast('设备离线，无法语音对话');
      return;
    }
    if (_voiceState == _VoiceState.requesting) return;
    if (_voiceState == _VoiceState.active) {
      await _voiceClient?.stop();
      _setVoiceState(_VoiceState.idle);
      return;
    }
    _setVoiceState(_VoiceState.requesting);
    final result =
        await DeviceService.getVoice(homeDeviceId: widget.homeDeviceId);
    if (!mounted) return;
    if (!result.isSuccess || result.webrtcUrl.isEmpty) {
      _setVoiceState(_VoiceState.idle);
      _toast(result.message.isEmpty ? '语音对话暂不可用' : result.message);
      return;
    }
    final client = _voiceClient ??= VoiceClient(
      onState: (state, message) {
        if (!mounted) return;
        _setVoiceState(state == VoiceCallState.connected
            ? _VoiceState.active
            : (state == VoiceCallState.idle
                ? _VoiceState.idle
                : _VoiceState.requesting));
        if (message != null && message.isNotEmpty) _toast(message);
      },
    );
    await client.start(result.webrtcUrl);
  }

  /// 「更多」面板：更多设置 / 清零饮水量 / 设备信息 / IR-CUT
  void _openMoreSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('更多设置',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 12),
              _buildMoreSettingsSection(),
              if (_isR2) ...[
                const SizedBox(height: 8),
                _buildIrcutSection(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 更多设置（主动上报 / TDS 阈值 / 省电模式 / 重置提醒 / 清零饮水量）—— 初值读云端配置
  Widget _buildMoreSettingsSection() {
    final tds = _config['tds_threshold'];
    final powerSave = _config['power_save'];
    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _controlRow(
            label: '主动上报',
            value: '触发设备立即上报遥测',
            actions: [
              _smallButton('立即上报', () => _sendCommand('query_data')),
            ],
          ),
          const Divider(height: 24),
          _controlRow(
            label: 'TDS 阈值',
            value: tds == null ? '未设置' : _formatPpm(tds.toString()),
            actions: [
              for (final v in [500, 1000, 1500]) ...[
                if (v != 500) const SizedBox(width: 8),
                _smallButton('$v ppm', () => _patchConfig('tds_threshold', v)),
              ],
            ],
          ),
          const Divider(height: 24),
          _controlRow(
            label: '省电模式',
            value: powerSave == null
                ? '未设置'
                : _formatPowerSave((powerSave as num).toInt()),
            actions: [
              _smallButton('关闭', () => _patchConfig('power_save', 0)),
              const SizedBox(width: 8),
              _smallButton('自动', () => _patchConfig('power_save', 1)),
              const SizedBox(width: 8),
              _smallButton('手动', () => _patchConfig('power_save', 2)),
            ],
          ),
          const Divider(height: 24),
          _controlRow(
            label: '重置提醒',
            value: '清除设备告警',
            actions: [
              _smallButton('重置提醒', () => _sendCommand('clear_alarm')),
            ],
          ),
          const Divider(height: 24),
          _controlRow(
            label: '清零饮水量',
            value: '影响后续 24 小时统计',
            actions: [
              _smallButton('清零饮水量', () {
                Navigator.of(context).pop();
                _confirmClear('clear_drink',
                    '饮水量清零会影响后续 24 小时统计，云端历史保留。');
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIrcutSection() {
    return _sectionCard(
      title: 'IR-CUT 控制',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _smallButton('切入 IN', () => _sendCommand('set_ircut',
              params: {'mode': 'manual', 'position': 'in'})),
          _smallButton('切出 OUT', () => _sendCommand('set_ircut',
              params: {'mode': 'manual', 'position': 'out'})),
          _smallButton('恢复自动', () => _sendCommand('set_ircut',
              params: {'mode': 'auto'})),
        ],
      ),
    );
  }

  Widget _sectionCard({
    String? title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null || trailing != null)
            Row(
              children: [
                Expanded(
                  child: Text(title ?? '',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _ink)),
                ),
                ?trailing,
              ],
            ),
          if (title != null || trailing != null) const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _controlRow({
    required String label,
    required String value,
    required List<Widget> actions,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: _ink))),
            Text(value, style: const TextStyle(fontSize: 12, color: _sub)),
          ],
        ),
        const SizedBox(height: 10),
        Row(children: actions),
      ],
    );
  }

  Widget _smallButton(String label, VoidCallback onTap) {
    return OutlinedButton(
      onPressed: _controlling ? null : onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: _blueDeep,
        side: const BorderSide(color: Color(0xFFCBE5F0)),
        backgroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  Future<void> _confirmClear(String command, String message) async {
    final ok = await showConfirmDialog(
      context,
      content: message,
      confirmText: '确认',
      danger: true,
    );
    if (ok && mounted) _sendCommand(command);
  }

  void _openInfoSheet() {
    final d = _device;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('设备信息',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 12),
              if (d != null) ...[
                _infoTile('设备名称', d.displayName),
                _infoTile('型号', d.deviceModel ?? '-'),
                _infoTile('SN', d.sn ?? '-'),
                _infoTile('固件', d.fwVersion ?? '-'),
                _infoTile('在线状态', d.isOnline ? '在线' : '离线'),
                _infoTile('上次在线', d.lastOnline ?? '-'),
                if (d.devicePrice != null)
                  _infoTile('价格', '¥${d.devicePrice!.toStringAsFixed(2)}'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoTile(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
              width: 72,
              child:
                  Text(label, style: const TextStyle(fontSize: 13, color: _sub))),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 13, color: _ink),
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _voiceClient?.stop();
    _voiceTimer?.cancel();
    _voiceWave.dispose();
    super.dispose();
  }
}

String _formatPpm(String raw) => '$raw ppm';

String _formatPowerSave(int level) => switch (level) {
      0 => '关闭',
      1 => '自动',
      2 => '手动',
      _ => '等级 $level',
    };

/// 摄像头实时画面（3.4 获取摄像头播放地址，HLS 地址用 media_kit 播放）
///
/// - 取址不启动推流，播放器连接时按需开流；
/// - 凭据 expiresAt 过期后重新申请，已建立的连接不受影响；
/// - 失败/无画面时给占位与重试，不阻塞页面其它内容。
class _DeviceStreamView extends StatefulWidget {
  final int homeDeviceId;
  final int refreshKey;

  const _DeviceStreamView({
    required this.homeDeviceId,
    required this.refreshKey,
  });

  @override
  State<_DeviceStreamView> createState() => _DeviceStreamViewState();
}

class _DeviceStreamViewState extends State<_DeviceStreamView>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _controller;
  bool _loading = true;
  bool _failed = false;
  String _errorMsg = '';
  Timer? _expiryTimer;
  int _openSeq = 0;
  bool _audioErrorLogged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initPlayer();
    _loadStream();
  }

  Future<void> _initPlayer() async {
    try {
      final player = Player(
        configuration: const PlayerConfiguration(muted: true),
      );
      _controller = VideoController(player);
      _player = player;
      await player.setVolume(0);
      // 摄像头 HLS 的音频轨常编码异常，禁用音频轨（mpv aid=no），
      // 避免因音频解码失败影响 H.264 视频画面渲染。
      await player.setAudioTrack(AudioTrack.no());
      // 播放出错（地址失效 / 视频编码不支持）时展示占位，避免黑屏
      player.stream.error.listen((e) {
        final msg = e.toString();
        // HLS 直播流的音频解码、seek 提示均为良性告警，不视为画面失败
        final lower = msg.toLowerCase();
        if (lower.contains('audio') ||
            lower.contains('cannot seek') ||
            lower.contains('force-seekable')) {
          if (!_audioErrorLogged) {
            _audioErrorLogged = true;
            debugPrint('[DeviceStream] ignore benign error: $msg');
          }
          return;
        }
        debugPrint('[DeviceStream] error: $msg');
        if (mounted) setState(() => _failed = true);
      });
    } catch (e) {
      debugPrint('[DeviceStream] init failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// 3.4 申请播放地址并打开 HLS 流
  Future<void> _loadStream() async {
    final seq = ++_openSeq;
    setState(() {
      _loading = true;
      _failed = false;
      _errorMsg = '';
    });
    final res = await DeviceService.getStream(id: widget.homeDeviceId);
    if (!mounted || seq != _openSeq) return;
    if (!res.isSuccess || res.hlsUrl.isEmpty) {
      setState(() {
        _loading = false;
        _failed = true;
        _errorMsg = res.message.isEmpty ? '摄像头画面暂不可用' : res.message;
      });
      return;
    }
    _scheduleRefresh(res.expiresAt);
    await _openUrl(res.hlsUrl, seq);
  }

  Future<void> _openUrl(String url, int seq) async {
    final player = _player;
    if (player == null) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    try {
      await player.open(Media(url));
      // open 可能重置音轨选择，重新禁用音频轨
      await player.setAudioTrack(AudioTrack.no());
      if (!mounted || seq != _openSeq) return;
      await player.play();
      if (mounted && seq == _openSeq) {
        setState(() {
          _loading = false;
          _failed = false;
        });
      }
    } catch (e) {
      debugPrint('[DeviceStream] open failed: $e');
      if (mounted && seq == _openSeq) {
        setState(() {
          _loading = false;
          _failed = true;
          _errorMsg = '视频加载失败';
        });
      }
    }
  }

  /// 凭据临近过期时重新申请（已建立的连接不受影响，仅影响新建连接）
  void _scheduleRefresh(int? expiresAt) {
    _expiryTimer?.cancel();
    if (expiresAt == null) return;
    final remain = expiresAt - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (remain <= 0) return;
    final delay = Duration(seconds: remain > 60 ? remain - 30 : remain);
    _expiryTimer = Timer(delay, () {
      if (mounted) _loadStream();
    });
  }

  @override
  void didUpdateWidget(covariant _DeviceStreamView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshKey != oldWidget.refreshKey ||
        widget.homeDeviceId != oldWidget.homeDeviceId) {
      _loadStream();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = _player;
    if (player == null) return;
    if (state == AppLifecycleState.paused) {
      player.pause();
    } else if (state == AppLifecycleState.resumed && !_failed) {
      player.play();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        color: const Color(0xFF1E2428),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!_failed && controller != null)
                Video(
                  controller: controller,
                  fit: BoxFit.cover,
                  wakelock: false,
                ),
              if (_loading || _failed)
                Center(
                  child: _failed
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.videocam_off_outlined,
                                size: 30, color: Colors.white60),
                            const SizedBox(height: 8),
                            Text(
                                _errorMsg.isEmpty ? '视频加载失败' : _errorMsg,
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.white70)),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _loadStream,
                              child: const Text('重试',
                                  style: TextStyle(color: Colors.white)),
                            ),
                          ],
                        )
                      : const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white70),
                          ),
                        ),
                ),
              // 左上角「实时画面」标识
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x99000000),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 6, color: Color(0xFFFF5B5B)),
                      SizedBox(width: 4),
                      Text('实时画面',
                          style: TextStyle(fontSize: 10, color: Colors.white)),
                    ],
                  ),
                ),
              ),
              // 右上角刷新（音频轨已禁用，对讲走 3.5 语音通道）
              if (!_failed)
                Positioned(
                  top: 6,
                  right: 6,
                  child: _streamIconButton(Icons.refresh, _loadStream),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _streamIconButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }
}
