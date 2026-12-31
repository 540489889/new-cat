import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/no_pet_guide.dart';
import 'health_anomaly_detail_page.dart';
import 'health_anomaly_list_page.dart';
import 'health_care_page.dart';
import 'health_report_detail_page.dart';
import 'health_report_list_page.dart';
import 'today_metrics_page.dart';
import 'vital_records_page.dart';

/// 健康页：本周健康概览 + 功能入口宫格 + 今日状态 + 近期异常 + 护理提醒 + AI 问答浮条。
/// UI 按设计稿 1:1 还原；数据当前为本地 mock，接入后端后替换即可。
class HealthPage extends StatefulWidget {
  const HealthPage({super.key});

  // 设计稿色板
  static const Color _bg = Color(0xFFF7F2ED); // 页面暖米底
  static const Color _ink = Color(0xFF3D2E33); // 主文字
  static const Color _body = Color(0xFF5C4A50); // 正文文字
  static const Color _sub = Color(0xFFA89EA2); // 次要文字
  static const Color _brand = Color(0xFF7F6370); // 品牌紫
  static const Color _iconBg = Color(0xFFF3E9EF); // 图标圆底
  static const Color _iconInk = Color(0xFF8A6A7E); // 图标深紫
  static const Color _goodBg = Color(0xFFE7F2E7); // 绿标签底
  static const Color _goodInk = Color(0xFF4E9B58); // 绿标签字
  static const Color _warnBg = Color(0xFFFBEEE0); // 橙标签底
  static const Color _warnInk = Color(0xFFD98E3B); // 橙标签字

  /// 标题栏高度（不含状态栏）：内容滚动盒子的上边界，
  /// 也是「状态栏 + 标题」占用的高度
  static const double _titleBarHeight = 50;

  /// 头像区展开高度（设计稿里头像直径约 56，不需要更高）
  static const double _avatarAreaHeight = 88;

  /// 顶部背景图（top_bg2.png）覆盖的高度（不含状态栏）
  static const double _topBgHeight = _titleBarHeight + _avatarAreaHeight;

  @override
  State<HealthPage> createState() => _HealthPageState();
}

/// 页面状态：滚动盒子用 CustomScrollView，顶部头像板块为折叠头。
class _HealthPageState extends State<HealthPage> {
  final ScrollController _scrollController = ScrollController();

  /// 头像折叠进度 0（展开大轮播）→ 1（完全收起）。
  /// 标题栏右侧头像据此淡入，与折叠头联动。
  final ValueNotifier<double> _fold = ValueNotifier<double>(0);

  /// 健康首屏聚合数据（weekly/today/anomalies/care/reminders 并行组合）；
  /// 为 null 时页面展示设计稿占位数据。
  HomeHealthData? _home;

  /// 是否已触发首次加载，以及当前加载对应的宠物 id。
  bool _started = false;
  int? _loadedPetId;

  /// 底部 AI 问答浮条是否已隐藏（向下滚动隐藏、向上滚动/回顶显示）
  bool _aiBarHidden = false;

  /// 上一次滚动偏移与同向累计量（慢速拖动每帧位移很小，需累计到阈值）
  double _lastScrollPx = 0;
  double _scrollAccum = 0;

  void _onAiBarScroll() {
    if (!_scrollController.hasClients) return;
    final px = _scrollController.position.pixels;
    final delta = px - _lastScrollPx;
    _lastScrollPx = px;
    if (delta == 0) return;
    final pos = _scrollController.position;
    // 回到顶部或已滚动到底部时强制显示浮条，避免停留时看不到 AI 入口
    if (px <= 8 || pos.pixels >= pos.maxScrollExtent - 16) {
      _scrollAccum = 0;
      if (_aiBarHidden) setState(() => _aiBarHidden = false);
      return;
    }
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
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      final t =
          (_scrollController.offset /
                  (_AvatarFoldDelegate.expandedExtent -
                      _AvatarFoldDelegate.collapsedExtent))
              .clamp(0.0, 1.0);
      if ((_fold.value - t).abs() > 0.01) _fold.value = t;
    });
    _scrollController.addListener(_onAiBarScroll);
    // 直接进入本页时兜底触发宠物列表加载（首页通常会先触发，内部有防重入）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pet = context.read<PetState>();
      if (!pet.isLoaded) pet.loadPets();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onAiBarScroll);
    _scrollController.dispose();
    _fold.dispose();
    super.dispose();
  }

  Future<void> _loadOverview(int? petId) async {
    final data = await HealthApi.fetchHomeData(petId: petId);
    if (!mounted) return;
    setState(() => _home = data);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    // 新用户还没有宠物：整页切为添加引导空态，避免展示设计稿假数据；
    // 宠物列表未就绪前也不发起概览请求（避免 petId=null 的无效请求）。
    final petState = context.watch<PetState>();
    if (petState.isLoaded && petState.isEmpty) {
      return _HealthEmptyPage(topInset: topInset, bottomInset: bottomInset);
    }

    // 切换宠物后重新拉取健康概览（与今日集锦一致）
    final petId = petState.selectedPet?.id;
    if (petState.isLoaded &&
        petId != null &&
        (!_started || petId != _loadedPetId)) {
      _started = true;
      _loadedPetId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadOverview(petId);
      });
    }
    // extendBody 下 padding.bottom 已含底部胶囊 TabBar 整体高度，
    // 只需再让出 AI 浮条（48）+ 上下间距
    final bottomPad = bottomInset + 76.0;
    return Scaffold(
      backgroundColor: HealthPage._bg,
      body: Stack(
        children: [
          // 标题栏（状态栏 + 标题）固定在顶部，不随滚动
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _TitleBar(topInset: topInset, fold: _fold),
          ),
          // 滚动内容盒子：从标题栏下方开始。
          // 头像板块作为折叠头 pinned 在此盒子顶部：上滑收起为迷你栏，
          // 下滑展开为大头像轮播，始终保留宠物切换入口。
          Positioned(
            top: topInset + HealthPage._titleBarHeight,
            left: 0,
            right: 0,
            bottom: 0,
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: const _AvatarFoldDelegate(),
                ),
                SliverPadding(
                  // 顶部留 12：背景图底部的白色弧线与第一张白卡之间留出缝，
                  // 否则两张白色直接相接，会显得卡片压在背景图上
                  padding: EdgeInsets.only(top: 12, bottom: bottomPad),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      // 注意：这里刻意不用 const —— const 无参实例在热重载时会被
                      // 判定为 identical 而跳过整个子树重建，导致改动不生效
                      _WeeklyCard(home: _home),
                      _EntryGrid(),
                      _TodayCard(home: _home),
                      _AbnormalCard(
                        home: _home,
                        onRefresh: () => _loadOverview(_loadedPetId),
                      ),
                      _CareCard(home: _home),
                    ]),
                  ),
                ),
              ],
            ),
          ),
          // 底部 AI 问答浮条：紧贴胶囊 TabBar 上方；
          // 内容向下滚动时下滑淡出避让内容，向上滚动或回到顶部时重新滑入。
          // 注意 padding.bottom 已含 TabBar 高度（extendBody 注入），
          // 勿再加大偏移，否则浮条会悬到卡片中间形成阴影块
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
                  // 点击浮条进入 AI 对话（与首页一致，语音暂未接入，整条作为入口）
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
        ],
      ),
    );
  }
}

