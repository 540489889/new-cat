import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/agent/agent_activity.dart';
import '../../core/agent/agent_feed_api.dart';
import '../../core/daily/daily_report_api.dart';
import '../../core/family/family_state.dart';
import '../../core/home/home_timeline_api.dart';
import '../../core/pet/pet_state.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/no_pet_guide.dart';
import '../../shared/widgets/pet_header_row.dart';
import '../pet/memory_video_player_page.dart';

/// 首页：顶部沉浸式宠物视频区（全宽、延伸到状态栏后面），
/// 切换条叠加在视频之上；其余内容待填充。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// 视频底色驱动的页面背景色；初始给一个暖灰底色，避免首屏白闪，
  /// 待封面/视频取色后更新为视频真实底色。
  /// 页面固定背景色（不再跟随视频取色动态变化）。
  static const Color _bgColor = Color(0xFFEFE9E6);

  /// 头图是否锁定为全屏：默认即为全屏，点画面或上滑退出，退出后点视频可再次进入。
  bool _heroLocked = true;

  /// 内容面板顶边相对视频底边的上移量（圆角压在视频下沿形成衔接）。
  static const double _kPanelOverlap = 44;

  /// 今日 AI 日报摘要（`/app/dailyReport/today` 的 summary）
  String? _dailySummary;

  /// 日报生成时间（接口 createdAt，格式化为「11月30日 07:00」）
  String? _dailyReportTime;

  /// 日报健康标签（接口 tags）
  List<String> _dailyTags = const [];

  /// 日报请求中标记（防重入）
  bool _dailyLoading = false;

  /// 日报接口成功但暂无内容（如当日尚未生成）
  bool _dailyEmpty = false;

  /// 日报加载失败提示（接口失败时非空）
  String? _dailyError;

  /// 账号尚未加入家庭（后端返回「未找到所属家庭」），此时不自动重试
  bool _dailyNoFamily = false;

  /// 空数据/失败时的自动重试定时器
  Timer? _dailyRetryTimer;

  /// 已自动重试次数（上限 3 次）
  int _dailyRetryCount = 0;

  /// 家庭状态引用：家庭创建/加入成功后立刻重拉日报
  FamilyState? _familyState;

  /// 宠物状态引用：无宠物 → 有宠物后重拉日报与动态
  PetState? _petState;

  /// 上一帧是否有宠物（用于识别「新用户添加了第一只宠物」）
  bool _lastHadPet = false;

  /// Agent 动态流（`/app/agent/feed`，按发生时间倒序）
  List<AgentActivity> _agentActivities = const [];
  bool _agentLoading = true;

  /// 全屏锁定时累计的拖动位移：上滑超过阈值即退出（不依赖滑动速度）。
  double _heroLockDragDy = 0;

  /// 内容列表滚动控制器：驱动底部 AI 问答浮条的滚动显隐
  final ScrollController _contentScroll = ScrollController();

  /// 底部 AI 问答浮条是否已隐藏（向下滚动隐藏、向上滚动/回顶显示）
  bool _aiBarHidden = false;

  /// 上一次内容滚动偏移，用于判断滚动方向
  double _lastContentScrollPx = 0;

  /// 同向滚动累计量：慢速拖动时每帧位移很小，需累计到阈值再切换显隐
  double _scrollAccum = 0;

  /// 头图展开的过渡动画（0 = 正常头图高度，1 = 铺满整屏）。
  /// 默认全屏，故初值为 1；退出时回退到 0，再点视频可 forward 回全屏。
  late final AnimationController _lockCtrl = AnimationController(
    vsync: this,
    value: 1.0,
    duration: _kHeroLockDuration,
  );

  /// 锁定 / 解锁的过渡时长。
  static const Duration _kHeroLockDuration = Duration(milliseconds: 240);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _contentScroll.addListener(_onContentScroll);
    // 登录后加载宠物列表与顶部展示视频
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final petState = context.read<PetState>();
      if (!petState.isLoaded) petState.loadPets();
      _familyState = context.read<FamilyState>()
        ..addListener(_onFamilyStateChanged);
      _petState = context.read<PetState>()..addListener(_onPetStateChanged);
      _lastHadPet = _petState!.isNotEmpty;
      _loadDailyReport();
      _loadAgentFeed();
    });
  }

  /// 宠物从「无」变为「有」（新用户添加了第一只宠物）时：重拉日报与动态
  void _onPetStateChanged() {
    if (!mounted) return;
    final hasPet = _petState?.isNotEmpty ?? false;
    if (hasPet && !_lastHadPet) {
      _dailyRetryCount = 0;
      _loadDailyReport();
      _loadAgentFeed();
    }
    _lastHadPet = hasPet;
  }

  /// 家庭创建/加入成功后：若此前因「未找到所属家庭」没拉到日报，立刻重拉
  void _onFamilyStateChanged() {
    if (!mounted) return;
    if (_dailyNoFamily && (_familyState?.hasFamily ?? false)) {
      _dailyRetryCount = 0;
      _loadDailyReport();
    }
  }

  /// 拉取首页 Agent 动态流：`GET /app/agent/feed`（全量、时间倒序）
  Future<void> _loadAgentFeed() async {
    final list = await AgentFeedApi.list();
    if (!mounted) return;
    setState(() {
      _agentActivities = list ?? const [];
      _agentLoading = false;
    });
  }

  /// 下拉刷新：重新拉取今日 AI 日报与 Agent 动态
  Future<void> _refreshHomeContent() async {
    _dailyRetryCount = 0;
    await Future.wait([_loadDailyReport(force: true), _loadAgentFeed()]);
  }

  /// 拉取今日 AI 日报：`GET /app/dailyReport/today`
  ///
  /// 仅首次进入拉一次的话，若后端尚未生成或首次请求失败，页面会一直停在
  /// 「正在生成今日日报…」。这里改为：失败/空数据时自动退避重试，
  /// 回到前台时重新拉取，并把状态区分为「生成中 / 暂无 / 失败」供用户手动重试。
  Future<void> _loadDailyReport({bool force = false}) async {
    if (_dailyLoading && !force) return;
    _dailyRetryTimer?.cancel();
    _dailyLoading = true;
    final res = await DailyReportApi.fetchToday();
    debugPrint(
      '[dailyReport/today] success=${res.isSuccess} msg=${res.message}',
    );
    final report = res.report;
    if (report != null) {
      debugPrint('[dailyReport/today] data=${jsonEncode(report.summary)}');
    }
    _dailyLoading = false;
    if (!mounted) return;
    final summary = report?.summary.trim() ?? '';
    if (res.isSuccess && report != null && summary.isNotEmpty) {
      _dailyRetryCount = 0;
      setState(() {
        _dailySummary = summary;
        _dailyReportTime = _formatReportTime(report.createdAt);
        _dailyTags = report.tags;
        _dailyNoFamily = false;
        _dailyEmpty = false;
        _dailyError = null;
      });
      return;
    }
    // 日报按家庭维度生成：账号未加入家庭时接口返回「未找到所属家庭」，
    // 此时重试无意义，引导用户去创建/加入家庭，加入成功后自动重拉。
    final noFamily = !res.isSuccess && res.message.contains('家庭');
    // isEmpty：后端返回「暂无日报数据」等空态，属于「还没生成」而非请求失败
    final empty = res.isSuccess || res.isEmpty;
    setState(() {
      _dailyNoFamily = noFamily;
      _dailyEmpty = empty;
      _dailyError = (empty || noFamily) ? null : res.message;
    });
    if (noFamily) {
      debugPrint('[dailyReport/today] 账号未加入家庭，暂停自动重试，引导用户创建/加入家庭');
      return;
    }
    _scheduleDailyRetry(empty ? '日报暂未生成' : '日报请求失败：${res.message}');
  }

  /// 空数据/失败时自动重试：5s、15s、30s，最多 3 次
  void _scheduleDailyRetry(String reason) {
    if (_dailyRetryCount >= 3 || !mounted) return;
    const delays = [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ];
    final delay = delays[_dailyRetryCount];
    _dailyRetryCount++;
    debugPrint(
      '[dailyReport/today] $reason，${delay.inSeconds}s 后重试'
      '($_dailyRetryCount/${delays.length})',
    );
    _dailyRetryTimer?.cancel();
    _dailyRetryTimer = Timer(delay, () {
      if (mounted) _loadDailyReport();
    });
  }

  /// 用户点击摘要卡：
  /// - 还没有宠物 → 打开添加宠物流程，返回后重拉日报；
  /// - 未加入家庭 → 进入家庭页创建/加入，返回后重拉日报；
  /// - 其它无摘要状态 → 手动重试（重置退避计数）。
  Future<void> _onDailyRetryTap() async {
    final pet = context.read<PetState>();
    if (pet.isLoaded && pet.isEmpty) {
      await openAddPetFlow(context);
      if (!mounted) return;
      _dailyRetryCount = 0;
      _loadDailyReport();
      return;
    }
    if (_dailyNoFamily) {
      await Navigator.of(context).pushNamed(AppRoutes.family);
      if (!mounted) return;
      await _familyState?.load(force: true);
      if (!mounted) return;
      _dailyRetryCount = 0;
      _loadDailyReport();
      return;
    }
    if (_dailyLoading) return;
    _dailyRetryCount = 0;
    _loadDailyReport();
  }

  /// 摘要占位主标题：区分「未加入家庭 / 失败 / 暂无 / 生成中」
  String _dailyPlaceholder() {
    if (_dailyNoFamily) return '创建或加入家庭后可查看 AI 日报';
    if (_dailyError != null) return '日报加载失败';
    if (_dailyEmpty) return '今日日报暂未生成';
    return '正在生成今日日报…';
  }

  /// 摘要占位副说明：告诉用户下一步能做什么
  String _dailyPlaceholderHint() {
    if (_dailyNoFamily) return '点击前往创建或加入家庭';
    if (_dailyError != null) return '点一下重试，或稍后再来看看';
    if (_dailyEmpty) return '稍后会自动刷新，也可点右侧按钮手动刷新';
    return '稍后会自动展示在这里';
  }

  /// 摘要占位是否处于「生成中」（显示转圈而不是刷新按钮）
  bool get _dailyPlaceholderLoading =>
      _dailySummary == null &&
      !_dailyNoFamily &&
      _dailyError == null &&
      !_dailyEmpty;

  /// 占位态右侧动作图标：未加入家庭是「前往」，其余是「刷新」
  IconData get _dailyPlaceholderAction =>
      _dailyNoFamily ? Icons.chevron_right : Icons.refresh;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 回到前台时补拉一次：IndexedStack 常驻首页，期间可能跨过日报生成时间点
    if (state == AppLifecycleState.resumed) {
      _dailyRetryCount = 0;
      _loadDailyReport();
    }
  }

  /// `2026-11-30 07:00:00` → `11月30日 07:00`；解析失败时原样返回
  String? _formatReportTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final dt = DateTime.tryParse(raw.trim().replaceFirst(' ', 'T'));
    if (dt == null) return raw.trim();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}月${dt.day}日 $hh:$mm';
  }

  /// 内容向下滚动隐藏底部 AI 问答浮条、向上滚动或回到顶部重新显示，
  /// 避免浮条与底部 TabBar 一起长期遮挡内容。
  void _onContentScroll() {
    if (!_contentScroll.hasClients) return;
    final px = _contentScroll.position.pixels;
    final delta = px - _lastContentScrollPx;
    _lastContentScrollPx = px;
    if (delta == 0) return;
    // 回到顶部一定重新显示
    if (px <= 8) {
      _scrollAccum = 0;
      if (_aiBarHidden) setState(() => _aiBarHidden = false);
      return;
    }
    // 同向滚动累计、反向清零：慢速拖动时每帧位移可能只有 1px，
    // 累计到阈值再切换，避免手指微抖导致显隐来回跳
    if ((delta > 0) == (_scrollAccum > 0)) {
      _scrollAccum += delta;
    } else {
      _scrollAccum = delta;
    }
    if (_scrollAccum > 16 && !_aiBarHidden) {
      _scrollAccum = 0;
      setState(() => _aiBarHidden = true);
    } else if (_scrollAccum < -12 && _aiBarHidden) {
      _scrollAccum = 0;
      setState(() => _aiBarHidden = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _familyState?.removeListener(_onFamilyStateChanged);
    _petState?.removeListener(_onPetStateChanged);
    _dailyRetryTimer?.cancel();
    _contentScroll.removeListener(_onContentScroll);
    _contentScroll.dispose();
    _lockCtrl.dispose();
    super.dispose();
  }

  /// 点击视频进入全屏：画面展开铺满整屏，直到点画面或上滑才退出。
  void _enterHeroFullscreen() {
    if (_heroLocked) return;
    setState(() => _heroLocked = true);
    _lockCtrl.forward();
  }

  /// 退出头图全屏：复位锁定标记，并让画面连同内容一起平滑收回原位。
  void _exitHeroFullscreen() {
    if (!_heroLocked) return;
    setState(() => _heroLocked = false);
    _lockCtrl.animateBack(
      0,
      duration: _kHeroLockDuration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final screenH = MediaQuery.of(context).size.height;
    // 新用户还没有宠物：整页切为普通滚动的新人引导页，
    // 不走「钉住头图 + 折叠盖上去」的叠层结构，避免滚动时露出半截 logo 与顶栏残留
    final petLoaded = context.select<PetState, bool>((s) => s.isLoaded);
    final noPet = context.select<PetState, bool>(
      (s) => s.isLoaded && s.isEmpty,
    );
    // 宠物列表尚未加载完成（login 后 loadPets 请求进行中）：
    // 先停留在无宠物页同款背景占位，避免先渲染出「有宠物没数据」的首页排版
    // 再一闪而过切到「添加宠物」引导页。
    if (!petLoaded) {
      return _buildPetLoadingPage(bottomInset: bottomInset);
    }
    if (noPet) {
      return _buildNoPetPage(topInset: topInset, bottomInset: bottomInset);
    }
    // 日报对应昨日数据（标题条与摘要卡共用同一日期）
    final now = DateTime.now().subtract(const Duration(days: 1));
    final dailyDateText = '${now.month}月${now.day}日 ${now.hour}:00';
    // 头图（视频/封面）高度：含状态栏，约占屏高 36%
    final heroH = topInset + screenH * 0.36;
    // 内容面板顶边：压在视频下沿 _kPanelOverlap 处，圆角与视频衔接
    final panelTop = heroH - _kPanelOverlap;

    return GestureDetector(
      // 左右滑动切换宠物统一在这里处理
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity;
        if (v == null || v.abs() < 100) return;
        final pet = context.read<PetState>();
        final count = pet.pets.length;
        if (count <= 1) return;
        final idx = v < 0
            ? (pet.selectedIndex + 1) % count
            : (pet.selectedIndex - 1 + count) % count;
        if (idx != pet.selectedIndex) pet.selectPet(idx);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // 状态栏始终压在视频上，用深色图标；显式给透明底色避免灰黑蒙层
        value: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
        ),
        child: Scaffold(
          // 固定背景色（不再根据视频颜色动态变化）
          backgroundColor: _bgColor,
          body: Stack(
            children: [
              // 头图（最底层，钉在顶部不动）：占屏高约 42%，点击时展开铺满整屏
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: heroH,
                child: GestureDetector(
                  // 点击视频进入全屏；子树是 IgnorePointer，需用 opaque
                  // 让 GestureDetector 自己参与命中测试，否则点击收不到
                  behavior: HitTestBehavior.opaque,
                  onTap: _enterHeroFullscreen,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _lockCtrl,
                      child: _HeroVideo(
                        // 头图比可视区更大，给展开留出余量
                        height: heroH * _kHeroOverscan,
                        bgColor: _bgColor,
                      ),
                      builder: (context, child) => _HeroParallax(
                        // 点击锁定后由 _lockCtrl 驱动画面撑满整屏
                        progress: _lockCtrl.value,
                        height: heroH,
                        fullHeight: screenH,
                        child: child!,
                      ),
                    ),
                  ),
                ),
              ),
              // 内容面板（上层）：顶部圆角压在视频下沿，面板内独立滚动；
              // 视频全屏时整块面板被推下屏幕。
              Positioned(
                top: panelTop,
                left: 0,
                right: 0,
                bottom: 0,
                child: AnimatedBuilder(
                  animation: _lockCtrl,
                  builder: (context, child) => Transform.translate(
                    // 面板顶边始终跟着视频底边走：正常时压 16px，全屏时出画
                    offset: Offset(0, (screenH - panelTop) * _lockCtrl.value),
                    child: child,
                  ),
                  child: ClipRRect(
                    // 顶部圆角压在视频下沿，形成「上视频、下面板」的卡片衔接
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                    // 面板整体铺不透明底色，避免下拉刷新时缝隙透出下方视频
                    child: ColoredBox(
                      color: _bgColor,
                      child: Column(
                        children: [
                          // AI日报标题条：固定在面板顶部，不随内容滚动
                          _AiDailyHeader(
                            // 优先用接口返回的 createdAt，未取到前回退本地日期
                            dateText: _dailyReportTime ?? dailyDateText,
                          ),
                          // 标题条以下的内容独立滚动；下拉可刷新 AI 日报与 Agent 动态
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: _refreshHomeContent,
                              color: const Color(0xFF7F6370),
                              child: CustomScrollView(
                                controller: _contentScroll,
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: Container(
                                      color: _bgColor,
                                      // 底部 bottomInset + 76 避开胶囊 TabBar 与 AI 浮条
                                      padding: EdgeInsets.only(
                                        bottom: bottomInset + 76,
                                      ),
                                      child: Column(
                                        children: [
                                          // 与上方标题条留出间距，避免卡片顶边贴死
                                          const SizedBox(height: 12),
                                          // AI 日报摘要卡：文案来自 /app/dailyReport/today
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                            child: _AiDailySummary(
                                              summary: _dailySummary,
                                              tags: _dailyTags,
                                              placeholder: _dailyPlaceholder(),
                                              hint: _dailyPlaceholderHint(),
                                              loading: _dailyPlaceholderLoading,
                                              actionIcon: _dailyPlaceholderAction,
                                              onRetry: _onDailyRetryTap,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          // 日报下方的内容左右留白，避免贴屏幕边缘；
                                          // Agent 动态 / 时间线动态改为同卡内 tab 切换
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                            child: _ActivityCard(
                                              activities: _agentActivities,
                                              loading: _agentLoading,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 全屏锁定时的交互层：点画面任意处、或上滑都能退出全屏；
              // 内容可滚动处仍由滚动视图接管拖动，不会互相干扰。
              // 同时吃掉点击，避免误触被画面盖住的卡片（那些卡片此时不可见）
              if (_heroLocked)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _exitHeroFullscreen,
                    onVerticalDragStart: (_) => _heroLockDragDy = 0,
                    onVerticalDragUpdate: (details) {
                      _heroLockDragDy += details.delta.dy;
                      if (_heroLockDragDy < -24) _exitHeroFullscreen();
                    },
                  ),
                ),
              // 全屏气泡问候：暂时停用（组件保留，取消注释即可恢复）
              // if (_heroLocked)
              //   Positioned.fill(
              //     child: IgnorePointer(
              //       child: _HeroChatBubble(topInset: topInset),
              //     ),
              //   ),
              // 顶部宠物切换条（宠物名 + 消息铃铛）：常驻在视频上方，
              // 内容面板不再盖过视频，因此无需随滚动淡出
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _PetSwitchBar(topInset: topInset),
              ),
              // 毛玻璃吸顶条：内容最多压过画面一半，顶部始终有画面与切换条，
              // 这条暂时不需要（实现保留在 _GlassTopBar，需要时放开注释）
              /*
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _GlassTopBar(topInset: topInset),
            ),
            */
              // 底部 AI 问答浮条：与健康页/宠物页一致，紧贴胶囊 TabBar 上方；
              // 内容向下滚动时下滑淡出避让内容，向上滚动或回到顶部时重新滑入
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomInset + 8,
                child: IgnorePointer(
                  ignoring: _aiBarHidden,
                  child: AnimatedSlide(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    offset: _aiBarHidden ? const Offset(0, 1.4) : Offset.zero,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: _aiBarHidden ? 0 : 1,
                      // 点击浮条进入 AI 对话（语音暂未接入，整条作为入口）
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            Navigator.of(context).pushNamed(AppRoutes.aiChat),
                        child: const _AiBar(),
                      ),
                    ),
                  ),
                ),
              ),
              // 视频全屏时，内容列表被推到屏幕外：把 AI 日报与最新一条 Agent 动态
              // 压成一张小卡贴在视频上，点一下即退出全屏回看完整内容
              Positioned(
                left: 16,
                right: 16,
                // 问答条（48 高 + 8 底距）上方再留 12
                bottom: bottomInset + 68,
                child: IgnorePointer(
                  ignoring: !_heroLocked,
                  child: AnimatedOpacity(
                    opacity: _heroLocked ? 1 : 0,
                    duration: _kHeroLockDuration,
                    curve: Curves.easeOut,
                    child: _HeroInsightPanel(
                      dateText: _dailyReportTime ?? dailyDateText,
                      summary: _dailySummary,
                      // 全屏浮层点击用于退出全屏，这里不提示「点击去...」
                      placeholder: _dailyNoFamily
                          ? '创建或加入家庭后可查看 AI 日报'
                          : _dailyPlaceholder(),
                      latestActivity: _agentActivities.isNotEmpty
                          ? _agentActivities.first
                          : null,
                      onTap: _exitHeroFullscreen,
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

  /// 宠物列表加载中的过渡占位：沿用无宠物引导页的渐变背景与底部 AI 浮条，
  /// 加载完成后再决定显示「添加宠物」引导页还是正常首页，避免首屏闪现有宠物的排版。
  Widget _buildPetLoadingPage({required double bottomInset}) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: _bgColor,
        body: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFE7D4DF),
                      Color(0xFFF5EDE8),
                      Color(0xFFEFE9E6),
                      Color(0xFFEFE9E6),
                    ],
                    stops: [0.0, 0.3, 0.52, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomInset + 8,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).pushNamed(AppRoutes.aiChat),
                child: const _AiBar(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 无宠物引导态：精简为一屏展示（内容少时不需要滚动）。
  /// 结构：欢迎头部 + 添加宠物引导卡 + 一行功能小标签 + 底部 AI 问答浮条。
  Widget _buildNoPetPage({
    required double topInset,
    required double bottomInset,
  }) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // 引导页整体为浅色底，状态栏始终用深色图标
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: _bgColor,
        // 整页柔和渐变：引导内容直接融在背景上，不再用白色卡片分区
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFE7D4DF),
                Color(0xFFF5EDE8),
                Color(0xFFEFE9E6),
                Color(0xFFEFE9E6),
              ],
              stops: [0.0, 0.3, 0.52, 1.0],
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: ConstrainedBox(
                      // 内容不足一屏时整体垂直居中，一屏内完整显示；
                      // 极小屏幕放不下时仍可轻微滚动兜底
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: topInset + 8,
                          // 避开底部 AI 浮条与胶囊 TabBar
                          bottom: bottomInset + 70,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          // 首页无宠物引导态：只保留猫剪影图标 + 添加宠物按钮，不显示标题与描述文案
                          children: const [
                            NoPetGuide(
                              compact: true,
                              transparent: true,
                              title: '',
                              description: '',
                            ),
                            SizedBox(height: 16),
                            _NoPetFeatureRow(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 底部 AI 问答浮条：与正常态保持一致
              Positioned(
                left: 16,
                right: 16,
                bottom: bottomInset + 8,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.aiChat),
                  child: const _AiBar(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 头图视差时的放大倍数：比可视区大 25%，为视差位移留出上下余量。
const double _kHeroOverscan = 1.25;

/// 头图画面的「出血」量：画面本体比可见区域稍大一圈，
/// 让画面边缘始终落在屏幕外，避免四边出现缝隙或杂边。
const double _kBleed = 8;

/// 头图层：画面钉在顶部不动，点击视频进入全屏时随 [progress] 从 0→1
/// 把画面底边一路延伸到屏幕底部。
///
/// 宽度说明：画面盒子恒定铺满屏宽，只按需要变高、底边对齐到目标高度，
/// 所以展开过程中横向始终是满的，不会出现左右留白。
class _HeroParallax extends StatelessWidget {
  const _HeroParallax({
    required this.progress,
    required this.height,
    required this.fullHeight,
    required this.child,
  });

  /// 展开进度（0..1），由 _lockCtrl 驱动，与内容下推共用同一份。
  final double progress;

  /// 头图在页面里占的可视高度。
  final double height;

  /// 整屏高度：展开全屏时画面最多铺到这里。
  final double fullHeight;

  /// 实际内容层（高度应为 `height * _kHeroOverscan`）。
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 首帧 MediaQuery 可能还没就绪（高度为 0），此时不绘制，避免除零
    if (height <= 0 || fullHeight <= 0) return const SizedBox.shrink();
    final screenW = MediaQuery.sizeOf(context).width;

    final expanded = progress > 0;

    final contentH = height * _kHeroOverscan;
    // 画面底边要落到的位置：从头图底边一路推到屏幕底部
    final visibleH = height + (fullHeight - height) * progress;
    // 画面盒子始终「铺满整宽」，只按需要变高：
    // 高度取 overscan 与展开高度中的较大值，底边对齐 visibleH，
    // 因此宽度恒为屏宽（不会出现左右留白），也不需要缩放视频层。
    // 出血只加在顶部与左右（底部要与内容面板严丝合缝地相接），
    // 让画面边缘落在屏幕外，避免贴边处露出背景色缝隙。
    final boxH = math.max(contentH, visibleH) + _kBleed * 2;
    // 画面钉在顶部：正常状态完全不位移，只有展开全屏时把底边推向屏幕底部
    final dy = expanded ? visibleH - height : 0.0;

    return ClipRect(
      // 展开时放开裁剪区（否则向屏幕底部撑开的画面会被裁掉），
      // 其余时候裁到盒子内，避免画面盖住下方内容
      clipper: _HeroClip(stretch: expanded),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: SizedBox(
              height: boxH,
              width: screenW + _kBleed * 2,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 头图裁剪器：展开全屏时放开边界（画面撑满整屏），
/// 其余时候裁到盒子内，避免画面溢出盖住下方内容。
class _HeroClip extends CustomClipper<Rect> {
  const _HeroClip({required this.stretch});

  final bool stretch;

  @override
  Rect getClip(Size size) => stretch
      ? Rect.fromLTRB(0, -size.height * 2, size.width, size.height * 5)
      : Rect.fromLTRB(0, 0, size.width, size.height);

  @override
  bool shouldReclip(covariant _HeroClip oldClipper) =>
      oldClipper.stretch != stretch;
}

/// 顶部视频区：全宽通栏、从屏幕最顶端（含状态栏）铺下来，无圆角。
/// 展示资源由 [PetState] 提供：本地缓存命中时用本地图片/视频文件，
/// 未命中时用 /app/pet/queryAvatar 返回的远端 imgUrl 与随机 action 视频。
/// 先展示图片，视频加载就绪后封面淡出、media_kit 静音循环播放；
/// 无视频或加载失败时保持图片（无则本地 group-1.png 兜底）。
/// 标题叠加在视频之上，点击宠物名 / 切换图标弹出宠物选择面板。
class _HeroVideo extends StatefulWidget {
  /// 固定页面背景色，用于视频底部渐变融入。
  final Color? bgColor;

  /// 固定的视频展示高度（覆盖按宽高比算出的真实高度）。
  /// 用于「视频头 + 底部浮层」布局：视频只占顶部一段，不随视频真实比例变化。
  final double? height;

  const _HeroVideo({this.bgColor, this.height});

  @override
  State<_HeroVideo> createState() => _HeroVideoState();
}

class _HeroVideoState extends State<_HeroVideo> with WidgetsBindingObserver {
  Player? _player;
  VideoController? _controller;
  bool _ready = false;
  String? _openedUrl;

  /// 当前视频 open + play 已完成（但首帧可能还没解码出来）
  bool _mediaLoaded = false;

  /// 切换宠物序号：用于丢弃上一个宠物遗留的异步回调（open / 取色）。
  int _openSeq = 0;
  PetState? _petState;
  // 视频真实宽高比：用于按满宽计算高度，使整段视频完整展示（不裁切）。
  // 未取到时回落 16:9。
  double? _videoAspect;

  @override
  void initState() {
    super.initState();
    _initPlayer();
    // 监听 App 前后台切换：后台暂停、回到前台自动恢复播放
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _petState = context.read<PetState>();
      _petState!.addListener(_onPetChanged);
      _onPetChanged();
    });
  }

  Future<void> _initPlayer() async {
    try {
      _player = Player();
      _controller = VideoController(_player!);
    } catch (e) {
      debugPrint('[HeroVideo] initPlayer failed: $e');
      // 无法创建播放器：保持封面兜底
      return;
    }
    debugPrint('[HeroVideo] player+controller ready');
    _player!.setVolume(0);
    // 单条循环：播放完成后回到开头继续播放
    _player!.stream.completed.listen((_) {
      _player!.seek(Duration.zero);
      _player!.play();
    });
    // 宽度变化仅用于更新宽高比；不在此处置 _ready，
    // 因为 width 事件在 open 解析元数据时就可能触发，此时首帧画面尚未渲染，
    // 提前淡入视频层会先黑屏 2~3 秒（尤其首次安装远端视频需缓冲时）。
    _player!.stream.width.listen((w) {
      debugPrint('[HeroVideo] width=$w');
      _updateAspect();
    });
    _player!.stream.height.listen((_) => _updateAspect());
    // 真正开始出帧（播放位置推进）后再淡入视频层，避免黑屏过渡
    _player!.stream.position.listen((pos) {
      if (!mounted || _ready || !_mediaLoaded) return;
      final url = _petState?.mediaUrl;
      final matches = _openedUrl != null && _openedUrl == url;
      final w = _player?.state.width ?? 0;
      if (matches && pos > Duration.zero && w > 0) {
        setState(() => _ready = true);
        debugPrint('[HeroVideo] ready=true pos=$pos');
      }
    });
  }

  /// 根据播放器当前真实宽高计算视频比例，驱动 Hero 高度按满宽自适应，
  /// 让整段视频完整展示、不被裁切。
  void _updateAspect() {
    final w = _player?.state.width;
    final h = _player?.state.height;
    if (w != null && w > 0 && h != null && h > 0 && mounted) {
      final aspect = w / h;
      if (_videoAspect != aspect) setState(() => _videoAspect = aspect);
    }
  }

  /// 宠物展示信息到位后（拿到 mediaUrl）再打开播放器。
  void _onPetChanged() {
    if (!mounted || _player == null || _petState == null) return;
    final url = _petState!.mediaUrl;
    final seq = ++_openSeq;
    debugPrint('[HeroVideo] onPetChanged mediaUrl=$url');
    // 当前宠物无视频：停掉播放、回退封面
    if (url == null || url.isEmpty) {
      _openedUrl = null;
      _mediaLoaded = false;
      _player!.pause();
      // 必须退回封面，否则切换后顶部仍停着上一个宠物的画面
      if (_ready) setState(() => _ready = false);
      return;
    }
    if (_openedUrl != url) {
      _openedUrl = url;
      _mediaLoaded = false;
      // 切换瞬间先回退封面，等新视频首帧就绪再淡入，避免新旧画面串台
      if (_ready) setState(() => _ready = false);
      // 不重置比例：盒子高度始终沿用视频高度，图片态也保持同一高度，避免跳动。
      _player!
          .open(Media(url))
          .then((_) {
            // 已被后续切换覆盖：丢弃本次 open 结果
            if (seq != _openSeq || !mounted) return;
            debugPrint('[HeroVideo] open ok, play');
            _updateAspect();
            _mediaLoaded = true;
            _player!.play();
          })
          .catchError((e) {
            // 播放失败：退回封面图
            debugPrint('[HeroVideo] open error: $e');
            if (seq == _openSeq && mounted) {
              _mediaLoaded = false;
              setState(() => _ready = false);
            }
          });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _petState?.removeListener(_onPetChanged);
    _player?.dispose();
    super.dispose();
  }

  /// App 前后台切换：media_kit 在后台会暂停播放，回到前台需手动恢复。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_ready && _player != null && _openedUrl != null) {
        debugPrint('[HeroVideo] resumed -> play');
        _player!.play();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // 后台 / 被回收时主动暂停，避免后台空耗资源
      _player?.pause();
    }
  }

  /// 封面图片：优先本地缓存文件，其次远端 imgUrl；
  /// 未就绪 / 加载中 / 失败时统一显示 cat.png 占位图（避免加载期间空白）。
  Widget _coverImage(PetState pet) {
    final url = pet.coverUrl;
    final fallback = Image.asset('assets/images/cat.png', fit: BoxFit.cover);
    if (url == null || url.isEmpty) return fallback;
    // 网络图片必须有 http(s) scheme，其余（相对路径/非法地址）直接占位
    if (!pet.coverIsLocal && !url.startsWith('http')) return fallback;
    if (pet.coverIsLocal) {
      return Image.file(
        File(url),
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, wasSyncLoaded) =>
            (wasSyncLoaded || frame != null) ? child : fallback,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      // 首帧解码完成前先显示 cat.png，避免远端图片加载期间整块空白
      frameBuilder: (_, child, frame, wasSyncLoaded) =>
          (wasSyncLoaded || frame != null) ? child : fallback,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pet = context.watch<PetState>();
    final controller = _controller;
    final showVideo = _ready && controller != null;
    // 视频从屏幕最顶端铺起（覆盖状态栏），状态栏高度用于给标题留位
    final topInset = MediaQuery.of(context).padding.top;
    // 视频满宽铺开，高度按视频真实宽高比计算，使整段视频完整展示（不裁切）；
    // 未取到视频比例时回落 16:9，避免封面态出现 0 高度。
    final screenW = MediaQuery.of(context).size.width;
    final aspect = _videoAspect ?? 16 / 9;
    // 若外层给定固定高度（如「视频头 + 底部浮层」布局），则按该高度展示（cover 裁切）；
    // 否则按真实宽高比完整展示。
    final heroHeight = widget.height ?? (topInset + screenW / aspect);

    return GestureDetector(
      // 左右滑动切换宠物：左滑→下一个，右滑→上一个（循环）
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity;
        if (v == null) return;
        final count = pet.pets.length;
        if (count <= 1) return;
        if (v.abs() < 100) return;
        var idx = pet.selectedIndex;
        if (v < 0) {
          idx = (idx + 1) % count;
        } else {
          idx = (idx - 1 + count) % count;
        }
        if (idx != pet.selectedIndex) pet.selectPet(idx);
      },
      child: SizedBox(
        height: heroHeight,
        width: double.infinity,
        child: ClipRRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 常驻占位图：无论封面图片加载中/失败、还是视频层尚未渲染出画面，
              // 都不会露出页面底色；真实封面/视频就绪后覆盖在其上。
              Image.asset('assets/images/cat.png', fit: BoxFit.cover),
              // 封面：本地缓存命中时用本地文件，否则用接口 imgUrl（网络图），
              // 加载中/失败时回退 cat.png 占位
              AnimatedOpacity(
                opacity: showVideo ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 500),
                child: _coverImage(pet),
              ),
              // 视频就绪后直接播放（淡入覆盖在封面之上，封面随即淡出）
              if (controller != null)
                AnimatedOpacity(
                  opacity: showVideo ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 500),
                  child: AbsorbPointer(
                    child: Video(
                      controller: controller,
                      fit: BoxFit.cover,
                      controls: null,
                      wakelock: false,
                    ),
                  ),
                ),
              // 顶部渐变遮罩：自上而下的白色薄雾，衬托黑色标题文字
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: topInset + 96,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.55),
                          Colors.white.withValues(alpha: 0.25),
                          Colors.transparent,
                        ],
                      ),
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
}

/// 无宠物引导态的一行功能小标签：精简展示添加宠物后可用的核心能力。
class _NoPetFeatureRow extends StatelessWidget {
  const _NoPetFeatureRow();

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFF7F6370);
    const items = [
      (Icons.auto_awesome_outlined, 'AI 日报'),
      (Icons.favorite_border, '健康守护'),
      (Icons.photo_library_outlined, '成长记录'),
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 18),
          Icon(items[i].$1, size: 14, color: color),
          const SizedBox(width: 5),
          Text(items[i].$2, style: const TextStyle(fontSize: 12, color: color)),
        ],
      ],
    );
  }
}

/// 顶部固定切换条：始终悬浮在页面顶部，不随滚动移动，滚动后仍可点按切换宠物。
/// 顶部（视频区）背景透明、不遮挡视频；向下滚动后背景渐显为页面底色，
/// 形成分隔，避免压住下方卡片文字。
class _PetSwitchBar extends StatelessWidget {
  final double topInset;
  const _PetSwitchBar({required this.topInset});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: topInset + 8,
        left: 16,
        right: 16,
        bottom: 10,
      ),
      // 宠物名（可点切换）与右侧消息铃铛，与吸顶条共用同一个组件；
      // 这里压在视频上，用两颗玻璃胶囊和统一色系保证可读
      child: const PetHeaderRow(
        pill: true,
        titleColor: Color(0xFF2E2A2C),
        arrowColor: Color(0xFF2E2A2C),
        titleFontSize: 14,
        titleFontWeight: FontWeight.w600,
        bellSize: 20,
        bellColor: Color(0xFF2E2A2C),
      ),
    );
  }
}

/// 滚动后的毛玻璃吸顶条：模糊背后的内容，顶部始终保留宠物切换与消息入口，
/// 同时把状态栏区域盖住，避免内容文字直接压到时间/电量上。
///
/// 内容最多压过画面一半、顶部始终有画面与切换条，这条暂时不挂到页面上。
// ignore: unused_element
class _GlassTopBar extends StatelessWidget {
  const _GlassTopBar({required this.topInset});

  final double topInset;

  /// 内容行高度（不含状态栏）：等于未滚动时的 8 + 36 + 8，
  /// 让毛玻璃条接管时文字与图标不发生纵向跳动。
  static const double contentHeight = 52;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        // 比底部 TabBar 更重一点的模糊：作为导航层，需要把内容先化开
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          height: topInset + contentHeight,
          padding: EdgeInsets.only(top: topInset, left: 16, right: 16),
          decoration: BoxDecoration(
            // 与 TabBar 同一套玻璃，只是略实一点拉开层级
            color: Colors.white.withValues(alpha: 0.62),
            border: Border(
              // 底部用一道细白高光收边，替掉原来的硬黑分割线
              bottom: BorderSide(
                color: Colors.white.withValues(alpha: 0.55),
                width: 0.8,
              ),
            ),
          ),
          // 与透明切换条完全同款内容：字色、字号、箭头、铃铛都不变，
          // 滚动时胶囊底消融成这条毛玻璃，内容本身不跳
          child: const PetHeaderRow(
            titleColor: Color(0xFF2E2A2C),
            arrowColor: Color(0xFF2E2A2C),
            titleFontSize: 14,
            titleFontWeight: FontWeight.w600,
            bellSize: 20,
            bellColor: Color(0xFF2E2A2C),
          ),
        ),
      ),
    );
  }
}

/// 不规则气泡形状：四角半径各不相同，底部再挑一个小尾巴，
/// 用来替代千篇一律的圆角矩形。
class _BubbleShape {
  const _BubbleShape._();

  /// 尾巴凸出的高度。
  static const double tail = 8;

  static Path build(Size size, {required bool onLeft}) {
    final w = size.width;
    final bodyH = size.height - tail;
    // 四角半径不等，避免机械感
    const rtl = 22.0;
    const rtr = 15.0;
    const rbr = 19.0;
    const rbl = 13.0;
    // 尾巴靠气泡内侧，朝向画面中央的宠物
    final tailX = onLeft ? w * 0.74 : w * 0.26;

    return Path()
      ..moveTo(rtl, 0)
      ..lineTo(w - rtr, 0)
      ..quadraticBezierTo(w, 0, w, rtr)
      ..lineTo(w, bodyH - rbr)
      ..quadraticBezierTo(w, bodyH, w - rbr, bodyH)
      // 尾巴：先向内侧挑出一个尖，再收回来
      ..lineTo(tailX + 9, bodyH)
      ..quadraticBezierTo(tailX + 3, bodyH + tail - 1, tailX - 2, bodyH + tail)
      ..quadraticBezierTo(tailX - 6, bodyH + tail - 2, tailX - 8, bodyH)
      ..lineTo(rbl, bodyH)
      ..quadraticBezierTo(0, bodyH, 0, bodyH - rbl)
      ..lineTo(0, rtl)
      ..quadraticBezierTo(0, 0, rtl, 0)
      ..close();
  }
}

class _BubbleClipper extends CustomClipper<Path> {
  const _BubbleClipper({required this.onLeft});

  final bool onLeft;

  @override
  Path getClip(Size size) => _BubbleShape.build(size, onLeft: onLeft);

  @override
  bool shouldReclip(covariant _BubbleClipper oldClipper) =>
      oldClipper.onLeft != onLeft;
}

/// 给气泡描一道细白边：被裁剪后只留内侧一半，正好勾出玻璃边缘。
class _BubbleStrokePainter extends CustomPainter {
  const _BubbleStrokePainter({required this.onLeft});

  final bool onLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.65);
    canvas.drawPath(_BubbleShape.build(size, onLeft: onLeft), paint);
  }

  @override
  bool shouldRepaint(covariant _BubbleStrokePainter oldDelegate) =>
      oldDelegate.onLeft != onLeft;
}