/// 无宠物空态页：保留顶部「健康」标题栏 + 添加引导卡 + 功能预告。
/// 添加宠物成功后 [PetState] 通知刷新，本页自动切回正常健康视图并拉取概览。
class _HealthEmptyPage extends StatelessWidget {
  const _HealthEmptyPage({required this.topInset, required this.bottomInset});

  final double topInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HealthPage._bg,
      body: Stack(
        children: [
          // 顶部背景图：与正常状态同款，铺到标题栏 + 头像区高度
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + HealthPage._topBgHeight,
            child: Image.asset(
              'assets/images/icon/top_bg2.png',
              fit: BoxFit.fill,
            ),
          ),
          Positioned.fill(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: bottomInset + 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: topInset),
                  SizedBox(
                    height: HealthPage._titleBarHeight,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '健康',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: NoPetGuide(
                      title: '添加宠物后开启健康守护',
                      description: '绑定设备后，可查看爱宠的饮水、进食、如厕数据与健康提醒。',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: _HealthPreviewCard(),
                  ),
                ],
              ),
            ),
          ),
          // 底部 AI 问答浮条：与正常状态保持一致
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
    );
  }
}

/// 无宠物时的功能预告卡：告诉新用户添加宠物后能获得什么。
class _HealthPreviewCard extends StatelessWidget {
  const _HealthPreviewCard();

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.water_drop_outlined, '日常监测', '饮水、进食、如厕数据一屏掌握'),
      (Icons.notifications_active_outlined, '异常提醒', '健康指标出现异常时及时提醒'),
      (Icons.assignment_outlined, '健康周报', '每周健康总结与日常护理建议'),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '添加宠物后你可以',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: HealthPage._ink,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: HealthPage._iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    items[i].$1,
                    size: 18,
                    color: HealthPage._iconInk,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        items[i].$2,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: HealthPage._ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items[i].$3,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: HealthPage._sub,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 固定标题栏：状态栏 +「健康 / 日期」+ 收起时淡入的当前宠物头像。