/// 视频全屏时的宠物气泡问候：隔几秒随机冒一句，弹出带轻微回弹，
/// 停留约 3.4s 后淡出；只做展示，不拦截点击。
class _HeroChatBubble extends StatefulWidget {
  const _HeroChatBubble({required this.topInset});

  final double topInset;

  @override
  State<_HeroChatBubble> createState() => _HeroChatBubbleState();
}

class _HeroChatBubbleState extends State<_HeroChatBubble>
    with SingleTickerProviderStateMixin {
  /// 宠物口吻的短句池，后续可换成 AI 生成的问候。
  static const List<String> _lines = <String>[
    '今天状态不错呀～',
    '铲屎官，摸摸头嘛',
    '刚喝完水，我很乖哦',
    '陪我玩一会儿？',
    '窗台上有只鸟，我盯了好久',
    '困了就先睡，我守着你',
    '今天的零食还没发呢',
    '你出门的时候，我一直在门口等',
    '记得喝水呀～',
  ];

  final math.Random _random = math.Random();

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 300),
  );

  Timer? _gapTimer;
  Timer? _holdTimer;
  String _text = '';
  bool _onLeft = true;
  double _jitter = 0;

  @override
  void initState() {
    super.initState();
    _scheduleNext(first: true);
  }

  @override
  void dispose() {
    _gapTimer?.cancel();
    _holdTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  /// 每隔 4.5~8.5s 冒一句，首次进全屏 0.9s 后就来。
  void _scheduleNext({bool first = false}) {
    _gapTimer?.cancel();
    final waitMs = first ? 900 : 4500 + _random.nextInt(4000);
    _gapTimer = Timer(Duration(milliseconds: waitMs), _speak);
  }

  void _speak() {
    if (!mounted) return;
    setState(() {
      _text = _lines[_random.nextInt(_lines.length)];
      // 左右交替出现，纵向再随机错开一点，避免每次都同一块位置
      _onLeft = _random.nextBool();
      _jitter = _random.nextInt(72).toDouble();
    });
    _ctrl.forward(from: 0);
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted) return;
      _ctrl.reverse().whenComplete(() {
        if (mounted) _scheduleNext();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // 避开顶部宠物条与画面中央的宠物脸，落在画面上部
      padding: EdgeInsets.only(
        top: widget.topInset + 92 + _jitter,
        left: 20,
        right: 20,
      ),
      child: Align(
        alignment: Alignment(_onLeft ? -1.0 : 1.0, -1.0),
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value.clamp(0.0, 1.0);
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, (1 - t) * 10),
                child: Transform.scale(
                  // easeOutBack 让气泡冒出来时带一点弹性
                  scale: 0.88 + 0.12 * Curves.easeOutBack.transform(t),
                  alignment: _onLeft
                      ? Alignment.bottomLeft
                      : Alignment.bottomRight,
                  child: _bubble(),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _bubble() {
    return ClipPath(
      // 不规则气泡：四角半径不等，底部那颗小尾巴指向宠物
      clipper: _BubbleClipper(onLeft: _onLeft),
      child: BackdropFilter(
        // 与问答条/信息块同一套磨砂，视频画面能透上来
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: CustomPaint(
          foregroundPainter: _BubbleStrokePainter(onLeft: _onLeft),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 232),
            padding: const EdgeInsets.fromLTRB(
              14,
              11,
              14,
              11 + _BubbleShape.tail,
            ),
            decoration: BoxDecoration(
              // 上亮下柔的磨砂白，边缘自然过渡到透明玻璃
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.74),
                  Colors.white.withValues(alpha: 0.52),
                ],
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.pets, size: 13, color: Color(0xFFB2708A)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _text,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.32,
                      color: Color(0xFF3D2E33),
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
}

/// 视频全屏时贴在画面底部的小信息块：把 AI 日报摘要与最新一条 Agent 动态
/// 压成一张玻璃卡，避免全屏时完全看不到当天数据；点整块退出全屏看完整内容。
/// AI 日报摘要/日期来自 `/app/dailyReport/today`；
/// Agent 动态来自 `/app/agent/feed` 首条（与 [_AgentDynamicList] 同源）。
class _HeroInsightPanel extends StatelessWidget {
  const _HeroInsightPanel({
    required this.dateText,
    required this.summary,
    required this.latestActivity,
    required this.onTap,
    this.placeholder = '正在生成今日日报…',
  });

  final String dateText;

  /// 接口返回的日报摘要；为空时显示占位文案
  final String? summary;

  /// 摘要为空时的占位文案（区分生成中 / 暂无 / 失败）
  final String placeholder;

  /// 最新一条 Agent 动态；为空时显示占位文案
  final AgentActivity? latestActivity;
  final VoidCallback onTap;

  static const Color _title = Color(0xFF3D2E33);
  static const Color _body = Color(0xFF5C4A50);
  static const Color _sub = Color(0xFF9A8F93);
  static const Color _warn = Color(0xFFD98A2B);
  static const Color _brand = Color(0xFF7F6370);

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          // 与底部问答条同一套玻璃，让视频画面透上来
          filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.62),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.55),
                width: 0.8,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // AI 日报：标题 + 日期 + 展开入口
                Row(
                  children: [
                    const Icon(Icons.auto_awesome, size: 14, color: _brand),
                    const SizedBox(width: 6),
                    const Text(
                      'AI 日报',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _title,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      dateText,
                      style: const TextStyle(fontSize: 11, color: _sub),
                    ),
                    const Spacer(),
                    const Text(
                      '展开',
                      style: TextStyle(fontSize: 11, color: _brand),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 14,
                      color: _brand,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (summary?.trim().isNotEmpty ?? false)
                      ? summary!.trim()
                      : placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    color: _body,
                  ),
                ),
                const SizedBox(height: 9),
                Container(
                  height: 0.8,
                  color: Colors.white.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 9),
                // 最新一条 Agent 动态（来自 /app/agent/feed）
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: latestActivity == null ? _sub : _warn,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        latestActivity?.title ?? '宠物动态',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _title,
                        ),
                      ),
                    ),
                    if (latestActivity != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        latestActivity!.timeLabel,
                        style: const TextStyle(fontSize: 10.5, color: _sub),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        latestActivity?.content ?? '暂无最新动态',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 11.5, color: _body),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部 AI 问答浮条：与底部 TabBar 共用同一套玻璃材质（模糊 + 淡白 + 细白边），
/// 避免全屏视频时白卡片与玻璃导航之间出现断层；
/// 麦克风/发送图标复用项目资源图（voice-ico.png / send-ico.png）。
class _AiBar extends StatelessWidget {
  const _AiBar();

  static const Color _brand = Color(0xFF7F6370);

  /// 占位文字：比原来的浅灰深两档，保证压在玻璃上、背后画面偏暗时依然读得清。
  static const Color _placeholder = Color(0xFF6B5E63);

  /// 高度 48，圆角取一半，两端与 TabBar 同款胶囊。
  static const double _height = 48;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(_height / 2);
    return DecoratedBox(
      // 阴影放在裁剪层之外，避免被 ClipRRect 切掉
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F3D2E33),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          // 与 TabBar 同样的模糊；底色略实一点，保证输入框里的字始终清楚
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: _height,
            padding: const EdgeInsets.only(left: 14, right: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.55),
                width: 0.8,
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, size: 18, color: _brand),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '有什么问题都可以问我~',
                    // 玻璃底会随背后的视频变暗，占位文字要比 _sub 更深才稳
                    style: TextStyle(fontSize: 13, color: _placeholder),
                  ),
                ),
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: _brand,
                  ),
                  alignment: Alignment.center,
                  child: Image.asset(
                    'assets/images/icon/send-ico.png',
                    width: 18,
                    height: 18,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// AI日报标题条的渐变。
const LinearGradient _kDailyHeaderGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFF7F6370), Color(0xFF9E6F84)],
);

/// AI日报渐变标题条（内容面板内首行，顶部圆角由外层 ClipRRect 统一裁切）。
class _AiDailyHeader extends StatelessWidget {
  const _AiDailyHeader({required this.dateText});

  /// 标题条文字区固定高度（padding 12*2 + 文字约 18）
  static const double height = 42;

  final String dateText;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(gradient: _kDailyHeaderGradient),
      child: Row(
        children: [
          const Text(
            'AI日报',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const Spacer(),
          Text(
            dateText,
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// AI 日报摘要区：展示昨日宠物设备数据摘要（饮水/进食/如厕）与健康标签。
/// 标题条已拆为独立吸顶组件 [_AiDailyHeader]，这里只保留白色摘要卡。
class _AiDailySummary extends StatelessWidget {
  const _AiDailySummary({
    this.summary,
    this.tags = const [],
    this.placeholder = '正在生成今日日报…',
    this.hint = '',
    this.loading = false,
    this.actionIcon = Icons.refresh,
    this.onRetry,
  });

  static const Color _theme = Color(0xFF7F6370);
  static const Color _titleColor = Color(0xFF3D2E33);
  static const Color _subColor = Color(0xFFA89EA2);
  static const Color _chipBg = Color(0xFFF5F1EF);
  static const Color _iconBg = Color(0xFFF3ECEA);

  /// 接口返回的日报摘要（summary）；为空时显示占位态
  final String? summary;

  /// 接口返回的健康标签（tags）
  final List<String> tags;

  /// 占位态主标题（区分生成中 / 暂无 / 失败 / 未加入家庭）
  final String placeholder;

  /// 占位态副说明（告诉用户下一步能做什么）
  final String hint;

  /// 占位态是否处于「生成中」：左侧换转圈、右侧不显示动作按钮
  final bool loading;

  /// 占位态右侧动作图标（刷新 / 前往）
  final IconData actionIcon;

  /// 无摘要时点击卡片重试
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final hasSummary = summary?.trim().isNotEmpty ?? false;
    final canRetry = !hasSummary && onRetry != null;

    final card = Container(
      // 已与标题条脱开，四边统一圆角
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        // 顶部留白：标题条已改为直角背景，内容需与标题拉开距离
        padding: EdgeInsets.fromLTRB(14, 10, 14, hasSummary ? 12 : 10),
        child: hasSummary ? _buildSummary(context) : _buildPlaceholder(),
      ),
    );

    // 无摘要时整卡可点重试（有摘要时保持不可点，避免误触）
    if (!canRetry) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRetry,
      child: card,
    );
  }

  /// 爪印图标块：摘要态固定显示爪印，占位态处于「生成中」时显示转圈
  Widget _buildIconTile({bool showLoading = false}) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: _iconBg,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: showLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: _theme),
            )
          : const Icon(Icons.pets, color: _theme, size: 24),
    );
  }

  /// 空态：金色图标块 + 主标题/副说明 + 右侧圆形动作按钮
  Widget _buildPlaceholder() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildIconTile(showLoading: loading),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                placeholder,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _titleColor,
                  height: 1.35,
                ),
              ),
              if (hint.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 12,
                    color: _subColor,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!loading) ...[
          const SizedBox(width: 10),
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: _chipBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(actionIcon, size: 18, color: _theme),
          ),
        ],
      ],
    );
  }

  /// 有摘要：爪印 + 摘要文案 + 标签行 + 「更多」入口
  Widget _buildSummary(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 内容：爪印图标 + 摘要文案
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildIconTile(),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                summary!.trim(),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _titleColor,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // 底部：接口返回的健康标签 + 详情入口
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final tag in tags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _chipBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tag,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF7F6370),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  Navigator.of(context).pushNamed(AppRoutes.aiDailyList),
              child: const Row(
                children: [
                  Text(
                    '更多',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF7F6370),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: Color(0xFF7F6370),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 「Agent 动态 / 时间线动态」切换卡：
/// 顶部两个文字 tab（选中项深色加粗 + 下方微笑弧指示），下方切换对应列表。
class _ActivityCard extends StatefulWidget {
  const _ActivityCard({required this.activities, this.loading = false});

  /// 来自 `GET /app/agent/feed` 的动态列表（按发生时间倒序）
  final List<AgentActivity> activities;
  final bool loading;

  @override
  State<_ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends State<_ActivityCard> {
  static const Color _activeColor = Color(0xFF6E4C5A);
  static const Color _inactiveColor = Color(0xFFA8A0A6);

  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _tab('宠物动态', 0),
              const SizedBox(width: 24),
              _tab('时间线动态', 1),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: _index == 0
                ? _AgentDynamicList(
                    key: const ValueKey('agent'),
                    activities: widget.activities,
                    loading: widget.loading,
                  )
                : const _TimelineDynamicList(key: ValueKey('timeline')),
          ),
        ],
      ),
    );
  }

  Widget _tab(String label, int index) {
    final active = _index == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: active ? null : () => setState(() => _index = index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? _activeColor : _inactiveColor,
            ),
          ),
          const SizedBox(height: 3),
          // 选中态的短弧，未选中时留同样高度保持文字基线一致
          SizedBox(
            width: 26,
            height: 6,
            child: active
                ? const CustomPaint(
                    painter: _SmileArcPainter(color: _activeColor),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// tab 选中态下方的「微笑弧」下划线
class _SmileArcPainter extends CustomPainter {
  const _SmileArcPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(1, 1)
      ..quadraticBezierTo(size.width / 2, size.height + 2, size.width - 1, 1);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SmileArcPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Agent 动态板块：展示 `GET /app/agent/feed` 返回的智能体动态流。
class _AgentDynamicList extends StatelessWidget {
  const _AgentDynamicList({
    super.key,
    required this.activities,
    this.loading = false,
  });

  final List<AgentActivity> activities;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFA8A0A6),
            ),
          ),
        ),
      );
    }
    if (activities.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: EmptyView(text: '暂无宠物动态', compact: true)),
      );
    }

    // 只负责列表内容，外框与 tab 头由 [_ActivityCard] 提供
    return Column(
      children: [
        for (int i = 0; i < activities.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _AgentBlock(activity: activities[i]),
        ],
      ],
    );
  }
}