/// 头像融入到标题栏右侧，替代原来单独占一行的迷你栏，零额外高度。
class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.topInset, required this.fold});

  final double topInset;

  /// 头像折叠进度 0→1，控制右侧头像淡入
  final ValueListenable<double> fold;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: SizedBox(
        height: topInset + HealthPage._titleBarHeight,
        child: Stack(
          children: [
            // 背景图顶部切片：与滚动区折叠头那张同源同位置。
            // 用 fill 完整铺出整张图（含底部白色弧线）
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topInset + HealthPage._topBgHeight,
              child: Image.asset(
                'assets/images/icon/top_bg2.png',
                fit: BoxFit.fill,
              ),
            ),
            // 标题下沉贴底：缩短「健康」到头像区的视觉空隙。
            // 不用 Container.alignment：那会让子级按固有宽度布局，
            // Row 里的 Expanded 拿不到空间，右侧头像会被挤出屏幕，
            // 所以用 Column 贴底 + stretch 撑满整行宽度
            Padding(
              padding: EdgeInsets.fromLTRB(0, topInset, 0, 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text(
                          '健康',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        // 收起时右侧淡入当前宠物头像（可点击切换），不额外占一行
                        ValueListenableBuilder<double>(
                          valueListenable: fold,
                          builder: (context, t, _) {
                            final petState = context.watch<PetState>();
                            final selected = petState.selectedPet;
                            return Expanded(
                              child: Opacity(
                                opacity: t,
                                child: IgnorePointer(
                                  ignoring: t < 0.4,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      final pets = petState.pets;
                                      if (pets.isEmpty) return;
                                      petState.selectPet(
                                        (petState.selectedIndex + 1) %
                                            pets.length,
                                      );
                                    },
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        _PetAvatar(
                                          head: selected?.headimg ?? '',
                                          ringed: true,
                                          size: 28,
                                        ),
                                        const SizedBox(width: 6),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 80,
                                          ),
                                          child: Text(
                                            selected?.nickname ?? '我的宠物',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 头像板块折叠头 delegate：上滑从大头像轮播平滑收起为迷你栏（头像 + 名字）。
/// 对齐宠物页 _ProfileCardDelegate 的做法，min/max 不等 + shrinkOffset 插值。
class _AvatarFoldDelegate extends SliverPersistentHeaderDelegate {
  const _AvatarFoldDelegate();

  static const double expandedExtent = HealthPage._avatarAreaHeight;

  /// 完全收起为 0 高度：头像移到标题栏右侧，不再单独占一行
  static const double collapsedExtent = 0;

  @override
  double get maxExtent => expandedExtent;

  @override
  double get minExtent => collapsedExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final t = (shrinkOffset / (expandedExtent - collapsedExtent)).clamp(
      0.0,
      1.0,
    );
    // 折叠头坐标原点在「状态栏 + 标题栏」下沿，而背景图是从屏幕顶部铺的，
    // 这里补回偏移让它与顶层那张严格重合。
    // 直接读 MediaQuery，不经 delegate 字段——避免热重载时旧实例字段为 null
    final topInset = MediaQuery.of(context).padding.top;
    // 刻意不用 const 缓存实例：收缩比例每帧变化，需要实时重建
    return ClipRect(
      child: Stack(
        children: [
          // 背景切片：与顶层 top_bg2.png 同位置、同裁切方式。
          // 折叠时随头部一起被裁掉，收起后内容区不会留下紫棕色带
          Positioned(
            top: -(topInset + HealthPage._titleBarHeight),
            left: 0,
            right: 0,
            height: topInset + HealthPage._topBgHeight,
            child: Image.asset(
              'assets/images/icon/top_bg2.png',
              fit: BoxFit.fill,
            ),
          ),
          // 头像保持原始布局高度，只整体淡出，由外层 ClipRect 按折叠高度裁切。
          // 不用 Positioned.fill——那会让 Center 随折叠高度重新居中，
          // 看起来像头像在向上收缩
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: expandedExtent,
            child: _AvatarFoldCard(collapsed: t),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate oldDelegate) =>
      false;
}

/// 头像折叠卡：只承载展开态大头像轮播，收起时整块淡出。
/// 布局不随折叠变化（不做缩放 / 位移 / 高度重排），
/// 收起态头像改由固定标题栏右侧那枚小头像接管。
class _AvatarFoldCard extends StatelessWidget {
  const _AvatarFoldCard({required this.collapsed});

  final double collapsed;

  @override
  Widget build(BuildContext context) {
    final t = collapsed.clamp(0.0, 1.0);
    // 背景由 delegate 绘制（top_bg2.png 切片），这里只负责头像轮播淡出。
    // 淡出要在头像被裁到之前完成，所以系数取 2：t=0.5 时已完全透明
    return Opacity(
      opacity: (1 - t * 2).clamp(0.0, 1.0),
      child: IgnorePointer(
        ignoring: t > 0.4,
        child: const Center(child: _PetAvatarCarousel()),
      ),
    );
  }
}

/// 圆形头像（白色圆底 + 内间距形成白边）；headimg 为空时回退本地图。
class _PetAvatar extends StatelessWidget {
  final String head;
  final bool ringed;
  final double size;
  const _PetAvatar({
    required this.head,
    required this.ringed,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      // 白色圆底 + 固定内间距形成白边。
      // 注意不要把间距随 ringed 变化（原来 4 / 2）——轮播切换时 ringed 在
      // diff=0.5 处翻转，内间距突变会让头像看起来「跳一下」
      padding: const EdgeInsets.all(4),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
      ),
      child: Container(
        decoration: const BoxDecoration(shape: BoxShape.circle),
        clipBehavior: Clip.antiAlias,
        // headimg 为空时回退到本地图
        child: head.isNotEmpty
            ? Image.network(head, fit: BoxFit.cover)
            : Image.asset('assets/images/group-1.png', fit: BoxFit.cover),
      ),
    );
  }
}

/// 头像轮播：对齐宠物页，多宠物可左右滑动/点击切换；单宠物退化为静态大头像。
/// 接入 PetState（app 级 provider），与宠物页共享选中态。
class _PetAvatarCarousel extends StatefulWidget {
  const _PetAvatarCarousel();

  @override
  State<_PetAvatarCarousel> createState() => _PetAvatarCarouselState();
}

class _PetAvatarCarouselState extends State<_PetAvatarCarousel> {
  PageController? _pageCtrl;
  int _petCount = 0;
  PetState? _pet; // 缓存引用，dispose 时安全移除监听（避免卸载查祖先）
  bool _listenerAttached = false;
  int? _animatingTo; // 正在进行的分页动画目标，用于去重（避免同一目标被反复重启）

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pet = context.read<PetState>();
    if (!_listenerAttached) {
      _pet = pet;
      pet.addListener(_syncPage); // 选中项变化（宠物页/选择弹窗）时跟随
      _listenerAttached = true;
    }
    final pets = pet.pets;
    if (pets.length != _petCount) {
      // 宠物数量变化（首帧为空 -> 加载完成）时重建控制器并对齐当前选中项
      _petCount = pets.length;
      _animatingTo = null;
      _pageCtrl?.dispose();
      _pageCtrl = PageController(
        viewportFraction: 0.28,
        initialPage: pets.isEmpty
            ? 0
            : pet.selectedIndex.clamp(0, pets.length - 1),
      );
    } else if (_pageCtrl != null && pets.isNotEmpty) {
      // 选中项被外部改变时平滑跟随
      _animateToPage(pet.selectedIndex.clamp(0, pets.length - 1));
    }
  }

  /// 统一的分页动画入口。
  /// 同一目标正在进行时直接忽略——否则 selectPet 的通知、didChangeDependencies、
  /// 接口回来后的 notify 都会各启动一次动画，视觉上就是「走到一半被拽回去重跑」。
  void _animateToPage(int target) {
    final ctrl = _pageCtrl;
    if (ctrl == null || !ctrl.hasClients) return;
    if ((ctrl.page?.round() ?? -1) == target) return;
    if (_animatingTo == target) return;
    _animatingTo = target;
    ctrl
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _animatingTo = null);
  }

  void _syncPage() {
    final pets = _pet?.pets ?? [];
    if (pets.isEmpty || _pageCtrl?.hasClients != true) return;
    _animateToPage((_pet?.selectedIndex ?? 0).clamp(0, pets.length - 1));
  }

  @override
  void dispose() {
    if (_listenerAttached) _pet?.removeListener(_syncPage);
    _pageCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pet = context.watch<PetState>();
    final pets = pet.pets;
    if (pets.isEmpty) {
      // 无数据：退化为静态头像（同样占 80 高度，保证与轮播一致的下间距）
      return SizedBox(
        height: 80,
        child: Center(
          child: const _PetAvatar(head: '', ringed: true, size: 56),
        ),
      );
    }
    // 点击头像或左右滑动切换；程序动画途中忽略逐页回调，避免拉扯
    return SizedBox(
      height: 80,
      child: PageView.builder(
        controller: _pageCtrl,
        itemCount: pets.length,
        clipBehavior: Clip.none,
        onPageChanged: (i) {
          if (_animatingTo != null) return;
          pet.selectPet(i);
        },
        itemBuilder: (_, i) {
          final head = pets[i].headimg;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => pet.selectPet(i),
            child: AnimatedBuilder(
              animation: _pageCtrl!,
              builder: (ctx, __) {
                final page = _pageCtrl!.page ?? pet.selectedIndex.toDouble();
                final diff = i - page;
                final scale = (1 - diff.abs() * 0.42).clamp(0.55, 1.0);
                final angle = diff * 0.12;
                final ringed = diff.abs() < 0.5; // 仅当前头像带粉色描边
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0016)
                    ..rotateY(angle),
                  child: Transform.scale(
                    scale: scale,
                    child: Center(
                      child: _PetAvatar(head: head, ringed: ringed, size: 56),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// 通用白卡：圆角 16，左右 12 边距，卡间 12 间距。
class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

/// 卡片标题行：左侧标题（可带副注）+ 右侧「xxx ›」。
class _CardHeader extends StatelessWidget {
  final String title;
  final String? note;
  final String action;
  final VoidCallback? onTap;
  const _CardHeader({
    required this.title,
    this.note,
    required this.action,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // 左侧标题 + 日期说明，按基线对齐
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: HealthPage._ink,
              ),
            ),
            if (note != null) ...[
              const SizedBox(width: 6),
              Text(
                note!,
                style: const TextStyle(fontSize: 10, color: HealthPage._sub),
              ),
            ],
          ],
        ),
        const Spacer(),
        // 右侧「详情 ›」整体垂直居中
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                action,
                style: const TextStyle(fontSize: 11, color: HealthPage._sub),
              ),
              const Icon(Icons.chevron_right, size: 14, color: HealthPage._sub),
            ],
          ),
        ),
      ],
    );
  }
}

/// 小状态标签（绿/橙）。
class _Tag extends StatelessWidget {
  final String text;
  final Color bg;
  final Color ink;
  const _Tag(this.text, {required this.bg, required this.ink});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: ink),
      ),
    );
  }
}

/// 把 `2026-08-05` 格式化成 `8月5日`；解析失败返回原串。
String _monthDay(String date) {
  final m = RegExp(r'^\d{4}-(\d{1,2})-(\d{1,2})').firstMatch(date);
  if (m == null) return date;
  return '${int.parse(m.group(1)!)}月${int.parse(m.group(2)!)}日';
}

/// 展示数值去掉多余小数：180.0 → 180，1.5 → 1.5。
String _fmtNum(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toString();
}

/// 本周健康概览卡。
class _WeeklyCard extends StatelessWidget {
  const _WeeklyCard({this.home});

  final HomeHealthData? home;

  @override
  Widget build(BuildContext context) {
    // 概览行开头展示当前宠物昵称（如「超级神虎」）
    final petName = context.watch<PetState>().selectedPet?.nickname ?? '';
    final weekly = home?.weekly;
    final range = weekly?.weekRange;
    final note = (range != null &&
            range.start.isNotEmpty &&
            range.end.isNotEmpty)
        ? '${_monthDay(range.start)} 至 ${_monthDay(range.end)}'
        : null;
    var summary = weekly?.summary ?? '';
    if (summary.isEmpty) summary = '本周整体稳定，状态良好～';
    // 接口 summary 已带宠物昵称前缀时去掉，避免与左侧昵称重复
    if (petName.isNotEmpty && summary.startsWith(petName)) {
      summary = summary.substring(petName.length).trim();
    }
    final statusText = (weekly?.statusTag.text.isNotEmpty ?? false)
        ? weekly!.statusTag.text
        : '完美状态';
    final statusGood = _isGoodStatus(weekly?.statusTag.code ?? 'PERFECT');
    final highlights = weekly?.highlights ?? const <WeeklyHighlight>[];
    final bullets = highlights.isNotEmpty
        ? highlights
        : const [
            WeeklyHighlight(
              level: 'GOOD',
              text: '饮水量较上周增加 8%，已恢复到日常范围。',
            ),
            WeeklyHighlight(level: 'WARN', text: '周三出现一次进食量偏低，次日恢复。'),
          ];
    final reportId = weekly?.reportId ?? 0;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: '本周健康',
            note: note,
            action: '详情',
            onTap: () {
              if (reportId > 0) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => HealthReportDetailPage(reportId: reportId),
                  ),
                );
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const HealthReportListPage()),
                );
              }
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (petName.isNotEmpty) ...[
                Text(
                  petName,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: HealthPage._ink,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  summary,
                  style: const TextStyle(fontSize: 11, color: HealthPage._sub),
                ),
              ),
              _Tag(
                statusText,
                bg: statusGood ? HealthPage._goodBg : HealthPage._warnBg,
                ink: statusGood ? HealthPage._goodInk : HealthPage._warnInk,
              ),
            ],
          ),
          if (bullets.isNotEmpty) ...[
            const SizedBox(height: 10),
            // 参考稿：要点放在浅米色圆角内衬容器里
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F4E8),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < bullets.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _Bullet(
                      color: _highlightColor(bullets[i].level),
                      text: bullets[i].text,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 状态码是否属于「良好」类（PERFECT / GOOD / NORMAL 等）。
bool _isGoodStatus(String code) {
  final c = code.toUpperCase();
  return c.isEmpty || c == 'PERFECT' || c == 'GOOD' || c == 'NORMAL';
}

/// 本周要点的圆点颜色：GOOD 绿、WARN/BAD 橙、INFO 紫。
Color _highlightColor(String level) {
  switch (level.toUpperCase()) {
    case 'GOOD':
    case 'PERFECT':
      return HealthPage._goodInk;
    case 'WARN':
    case 'WARNING':
    case 'BAD':
    case 'ALERT':
      return HealthPage._warnInk;
    default:
      return HealthPage._iconInk;
  }
}

/// 要点条目：彩色圆点 + 文字。
class _Bullet extends StatelessWidget {
  final Color color;
  final String text;
  const _Bullet({required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: HealthPage._body,
            ),
          ),
        ),
      ],
    );
  }
}

/// 功能入口宫格：左侧「体征记录」整高卡 + 右侧「健康/护理」「智能报告」两卡叠放。
class _EntryGrid extends StatelessWidget {
  const _EntryGrid();

  @override
  Widget build(BuildContext context) {
    Widget card({required Widget child}) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );

    // 标题 + 紧随其后的箭头
    Widget titleRow(String title) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: HealthPage._ink,
          ),
        ),
        const Icon(Icons.chevron_right, size: 15, color: HealthPage._sub),
      ],
    );

    Widget subText(String sub) =>
        Text(sub, style: const TextStyle(fontSize: 11, color: HealthPage._sub));

    // withNoTextScaling：该宫格是固定尺寸的图标卡，系统大字体缩放会把
    // IntrinsicHeight 预估高度撑爆，导致偶发 bottom overflow
    return MediaQuery.withNoTextScaling(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 左：体征记录高卡（标题 + 副标题 + 标签，右下角大图标绝对定位）
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const VitalRecordsPage()),
                  ),
                  child: card(
                    // 图标用 Positioned 移出 Column 固定高度链：
                    // Column 固定内容只剩 ~71px，即使 dry/wet 布局有几 px
                    // 差异也不会再溢出（原来图标 56px 在链上极易触顶）
                    child: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleRow('体征记录'),
                            const SizedBox(height: 4),
                            subText('体重/睡眠/如厕'),
                            const SizedBox(height: 8),
                            const _Tag(
                              '健康良好',
                              bg: HealthPage._goodBg,
                              ink: HealthPage._goodInk,
                            ),
                          ],
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: const Color(0xFFECEEFA),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            alignment: Alignment.center,
                            child: Image.asset(
                              'assets/images/icon/m-b1.png',
                              width: 34,
                              height: 34,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // 右：两卡上下叠放，图标在右侧垂直居中
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const HealthCarePage(),
                          ),
                        ),
                        child: card(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    titleRow('健康/护理'),
                                    const SizedBox(height: 4),
                                    subText('清洁/疫苗/用药'),
                                  ],
                                ),
                              ),
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE5F3EE),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                alignment: Alignment.center,
                                child: Image.asset(
                                  'assets/images/icon/m-b2.png',
                                  width: 26,
                                  height: 26,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const HealthReportListPage(),
                          ),
                        ),
                        child: card(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    titleRow('智能报告'),
                                    const SizedBox(height: 4),
                                    subText('周报/月报/年报'),
                                  ],
                                ),
                              ),
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF2EDF4),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                alignment: Alignment.center,
                                child: Image.asset(
                                  'assets/images/icon/m-b3.png',
                                  width: 26,
                                  height: 26,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 指标展示配置：标题 / 图标 / 图标底色 / 数值标签。
({String title, String icon, Color iconBg, String valueLabel})
_metricStyle(String metric) {
  switch (metric) {
    case 'WATER':
      return (
        title: '饮水',
        icon: 'assets/images/icon/m-c1.png',
        iconBg: const Color(0xFF80BFD0),
        valueLabel: '饮水量',
      );
    case 'FOOD':
      return (
        title: '进食',
        icon: 'assets/images/icon/m-c2.png',
        iconBg: const Color(0xFFE8B99F),
        valueLabel: '进食量',
      );
    case 'EXERCISE':
      return (
        title: '运动',
        icon: 'assets/images/icon/m-c3.png',
        iconBg: const Color(0xFF82BFA9),
        valueLabel: '最近一次',
      );
    case 'WEIGHT':
      return (
        title: '体重',
        icon: 'assets/images/icon/m-b2.png',
        iconBg: const Color(0xFFE8C3D5),
        valueLabel: '体重',
      );
    default:
      return (
        title: metric,
        icon: 'assets/images/icon/m-c1.png',
        iconBg: const Color(0xFF80BFD0),
        valueLabel: '数值',
      );
  }
}

/// 根据基准范围判断今日指标状态标签。
_Tag _metricTag(LatestMetric metric, HealthBaseline? baseline) {
  final v = metric.value;
  final isExercise = metric.metric == 'EXERCISE';
  var warn = false;
  String text = isExercise ? '稳定' : '正常';
  if (v != null && baseline != null) {
    if (baseline.min != null && v < baseline.min!) {
      warn = true;
      text = '偏少';
    } else if (baseline.max != null && v > baseline.max!) {
      warn = true;
      text = '偏高';
    }
  }
  return _Tag(
    text,
    bg: warn ? HealthPage._warnBg : HealthPage._goodBg,
    ink: warn ? HealthPage._warnInk : HealthPage._goodInk,
  );
}

/// 今日状态卡：饮水 / 进食 / 运动 三项实时数据。
class _TodayCard extends StatelessWidget {
  const _TodayCard({this.home});

  final HomeHealthData? home;

  @override
  Widget build(BuildContext context) {
    // 分隔线：1px 逻辑像素，适中不透明度 → 清晰可见的细发丝线（不过粗也不过淡）
    Widget divider() => Container(height: 1, color: const Color(0x66F1EAE4));
    final metrics = home?.todayMetrics ?? const <LatestMetric>[];
    final rows = <Widget>[];
    if (metrics.isEmpty && home == null) {
      // 接口未返回前先保留设计稿占位行
      rows.addAll([
        const _TodayRow(
          icon: 'assets/images/icon/m-c1.png',
          iconBg: Color(0xFF80BFD0),
          title: '饮水',
          note: '来自饮水器 A',
          tag: _Tag('正常', bg: HealthPage._goodBg, ink: HealthPage._goodInk),
          stats: [('饮水量', '180ml'), ('次数', '6')],
        ),
        const SizedBox(height: 12),
        divider(),
        const SizedBox(height: 12),
        const _TodayRow(
          icon: 'assets/images/icon/m-c2.png',
          iconBg: Color(0xFFE8B99F),
          title: '进食',
          note: '粮仓 A 为主',
          tag: _Tag('偏少', bg: HealthPage._warnBg, ink: HealthPage._warnInk),
          stats: [('进食量', '180g'), ('次数', '3')],
        ),
        const SizedBox(height: 12),
        divider(),
        const SizedBox(height: 12),
        const _TodayRow(
          icon: 'assets/images/icon/m-c3.png',
          iconBg: Color(0xFF82BFA9),
          title: '运动',
          note: '来自摄像头 A',
          tag: _Tag('稳定', bg: HealthPage._goodBg, ink: HealthPage._goodInk),
          stats: [('最近一次', '1.5h')],
        ),
      ]);
    } else {
      for (var i = 0; i < metrics.length; i++) {
        final m = metrics[i];
        final style = _metricStyle(m.metric);
        final valueStr = m.value == null
            ? '--'
            : '${_fmtNum(m.value!)}${m.unit}';
        final stats = <(String, String)>[
          (style.valueLabel, valueStr),
          if (m.count != null) ('次数', '${m.count}'),
        ];
        if (i > 0) {
          rows.addAll([
            const SizedBox(height: 12),
            divider(),
            const SizedBox(height: 12),
          ]);
        }
        rows.add(
          _TodayRow(
            icon: style.icon,
            iconBg: style.iconBg,
            title: style.title,
            note: m.sourceText,
            tag: _metricTag(m, null),
            stats: stats,
          ),
        );
      }
    }
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: '今日状态',
            action: '历史数据',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TodayMetricsPage()),
            ),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: EmptyView(text: '暂无今日数据', compact: true)),
            )
          else
            ...rows,
        ],
      ),
    );
  }
}