/// 单条 Agent 动态：浅色圆角卡，图标 + 标题 + 时间 + 类型角标 + 正文 + 问问AI。
/// 字段对应 `/app/agent/feed`：title / relativeText / content / type / deviceSn。
class _AgentBlock extends StatelessWidget {
  final AgentActivity activity;

  const _AgentBlock({required this.activity});

  static const Color _ink = Color(0xFF262023);
  static const Color _blockBg = Color(0xFFF4F0F1);
  static const Color _muted = Color(0xFFA8A2A4);

  @override
  Widget build(BuildContext context) {
    final isSuggestion = activity.isSuggestion;
    // type: insight(洞察) / suggestion(建议)
    final badgeLabel = isSuggestion ? '建议' : '洞察';
    final badgeFg = isSuggestion
        ? const Color(0xFF7F6370)
        : const Color(0xFFD98A2B);
    final badgeBg = isSuggestion
        ? const Color(0xFFF3ECEA)
        : const Color(0xFFFAEDD8);
    final deviceSn = activity.deviceSn.trim();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _blockBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 头部：图标 + 标题 + 时间 + 右侧类型角标
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _iconColors.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(
                  _activityIcon,
                  color: _iconColors.fg,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        activity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      activity.timeLabel,
                      softWrap: false,
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(fontSize: 11, color: badgeFg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 正文
          Text(
            activity.content,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: _ink,
              height: 1.55,
            ),
          ),
          if (deviceSn.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '来源设备 · $deviceSn',
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
          ],
          // 操作按钮仅「建议」类动态展示；「洞察」类只是信息展示，无需问问AI
          if (isSuggestion) ...[
            const SizedBox(height: 12),
            Row(children: [Expanded(child: _buildSecondaryButton(context))]),
          ],
        ],
      ),
    );
  }

  /// 按活动 type 映射图标：饮水体积用水滴、饮水次数用杯子，low 为描边、high 为实心。
  IconData get _activityIcon {
    switch (activity.type.toLowerCase()) {
      case 'drink_volume_low':
        return Icons.water_drop_outlined;
      case 'drink_volume_high':
        return Icons.water_drop;
      case 'drink_count_low':
        return Icons.local_drink_outlined;
      case 'drink_count_high':
        return Icons.local_drink;
      case 'suggestion':
        return Icons.lightbulb_outline;
      default:
        return Icons.insights;
    }
  }

  /// 按活动 type 区分图标底色，白色图标：
  /// 饮水体积=水蓝系、饮水次数=绿色系（high 比 low 更深一档），
  /// 建议=暖橙金、洞察/其它=陶土棕。
  ({Color bg, Color fg}) get _iconColors {
    switch (activity.type.toLowerCase()) {
      case 'drink_volume_low':
        return (bg: const Color(0xFF7CC3D4), fg: Colors.white);
      case 'drink_volume_high':
        return (bg: const Color(0xFF4FB0C7), fg: Colors.white);
      case 'drink_count_low':
        return (bg: const Color(0xFF9DB48C), fg: Colors.white);
      case 'drink_count_high':
        return (bg: const Color(0xFF7E9267), fg: Colors.white);
      case 'suggestion':
        return (bg: const Color(0xFFE0A458), fg: Colors.white);
      default:
        return (bg: const Color(0xFFA97464), fg: Colors.white);
    }
  }

  Widget _buildSecondaryButton(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pushNamed(AppRoutes.aiChat),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE5E0E2)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/images/icon/agent-ico-2.png',
              width: 16,
              height: 16,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 6),
            const Text(
              '问问AI',
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF3A3A3A),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 时间线动态数据（由 `HomeTimelineEventVo` 映射，mock 占位同结构）。
class _TimelineData {
  final String time;
  final String source; // 来源说明（时间行右侧灰字）
  final String title;
  final String desc;
  final HomeTimelineMedia? media; // 事件录像（预览封面 + 时长），无则为 null
  const _TimelineData({
    required this.time,
    required this.source,
    required this.title,
    required this.desc,
    this.media,
  });
}