/// 今日状态单行：圆角方底图标（m-c 系列）+ 名称/来源 + 状态标签 + 标签/数值行。
class _TodayRow extends StatelessWidget {
  final String icon; // 图标资源路径
  final Color iconBg; // 图标圆角方底背景色
  final String title;
  final String note;
  final _Tag tag;
  final List<(String, String)> stats; // (灰色标签, 深色数值)
  const _TodayRow({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.note,
    required this.tag,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // 圆角方底图标（同宠物页功能图标样式）
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(13),
          ),
          alignment: Alignment.center,
          child: Image.asset(icon, width: 24, height: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: HealthPage._ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    note,
                    style: const TextStyle(
                      fontSize: 10,
                      color: HealthPage._sub,
                    ),
                  ),
                  const Spacer(),
                  tag,
                ],
              ),
              const SizedBox(height: 6),
              // 数值行：灰色标签 + 深色数值，项间细分隔线
              Row(
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 1,
                        height: 10,
                        color: const Color(0xFFE8E0DA),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      stats[i].$1,
                      style: const TextStyle(
                        fontSize: 12,
                        color: HealthPage._sub,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      stats[i].$2,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: HealthPage._ink,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 异常状态标签配色：已恢复等用绿，待处理等用橙。
_Tag _anomalyTag(HealthTag status) {
  final code = status.code.toUpperCase();
  final good = code == 'RECOVERED' || code == 'RESOLVED' || code == 'CLOSED';
  return _Tag(
    status.text.isEmpty ? (good ? '已恢复' : '待处理') : status.text,
    bg: good ? HealthPage._goodBg : HealthPage._warnBg,
    ink: good ? HealthPage._goodInk : HealthPage._warnInk,
  );
}

/// 近期异常卡：异常列表 + 底部「问问AI」按钮。
class _AbnormalCard extends StatelessWidget {
  const _AbnormalCard({this.home, this.onRefresh});

  final HomeHealthData? home;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final items = home?.anomalies ?? const <HealthAnomaly>[];
    final useFallback = home == null;
    final fallback = const <HealthAnomaly>[
      HealthAnomaly(
        anomalyId: '0',
        title: '进食量降低',
        description: '8月2日进食仅28g，远低于日均58g，持续1天已恢复。',
        occurredDate: '2026-09-28',
        statusTag: HealthTag(code: 'RECOVERED', text: '已恢复'),
      ),
      HealthAnomaly(
        anomalyId: '1',
        title: '饮水离线',
        description: '智能饮水机离线24小时，期间无饮水数据，设备数据持续异常，需人工处理。',
        occurredDate: '2026-09-28',
        statusTag: HealthTag(code: 'PENDING', text: '待处理'),
      ),
    ];
    final display = useFallback ? fallback : items;
    final askTarget = display.isNotEmpty ? display.first : null;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: '近期异常',
            action: '全部',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const HealthAnomalyListPage(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (display.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: EmptyView(text: '暂无异常', compact: true)),
            )
          else
            for (var i = 0; i < display.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _AbnormalItem(
                dotAsset: 'assets/images/icon/lb-ico.png',
                title: display[i].title,
                tag: _anomalyTag(display[i].statusTag),
                body: display[i].description,
                date: display[i].occurredDate,
                onTap: () => Navigator.of(context)
                    .push(
                      MaterialPageRoute(
                        builder: (_) => HealthAnomalyDetailPage(
                          anomalyId: display[i].id,
                          initial: display[i],
                        ),
                      ),
                    )
                    .then((_) => onRefresh?.call()),
              ),
            ],
          const SizedBox(height: 12),
          // 问问AI 按钮
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pushNamed(
                AppRoutes.aiChat,
                arguments: {
                  if (askTarget != null) 'contextType': 'ANOMALY',
                  if (askTarget != null) 'contextId': askTarget.anomalyId,
                  if (askTarget != null)
                    'question':
                        '帮我分析最近的异常：${askTarget.title}'
                        '（${askTarget.occurredDate}）：${askTarget.description}'
                        '可能的原因是什么？应该怎么处理？',
                },
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: HealthPage._iconBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome,
                      size: 14,
                      color: HealthPage._iconInk,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '问问AI',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: HealthPage._iconInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 异常条目：彩点 + 标题/状态标签 + 正文 + 日期。
class _AbnormalItem extends StatelessWidget {
  final String dotAsset; // 前置图标资源路径（替换原来的彩色圆点）
  final String title;
  final _Tag tag;
  final String body;
  final String date;
  final VoidCallback? onTap;
  const _AbnormalItem({
    required this.dotAsset,
    required this.title,
    required this.tag,
    required this.body,
    required this.date,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Image.asset(dotAsset, width: 16, height: 16),
            const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: HealthPage._ink,
              ),
            ),
            const Spacer(),
            tag,
          ],
        ),
        const SizedBox(height: 6),
        Text(
          body,
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
            color: HealthPage._sub,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          date,
          style: const TextStyle(fontSize: 11, color: HealthPage._sub),
        ),
      ],
    );
    return onTap == null
        ? content
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: content,
          );
  }
}