/// 时间线动态板块：按时间顺序展示设备/智能体的行为记录
/// （环形圆点 + 虚线时间轴；时间行/图标标题行/描述/照片与视频缩略图）。
/// 数据来自 `GET /app/home/timeline`；接口失败时保留本地占位数据。
class _TimelineDynamicList extends StatefulWidget {
  const _TimelineDynamicList({super.key});

  @override
  State<_TimelineDynamicList> createState() => _TimelineDynamicListState();
}

class _TimelineDynamicListState extends State<_TimelineDynamicList> {
  static const int _pageSize = 20;

  static const List<_TimelineData> _mockItems = [
    _TimelineData(
      time: '08:30',
      source: '来自 喂食器 · FEED0001',
      title: '自动出粮',
      desc: '喂食器 A 仓自动出粮 2 份',
    ),
    _TimelineData(
      time: '08:35',
      source: '来自 喂食器 · FEED0001',
      title: '出粮',
      desc: '喂食器检测到出粮，份量 2 份',
    ),
    _TimelineData(
      time: '12:10',
      source: '来自 饮水器 · WATR0001',
      title: '饮水',
      desc: '饮水 18 秒',
    ),
  ];

  List<_TimelineData>? _items;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _pageNum = 1;
  int _total = 0;
  bool _started = false;

  /// 视频临时地址缓存（5 分钟有效，4 分钟内复用）
  final Map<int, ({String url, DateTime fetchedAt})> _urlCache = {};
  int? _loadingMediaId;

  _TimelineData _fromEvent(HomeTimelineEvent e) {
    final deviceLabel = homeDeviceTypeLabel(e.deviceType);
    final source = [
      deviceLabel,
      e.deviceSn,
    ].where((s) => s.isNotEmpty).join(' · ');
    return _TimelineData(
      time: e.timeLabel,
      source: source.isEmpty ? '' : '来自 $source',
      title: homeEventTypeLabel(e.eventType),
      desc: e.description,
      media: e.media,
    );
  }

  Future<void> _load({bool refresh = true}) async {
    if (refresh) {
      if (mounted) {
        setState(() {
          _loading = true;
          _pageNum = 1;
          _hasMore = false;
        });
      }
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    final page = refresh ? 1 : _pageNum + 1;
    final res = await HomeTimelineApi.fetchPage(
      pageNum: page,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res != null) {
        final mapped = res.rows.map(_fromEvent).toList();
        _items = refresh ? mapped : [...?_items, ...mapped];
        _pageNum = page;
        _total = res.total;
        _hasMore = (_items?.length ?? 0) < _total && res.rows.isNotEmpty;
      }
    });
  }

  Future<void> _openMedia(int mediaId) async {
    if (mediaId <= 0 || _loadingMediaId != null) return;
    var url = '';
    final cached = _urlCache[mediaId];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(minutes: 4)) {
      url = cached.url;
    }
    if (url.isEmpty) {
      setState(() => _loadingMediaId = mediaId);
      final res = await HomeTimelineApi.fetchMediaUrl(mediaId);
      if (!mounted) return;
      setState(() => _loadingMediaId = null);
      if (!res.isSuccess || res.url.isEmpty) {
        TToast.showText(res.message, context: context);
        return;
      }
      _urlCache[mediaId] = (url: res.url, fetchedAt: DateTime.now());
      url = res.url;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MemoryVideoPlayerPage(url: url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFF7F6370),
            ),
          ),
        ),
      );
    }
    // 接口失败时保留占位数据；接口成功但无数据时展示空态
    final real = _items;
    final items = real ?? _mockItems;
    if (real != null && items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: EmptyView(text: '暂无动态', compact: true)),
      );
    }
    // 只负责列表内容，外框与 tab 头由 [_ActivityCard] 提供
    return Column(
      children: [
        for (int i = 0; i < items.length; i++)
          _TimelineItem(
            data: items[i],
            last: i == items.length - 1,
            loadingMediaId: _loadingMediaId,
            onTapMedia: _openMedia,
          ),
        if (real != null && _hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
              onPressed: _loadingMore ? null : () => _load(refresh: false),
              child: Text(
                _loadingMore ? '加载中...' : '加载更多',
                style: const TextStyle(fontSize: 12, color: Color(0xFF7F6370)),
              ),
            ),
          ),
      ],
    );
  }
}