/// 护理提醒的图标与分类标题：careType 优先，其次 category。
({String iconAsset, String title}) _careStyle(HealthReminder reminder) {
  switch (reminder.careType.toUpperCase()) {
    case 'VACCINE':
      return (iconAsset: 'assets/images/icon/w-1.png', title: '健康');
    case 'DEWORM':
      return (iconAsset: 'assets/images/icon/w-2.png', title: '清洁');
    case 'NAIL_TRIM':
      return (iconAsset: 'assets/images/icon/w-3.png', title: '洗护');
    default:
      break;
  }
  switch (reminder.category.toUpperCase()) {
    case 'HEALTH':
      return (iconAsset: 'assets/images/icon/w-1.png', title: '健康');
    case 'GROOMING':
      return (iconAsset: 'assets/images/icon/w-3.png', title: '洗护');
    default:
      return (iconAsset: 'assets/images/icon/w-1.png', title: '护理');
  }
}

/// 护理提醒状态标签：已过期/即将到期用橙，其余用绿。
_Tag _careTag(HealthTag status) {
  final code = status.code.toUpperCase();
  final warn = code == 'EXPIRED' || code == 'EXPIRING' || code == 'PENDING';
  return _Tag(
    status.text.isEmpty ? (warn ? '即将到期' : '正常') : status.text,
    bg: warn ? HealthPage._warnBg : HealthPage._goodBg,
    ink: warn ? HealthPage._warnInk : HealthPage._goodInk,
  );
}

/// 护理提醒卡：疫苗 / 清洁 / 洗护 列表。
class _CareCard extends StatelessWidget {
  const _CareCard({this.home});

  final HomeHealthData? home;

  @override
  Widget build(BuildContext context) {
    // 分隔线：与「今日状态」卡同款的 1px 细发丝线
    Widget divider() => Container(height: 1, color: const Color(0x66F1EAE4));
    final reminders = home?.careReminders;
    final useFallback = home == null;
    final display = useFallback
        ? const <HealthReminder>[
            HealthReminder(
              reminderId: '0',
              title: '猫三联疫苗',
              careType: 'VACCINE',
              category: 'HEALTH',
              dueDate: '2026-09-28',
              statusTag: HealthTag(code: 'EXPIRING', text: '即将过期'),
            ),
            HealthReminder(
              reminderId: '1',
              title: '驱虫 Rachel',
              careType: 'DEWORM',
              category: 'HEALTH',
              dueDate: '2026-09-28',
              statusTag: HealthTag(code: 'EXPIRING', text: '即将过期'),
            ),
            HealthReminder(
              reminderId: '2',
              title: '修剪指甲',
              careType: 'NAIL_TRIM',
              category: 'GROOMING',
              dueDate: '2026-09-28',
              statusTag: HealthTag(code: 'EXPIRING', text: '即将过期'),
            ),
          ]
        : reminders ?? const <CareReminder>[];
    final moreCount = useFallback
        ? 8
        : (home != null ? (home!.careTotal - home!.careReminders.length) : 0);
    void openCare() {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const HealthCarePage(initialStatus: 'EXPIRING'),
        ),
      );
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(title: '护理提醒', action: '全部', onTap: openCare),
          const SizedBox(height: 12),
          if (display.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: EmptyView(text: '暂无护理提醒', compact: true)),
            )
          else
            for (var i = 0; i < display.length; i++) ...[
              if (i > 0) ...[
                const SizedBox(height: 12),
                divider(),
                const SizedBox(height: 12),
              ],
              Builder(builder: (_) {
                final r = display[i];
                final style = _careStyle(r);
                return _CareRow(
                  iconAsset: style.iconAsset,
                  title: style.title,
                  sub: r.title,
                  date: r.dueDate,
                  tag: _careTag(r.statusTag),
                );
              }),
            ],
          if (moreCount > 0) ...[
            const SizedBox(height: 10),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openCare,
                child: Text(
                  '还有 $moreCount 项值得关注',
                  style: const TextStyle(fontSize: 10, color: HealthPage._sub),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 护理提醒单行：圆底图标 + 标题/副标 + 右侧状态标签和日期。
class _CareRow extends StatelessWidget {
  final String iconAsset; // 前置图标资源路径
  final String title;
  final String sub;
  final String date;
  final _Tag tag;
  const _CareRow({
    required this.iconAsset,
    required this.title,
    required this.sub,
    required this.date,
    required this.tag,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFFE5F3EE),
          ),
          alignment: Alignment.center,
          child: Image.asset(iconAsset, width: 22, height: 22),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: HealthPage._ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                sub,
                style: const TextStyle(fontSize: 11, color: HealthPage._sub),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            tag,
            const SizedBox(height: 3),
            Text(
              date,
              style: const TextStyle(fontSize: 10, color: HealthPage._sub),
            ),
          ],
        ),
      ],
    );
  }
}

/// 底部 AI 问答浮条：AI 图标 + 提示语 + 麦克风 + 发送按钮。
class _AiBar extends StatelessWidget {
  const _AiBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x143D2E33),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, size: 18, color: HealthPage._brand),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '有什么问题都可以问我~',
              // 与首页保持一致：占位文字比 _sub 更深，避免看不清
              style: TextStyle(fontSize: 13, color: Color(0xFF6B5E63)),
            ),
          ),
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: HealthPage._brand,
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
    );
  }
}