/// 单条时间线节点：环形圆点 + 虚线 + 内容（时间行/标题行/描述/录像缩略图）。
class _TimelineItem extends StatelessWidget {
  final _TimelineData data;
  final bool last;
  final int? loadingMediaId;
  final ValueChanged<int>? onTapMedia;

  const _TimelineItem({
    required this.data,
    required this.last,
    this.loadingMediaId,
    this.onTapMedia,
  });

  static const Color _theme = Color(0xFF7F6370);
  static const Color _titleColor = Color(0xFF3D2E33);
  static const Color _subColor = Color(0xFF9A8F93);
  static const Color _line = Color(0xFFE3D9D4);

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _TimelineAxisPainter(
        dotColor: _theme,
        lineColor: _line,
        drawLine: !last,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 时间轴占位：9 圆点 + 12 间距（圆点与虚线由 painter 画在背景上）
          const SizedBox(width: 21),
          // 内容
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 8 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 时间行：时钟图标 + 时间 + 来源
                  Row(
                    children: [
                      Image.asset(
                        'assets/images/icon/time-ico.png',
                        width: 14,
                        height: 14,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        data.time,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _titleColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          data.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: _subColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 标题行：直接展示事件标题（暂无区分事件类型的图标，不再放统一占位图标）
                  Text(
                    data.title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _titleColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    data.desc,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _subColor,
                      height: 1.5,
                    ),
                  ),
                  if (data.media != null && data.media!.hasPreview) ...[
                    const SizedBox(height: 10),
                    _MediaThumb(
                      media: data.media!,
                      loading: loadingMediaId == data.media!.mediaId,
                      onTap: data.media!.mediaId > 0 && onTapMedia != null
                          ? () => onTapMedia!(data.media!.mediaId)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 事件录像缩略图：封面 + 居中播放按钮 + 「视频」角标 + 右下角时长。
class _MediaThumb extends StatelessWidget {
  final HomeTimelineMedia media;
  final bool loading;
  final VoidCallback? onTap;
  const _MediaThumb({required this.media, this.loading = false, this.onTap});

  static const Color _mask = Color(0x59000000); // 半透明黑蒙层

  Widget _image(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Image.network(
        url,
        width: double.infinity,
        height: 92,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: const Color(0xFFEDE7E9),
          alignment: Alignment.center,
          child: const Icon(
            Icons.broken_image_outlined,
            size: 20,
            color: Color(0xFFB9AEB2),
          ),
        ),
      );
    }
    return Image.asset(
      url,
      width: double.infinity,
      height: 92,
      fit: BoxFit.cover,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 单张录像缩略图按半宽展示（与设计稿一致）
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = (constraints.maxWidth - 8) / 2;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: loading ? null : onTap,
          child: SizedBox(
            width: w,
            height: 92,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _image(media.preview),
                ),
                Positioned.fill(
                  child: Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: _mask,
                      ),
                      child: loading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: Colors.white,
                              ),
                            )
                          : Image.asset(
                              'assets/images/icon/vector-ico.png',
                              width: 10,
                              height: 10,
                              fit: BoxFit.contain,
                            ),
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _mask,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '视频',
                      style: TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ),
                if (media.duration > 0)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _mask,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        media.durationLabel,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 时间轴画笔：在条目背景上绘制环形圆点与垂直虚线
/// （包在条目最外层、尺寸由内容决定，不依赖 IntrinsicHeight/Expanded，避免布局崩溃）。
class _TimelineAxisPainter extends CustomPainter {
  final Color dotColor;
  final Color lineColor;
  final bool drawLine;
  _TimelineAxisPainter({
    required this.dotColor,
    required this.lineColor,
    required this.drawLine,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const dotR = 4.5;
    final cx = dotR;
    final dotCy = 5 + dotR; // 顶部留 5px 再画圆点
    // 垂直虚线：从圆点下方一直画到条目底部（连向下一条的圆点）
    if (drawLine) {
      final paint = Paint()
        ..color = lineColor
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      const dash = 3.0, gap = 3.5;
      final startY = dotCy + dotR + 2;
      for (double y = startY; y < size.height; y += dash + gap) {
        canvas.drawLine(
          Offset(cx, y),
          Offset(cx, (y + dash).clamp(0.0, size.height)),
          paint,
        );
      }
    }
    // 环形圆点：白底 + 主题色描边环
    canvas.drawCircle(Offset(cx, dotCy), dotR, Paint()..color = Colors.white);
    canvas.drawCircle(
      Offset(cx, dotCy),
      dotR - 0.75,
      Paint()
        ..color = dotColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _TimelineAxisPainter old) =>
      old.dotColor != dotColor ||
      old.lineColor != lineColor ||
      old.drawLine != drawLine;
}
