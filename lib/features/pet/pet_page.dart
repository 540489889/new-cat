import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/device/device_service.dart';
import '../../core/device/home_device.dart';
import '../../core/family/family_state.dart';
import '../../core/pet/pet_diary.dart';
import '../../core/pet/pet_diary_api.dart';
import '../../core/pet/pet_highlight.dart';
import '../../core/pet/pet_highlight_api.dart';
import '../../core/pet/pet_state.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/no_pet_guide.dart';
import '../device/device_detail_page.dart';
import '../device/device_stream_view.dart';
import 'memory_video_player_page.dart';
import 'pet_diary_detail_page.dart';
import 'pet_highlight_list_page.dart';

/// 宠物页：宠物档案卡 + 功能入口宫格 + 今日冒险日记 + 今日集锦 + AI 问答浮条。
/// UI 按设计稿 1:1 还原；数据当前为本地 mock，接入后端后替换即可。
class PetPage extends StatefulWidget {
  const PetPage({super.key});

  // 设计稿色板
  static const Color _bg = Color(0xFFF5F0EA); // 页面暖米底
  static const Color _ink = Color(0xFF3D2E33); // 主文字
  static const Color _sub = Color(0xFFA89EA2); // 次要文字
  static const Color _pinkText = Color(0xFFB08CA0); // 链接/标签粉
  static const Color _tagBg = Color(0xFFF6ECEF); // 标签底
  static const Color _brand = Color(0xFF7F6370); // 品牌紫（AI 浮条）

  /// 标题栏高度（不含状态栏）：内容滚动盒子的上边界，
  /// 也是「状态栏 + 标题」占用的高度（与健康页一致）
  static const double _titleBarHeight = 58;

  @override
  State<PetPage> createState() => _PetPageState();
}

/// 页面状态：承载滚动监听，驱动档案卡「被标题栏遮挡部分渐隐」效果
class _PetPageState extends State<PetPage> {
  final ScrollController _scrollController = ScrollController();

  /// 底部 AI 问答浮条是否已隐藏（向下滚动隐藏、向上滚动/回顶显示）
  bool _aiBarHidden = false;

  /// 上一次滚动偏移与同向累计量（慢速拖动每帧位移很小，需累计到阈值）
  double _lastScrollPx = 0;
  double _scrollAccum = 0;

  void _onScroll() {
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
    _scrollController.addListener(_onScroll);
    // 直接进入本页时兜底触发宠物列表加载（首页通常会先触发，内部有防重入）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pet = context.read<PetState>();
      if (!pet.isLoaded) pet.loadPets();
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    // 新用户还没有宠物：整页切为空态引导，避免展示占位档案（假名字/假天数/假属性）
    final petState = context.watch<PetState>();
    if (petState.isLoaded && petState.isEmpty) {
      return _PetEmptyPage(topInset: topInset, bottomInset: bottomInset);
    }
    // extendBody 下 padding.bottom 已含底部胶囊 TabBar 高度，再留少量间距（与健康页一致）
    final bottomPad = bottomInset + 76.0;
    // 折叠头完整收起所需的滚动距离（不含状态栏，topInset 在 max/min 中抵消）
    const collapseRange =
        PetPage._titleBarHeight +
        _PetHeaderDelegate.cardExtent -
        _PetHeaderDelegate.miniBarHeight;
    // 未收起时距视口底部还缺的滚动距离，由「今日集锦」卡片拉伸吸收：
    // 卡片底部恰好停在 bottomPad 上沿（AI 浮条与 TabBar 所在区），
    // 既保证折叠能完全收起到迷你栏，又不会在卡片下方露出大片空白背景。
    final fillExtra = (collapseRange - bottomPad).clamp(0.0, double.infinity);
    return Scaffold(
      backgroundColor: PetPage._bg,
      body: Stack(
        children: [
          // 顶部背景图（置于内容之后）：深紫棕底 + 底部白色波浪，
          // 按屏幕宽度等比铺满；白色波浪与页面底色自然衔接，
          // 滚动时白色卡片盖住背景图，只在卡片四周 / 间隙透出
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Image.asset(
              'assets/images/icon/top_bg.png',
              fit: BoxFit.fitWidth,
            ),
          ),
          // 滚动区铺满整屏：标题栏与档案卡都在同一个折叠头里，
          // 上滑时标题一起淡出、迷你栏吸顶，收起后就是「标题栏本身变成了迷你栏」，
          // 而不是标题栏下方再挂一条悬浮卡
          Positioned.fill(
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _PetHeaderDelegate(topInset: topInset),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _RealtimeCameraCard(),
                      _FeatureGrid(),
                      _AdventureDiaryCard(),
                    ],
                  ),
                ),
                // 今日集锦作为最后一张卡参与「撑满视口」计算：
                // 用 SliverLayoutBuilder 读取前面占用的滚动高度，把卡片最小高度
                // 设为「视口剩余 + 收起折叠头所需距离」，内容少时由白色卡片撑满，
                // 而不是露出页面底色。
                SliverPadding(
                  padding: EdgeInsets.only(bottom: bottomPad),
                  sliver: SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final missing =
                          constraints.viewportMainAxisExtent -
                          constraints.precedingScrollExtent +
                          fillExtra;
                      return SliverToBoxAdapter(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: missing.clamp(0.0, double.infinity),
                          ),
                          child: const _HighlightsCard(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          // 底部 AI 问答浮条：与健康页一致，紧贴胶囊 TabBar 上方；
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

/// 无宠物时的功能预告卡：告诉新用户添加宠物后宠物页会有哪些内容。
class _PetPreviewCard extends StatelessWidget {
  const _PetPreviewCard();

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.badge_outlined, '专属成长档案', '记录品种、生日、体重与到家纪念日'),
      (Icons.auto_awesome_outlined, 'AI 宠物画像', '生成专属 AI 形象与趣味互动'),
      (Icons.photo_library_outlined, '精彩瞬间', '自动捕捉爱宠的可爱瞬间与照片'),
      (Icons.video_library_outlined, '今日冒险日记 / 集锦', '每日整理视频集锦，随时回看回忆'),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '添加宠物后你可以',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: PetPage._ink,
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
                    color: PetPage._tagBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(items[i].$1, size: 18, color: PetPage._brand),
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
                          color: PetPage._ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        items[i].$3,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: PetPage._sub,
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

/// 无宠物空态页：保留顶部渐变标题 + 「添加宠物」入口，主体为添加引导卡。
/// 添加宠物成功后 [PetState] 通知刷新，本页自动切回正常档案视图。
class _PetEmptyPage extends StatelessWidget {
  const _PetEmptyPage({required this.topInset, required this.bottomInset});

  final double topInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PetPage._bg,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Image.asset(
              'assets/images/icon/top_bg.png',
              fit: BoxFit.fitWidth,
            ),
          ),
          Positioned.fill(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(bottom: bottomInset + 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: topInset),
                  const _TitleRow(),
                  const SizedBox(height: 8),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: NoPetGuide(
                      title: '还没有宠物档案',
                      description: '添加宠物后，可以记录成长点滴、查看 AI 画像与专属回忆。',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: _PetPreviewCard(),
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

/// 顶部渐变标题栏：仅放标题（宠物 + 添加按钮），渐变与健康页同款；
/// 固定不滚，滚动内容被限制在其下沿以下（由滚动盒子的上边界裁剪）。
class _TitleRow extends StatelessWidget {
  const _TitleRow();

  @override
  Widget build(BuildContext context) {
    // 高度固定 58：折叠头按「状态栏 + 标题行 + 卡片」叠成一条，
    // 上滑时整体淡出并被头部边界裁切，收起后由迷你栏接管这一行
    return SizedBox(
      height: PetPage._titleBarHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          children: [
            // 标题压在深紫棕背景图上，用白字保证对比度
            const Text(
              '宠物',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const Spacer(),
            // 添加宠物：直接用设计稿切图（紫色胶囊 + 号 + 文案），
            // 高度 30、宽度按图片比例自适应；点开引导页，返回 true 说明新增成功
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final changed = await Navigator.of(
                  context,
                ).pushNamed<bool>(AppRoutes.petAdd);
                if (changed == true && context.mounted) {
                  await context.read<PetState>().refresh();
                }
              },
              child: Image.asset(
                'assets/images/icon/btn1.png',
                height: 30,
                fit: BoxFit.contain,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 折叠头 delegate：标题行 + 档案卡作为一个整体随滚动收起，
/// 收起后迷你栏吸顶——视觉上就是「标题栏本身变成了迷你栏」，
/// 而不是标题栏下方再挂一条悬浮卡。
class _PetHeaderDelegate extends SliverPersistentHeaderDelegate {
  _PetHeaderDelegate({required this.topInset});

  final double topInset;

  /// 档案卡展开高度（含卡片上下 margin）：属性行改图标在上文字在下后需多留高度
  static const double cardExtent = 256;

  /// 收起态高度（不含状态栏）：迷你栏一行
  static const double miniBarHeight = 56;

  @override
  double get maxExtent => topInset + PetPage._titleBarHeight + cardExtent;

  @override
  double get minExtent => topInset + miniBarHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = (maxExtent - minExtent).clamp(1.0, double.infinity);
    final t = (shrinkOffset / range).clamp(0.0, 1.0);
    // 展开内容整体淡出：标题行比卡片消失得早一些，避免露出被裁一半的文字
    final titleFade = (1 - t * 2.2).clamp(0.0, 1.0);
    final cardFade = (1 - t * 1.6).clamp(0.0, 1.0);
    // 迷你栏在展开内容基本让位后淡入
    final miniFade = ((t - 0.45) / 0.55).clamp(0.0, 1.0);

    return ClipRect(
      child: Stack(
        children: [
          // 折叠头背景：与页面顶层完全一致（米白底 + 同一张 top_bg.png），
          // 既保证收起后这块区域不透明、能挡住下方滚上来的内容，
          // 又不会在顶部留下任何额外色块
          const Positioned.fill(child: ColoredBox(color: PetPage._bg)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Image.asset(
              'assets/images/icon/top_bg.png',
              fit: BoxFit.fitWidth,
            ),
          ),
          // 展开态：状态栏留白 + 标题行 + 完整档案卡，保持原始尺寸整体淡出，
          // 超出折叠头高度的部分由外层 ClipRect 从上沿裁掉（内容不做形变）
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Column(
              children: [
                SizedBox(height: topInset),
                Opacity(opacity: titleFade, child: const _TitleRow()),
                SizedBox(
                  height: cardExtent,
                  child: Opacity(
                    opacity: cardFade,
                    child: const _PetProfileCard(collapsed: 0),
                  ),
                ),
              ],
            ),
          ),
          // 收起态：迷你栏吸顶，占据原来标题行的位置。
          // 必须按 miniFade 关闭命中测试——Opacity 只影响绘制，
          // 展开态下这层不可见但仍会吃掉标题行（含「添加宠物」按钮）的点击
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: miniFade < 0.05,
              child: Opacity(
                opacity: miniFade,
                child: _PetMiniBar(topInset: topInset, height: miniBarHeight),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PetHeaderDelegate oldDelegate) =>
      oldDelegate.topInset != topInset;
}

/// 收起后吸顶的迷你栏：小头像 + 名字 + 陪伴天数 + 箭头。
/// 直接压在背景图上（和展开态标题行同一位置），所以文字用白色
class _PetMiniBar extends StatelessWidget {
  const _PetMiniBar({required this.topInset, required this.height});

  final double topInset;
  final double height;

  @override
  Widget build(BuildContext context) {
    final petState = context.watch<PetState>();
    final selected = petState.selectedPet;
    final name = selected?.nickname ?? '我的宠物';
    final head = selected?.headimg ?? '';
    return Column(
      children: [
        SizedBox(height: topInset),
        SizedBox(
          height: height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pushNamed('/pet/detail'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundImage: head.isNotEmpty
                        ? NetworkImage(head)
                        : const AssetImage('assets/images/group-1.png'),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '陪伴的第108天',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 宠物档案卡：头像轮播（可滑动/点击切换宠物）+ 名字（可点选择）+ 陪伴天数 + 属性行，
/// 卡片左上/右下带浅色同心圆装饰。
/// [collapsed] 0=完整展开，1=收起为「小头像+名字」紧凑条，中间连续插值。
class _PetProfileCard extends StatefulWidget {
  const _PetProfileCard({required this.collapsed});

  final double collapsed;

  @override
  State<_PetProfileCard> createState() => _PetProfileCardState();
}

class _PetProfileCardState extends State<_PetProfileCard> {
  static const Color _ring = Color(0xFFC48FA5); // 大头像描边
  static const Color _statIcon = Color(0xFFB98CA0); // 属性图标
  static const Color _statText = Color(0xFF5C4A50); // 属性文字

  PageController? _pageCtrl;
  int _petCount = 0; // 记录已绑定控制器的宠物数量，变化时重建
  PetState? _pet; // 缓存 PetState 引用，供 dispose 安全移除监听（避免卸载时查祖先）
  int? _animatingTo; // 正在进行的分页动画目标，用于去重（避免同一目标被反复重启）

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pet = context.read<PetState>();
    _pet = pet; // 缓存引用，dispose 时用它安全移除监听
    // 宠物数量变化（首帧为空 -> 加载完成）时重建控制器，
    // 否则会沿用首次创建时的旧 viewportFraction（热重载后看不到效果）
    if (_pageCtrl == null || _petCount != pet.pets.length) {
      _pageCtrl?.dispose();
      pet.removeListener(_syncPage);
      _animatingTo = null;
      _petCount = pet.pets.length;
      if (pet.pets.isNotEmpty) {
        final idx = pet.selectedIndex.clamp(0, pet.pets.length - 1);
        // viewportFraction 取小值让相邻头像紧贴当前头像右侧探出（还原设计稿效果）
        _pageCtrl = PageController(initialPage: idx, viewportFraction: 0.3);
        pet.addListener(_syncPage);
      } else {
        _pageCtrl = null;
      }
    }
  }

  /// 统一的分页动画入口。
  /// 同一目标正在进行时直接忽略——否则 selectPet 触发的监听、
  /// 接口回来后的 notify 都会再启动一次动画，视觉上就是「走到一半被拽回去重跑」。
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

  // 外部（底部面板）切换宠物时，同步轮播到对应页
  void _syncPage() {
    final pet = context.read<PetState>();
    if (pet.pets.isEmpty) return;
    _animateToPage(pet.selectedIndex.clamp(0, pet.pets.length - 1));
  }

  @override
  void dispose() {
    _pet?.removeListener(_syncPage);
    _pageCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final petState = context.watch<PetState>();
    final selected = petState.selectedPet;
    final name = (selected?.nickname.isNotEmpty == true)
        ? selected!.nickname
        : '超级神虎';
    final pets = petState.pets;
    // 属性行五项均取宠物档案字段，未填写时统一占位「未填写」
    const emptyText = '未填写';
    // 品种
    final variety = (selected?.variety.isNotEmpty == true)
        ? selected!.variety
        : emptyText;
    // 性别：male → GG，female → MM（与编辑页同口径）
    final sex = selected?.sex ?? '';
    final genderIcon = sex == 'male' ? Icons.male : Icons.female;
    final genderText = sex.isEmpty ? emptyText : (sex == 'male' ? 'GG' : 'MM');
    // 年龄：基于 birthday 计算，生日缺失时 ageLabel 返回 '/'
    final ageLabel = selected?.ageLabel ?? '/';
    final ageText = ageLabel == '/' ? emptyText : ageLabel;
    // 绝育：y / n
    final sterilization = selected?.sterilization ?? '';
    final sterilizationText = sterilization.isEmpty
        ? emptyText
        : (sterilization == 'y' ? '已绝育' : '未绝育');
    // 体重：kg，整数不补 .0
    final weight = selected?.weight ?? 0;
    final weightText = weight <= 0
        ? emptyText
        : '${weight == weight.roundToDouble() ? weight.toInt() : weight.toStringAsFixed(1)}kg';
    final stats = <(IconData, String)>[
      (Icons.local_florist, variety),
      (genderIcon, genderText),
      (Icons.cake, ageText),
      (Icons.content_cut, sterilizationText),
      (Icons.monitor_weight, weightText),
    ];

    // ===== 收起动画 =====
    // 关键：收起过程中展开内容的「布局完全不变」（头像高度、行距、内边距都是常量）。
    // 卡片变矮只靠外层 ClipRect 从上沿裁切，内容本身不位移、不重排，
    // 因此不会出现"内容被挤到上面去"的挤压感。
    // 内容在收起阶段极早处（t<0.35）就整体淡出，裁切过程肉眼几乎看不到。
    final t = widget.collapsed.clamp(0.0, 1.0);
    // 几何量统一走缓出曲线（只用于卡片的圆角 / 边距收拢）
    final et = Curves.easeOutCubic.transform(t);
    // 展开内容的固定布局尺寸（不随 t 变化）
    const vPad = 20.0;
    const avatarH = 96.0;
    final avatarSize = lerpDouble(80, 68, et)!;
    // 错峰淡出：属性行最先消失，天数其次，名字最后，头像最后收尾。
    // 系数放大到内容在 1/3 行程内全部退场，避免与卡片收缩同时发生导致拥挤
    final statsFade = Curves.easeIn.transform((1 - t * 6.0).clamp(0.0, 1.0));
    final daysFade = Curves.easeIn.transform((1 - t * 4.5).clamp(0.0, 1.0));
    final nameFade = Curves.easeIn.transform((1 - t * 3.5).clamp(0.0, 1.0));
    final avatarFade = (1 - t * 3.0).clamp(0.0, 1.0);
    // 内容全部退场后（t>0.35）迷你栏再淡入，两段完全不重叠
    final miniFade = ((t - 0.35) / 0.65).clamp(0.0, 1.0);

    ImageProvider avatarImg(String h) => h.isNotEmpty
        ? NetworkImage(h)
        : const AssetImage('assets/images/group-1.png');

    // 大头像（当前宠物带粉色描边，侧边探出的不带）。
    // padding 固定为 5：若随 ringed 在 5 / 0 之间切换，轮播跨页时头像内容
    // 尺寸会突变（差 10dp），看起来就是「跳一下」——描边只改颜色不改几何
    Widget bigAvatar(String h, {bool ringed = true}) => Container(
      width: avatarSize,
      height: avatarSize,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: ringed ? _ring : Colors.transparent,
          width: 2,
        ),
      ),
      child: CircleAvatar(backgroundImage: avatarImg(h)),
    );

    // 头像轮播：3D 封面流，支持点击头像或左右滑动切换；
    // 单宠物退化为静态大头像
    final avatarWidget = pets.isEmpty
        ? bigAvatar(selected?.headimg ?? '')
        : SizedBox(
            height: avatarH,
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: pets.length,
              clipBehavior: Clip.none,
              // 程序动画（点击/外部切换）途中忽略逐页回调，避免拉扯
              onPageChanged: (i) {
                if (_animatingTo != null) return;
                petState.selectPet(i);
              },
              itemBuilder: (_, i) {
                final head = pets[i].headimg;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => petState.selectPet(i),
                  child: AnimatedBuilder(
                    animation: _pageCtrl!,
                    builder: (ctx, __) {
                      final page =
                          _pageCtrl!.page ?? petState.selectedIndex.toDouble();
                      final diff = i - page;
                      // 侧边头像明显缩小（约0.6倍），贴近当前头像，还原设计稿
                      final scale = (1 - diff.abs() * 0.42).clamp(0.55, 1.0);
                      // 轻微透视即可，设计稿侧头像基本是平的
                      final angle = diff * 0.12;
                      final ringed = diff.abs() < 0.5; // 仅当前头像带粉色描边
                      return Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0016) // 透视深度
                          ..rotateY(angle),
                        child: Transform.scale(
                          scale: scale,
                          child: Center(child: bigAvatar(head, ringed: ringed)),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          );

    return Container(
      // 收起时左右留白略微内收（12→16）、圆角加大，卡面变成一枚白色胶囊，
      // 始终浮在背景图上
      margin: EdgeInsets.fromLTRB(
        lerpDouble(12, 16, et)!,
        lerpDouble(4, 8, et)!,
        lerpDouble(12, 16, et)!,
        12,
      ),
      // 卡面恒为白色：白卡与背景图的深紫棕形成浮层关系，
      // 收起过程中不会出现「卡片褪色」的色块拼接感
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(lerpDouble(20, 26, et)!),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 装饰：左上 / 右下 浅色同心圆（收起时随卡片一起淡出，避免浮在渐变上突兀）
          Positioned(
            top: -80,
            left: -60,
            child: Opacity(opacity: 1 - t, child: const _DecoRings()),
          ),
          Positioned(
            bottom: -80,
            right: -60,
            child: Opacity(opacity: 1 - t, child: const _DecoRings()),
          ),
          // 收起时内容顶部对齐、底部溢出部分裁剪（天数/属性行已淡出，无视觉突兀）
          // 注意：只放宽高度约束，宽度沿用父级——否则属性行的 Spacer 无法布局
          ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: vPad),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 大头像轮播：随卡片收缩淡出，最后让位给迷你栏的小头像
                    Opacity(opacity: avatarFade, child: avatarWidget),
                    // 名字 / 陪伴天数 / 属性行：收起时自下而上错峰淡出。
                    // 不做高度裁剪——裁剪会让名字残半截、与下方天数行叠出重影
                    Column(
                      children: [
                        const SizedBox(height: 8),
                        // 名字 + 右箭头（点击进入宠物详情）：最后消失
                        Opacity(
                          opacity: nameFade,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                Navigator.of(context).pushNamed('/pet/detail'),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: PetPage._ink,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                  color: PetPage._ink,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        // 陪伴天数行：点击进入宠物详情页（先于名字消失）
                        Opacity(
                          opacity: daysFade,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                Navigator.of(context).pushNamed('/pet/detail'),
                            child: Text(
                              '和$name的第108天',
                              style: const TextStyle(
                                fontSize: 13,
                                color: PetPage._sub,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        // 属性行：品种/性别/年龄/绝育/体重（最先消失）
                        Opacity(
                          opacity: statsFade,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            // 五项严格等分（每列同宽）：图标在上、文字在下居中，
                            // 避免横排「图标+文字」宽窄不一时中线参差、首项多占
                            // flex 导致的列宽不等
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final s in stats)
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(s.$1, size: 15, color: _statIcon),
                                        const SizedBox(height: 4),
                                        Text(
                                          s.$2,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: _statText,
                                            height: 1.2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 收起态：白色胶囊里的横向迷你档案栏（小头像 + 名字 + 陪伴天数 + 箭头）。
          // 白底上统一用深色文字，与展开态同一套配色，不出现「白字→黑字」突变。
          // 同样按 miniFade 关闭命中测试，避免透明层吃掉卡片内的点击
          Positioned.fill(
            child: IgnorePointer(
              ignoring: miniFade < 0.05,
              child: Opacity(
                opacity: miniFade,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).pushNamed('/pet/detail'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundImage: avatarImg(selected?.headimg ?? ''),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: PetPage._ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '陪伴的第108天',
                          style: TextStyle(fontSize: 11, color: PetPage._sub),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: PetPage._ink,
                        ),
                      ],
                    ),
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

/// 浅色同心圆装饰组（档案卡四角）。
class _DecoRings extends StatelessWidget {
  const _DecoRings();

  @override
  Widget build(BuildContext context) {
    const size = 170.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final d in const [size, size * 0.7, size * 0.42])
            Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFF0E6E1), width: 1),
              ),
            ),
        ],
      ),
    );
  }
}

/// 功能入口宫格：精彩瞬间 / 真实回忆 / 时间胶囊 / 冒险日记。
class _FeatureGrid extends StatelessWidget {
  const _FeatureGrid();

  @override
  Widget build(BuildContext context) {
    const items = [
      ('assets/images/icon/m-a1.png', '精彩瞬间', '瞬间照片捕捉', Color(0xFFF2EDF4)),
      ('assets/images/icon/m-a2.png', '真实回忆', '细节成长记录', Color(0xFFEDF3F5)),
      ('assets/images/icon/m-a3.png', '时间胶囊', '成长关键节点', Color(0xFFEEF3EA)),
      ('assets/images/icon/m-a4.png', '冒险日记', 'AI宠物故事', Color(0xFFFAEDE8)),
    ];
    // 暂时隐藏的入口：只从宫格里移除，恢复时把标题从这里删掉即可
    const hiddenTitles = {'时间胶囊', '冒险日记'};
    final visible = items.where((it) => !hiddenTitles.contains(it.$2)).toList();
    // 手动 2×2 布局：避免 GridView 嵌在滚动容器里 shrinkWrap 测高不准、撑出空隙
    Widget tile((String, String, String, Color) it, {VoidCallback? onTap}) =>
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 76,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        it.$2,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: PetPage._ink,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        it.$3,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB4A8AC),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: it.$4,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: Image.asset(it.$1, width: 26, height: 26),
                ),
              ],
            ),
          ),
        );
    // 有跳转的入口在此登记，未登记的暂为占位（点击无响应）
    VoidCallback? tapFor(String title) {
      switch (title) {
        case '精彩瞬间':
          return () => Navigator.of(context).pushNamed(AppRoutes.highlights);
        case '真实回忆':
          return () => Navigator.of(context).pushNamed(AppRoutes.realMemory);
        default:
          return null;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        children: [
          for (int i = 0; i < visible.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: tile(visible[i], onTap: tapFor(visible[i].$2))),
                if (i + 1 < visible.length) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: tile(
                      visible[i + 1],
                      onTap: tapFor(visible[i + 1].$2),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 通用卡片头：标题 + 右侧「全部 >」。
class _CardHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onTapAll;
  const _CardHeader({required this.title, this.onTapAll});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: PetPage._ink,
          ),
        ),
        const Spacer(),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTapAll,
          child: const Row(
            children: [
              Text(
                '全部',
                style: TextStyle(fontSize: 12, color: PetPage._pinkText),
              ),
              Icon(Icons.chevron_right, size: 16, color: PetPage._pinkText),
            ],
          ),
        ),
      ],
    );
  }
}

/// 今日冒险日记卡：左图右文 + 底部周龄/状态/时间。
/// 数据来自 GET /app/pet/diaries/latest，没有日记时整卡隐藏。
class _AdventureDiaryCard extends StatefulWidget {
  const _AdventureDiaryCard();

  @override
  State<_AdventureDiaryCard> createState() => _AdventureDiaryCardState();
}

class _AdventureDiaryCardState extends State<_AdventureDiaryCard> {
  PetDiary? _diary;
  bool _loading = true;
  int? _petId;
  bool _started = false;

  Future<void> _load(int? petId) async {
    setState(() => _loading = true);
    final diary = await PetDiaryApi.latest(petId: petId);
    if (!mounted || petId != _petId) return;
    setState(() {
      _diary = diary;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 切换宠物后重新拉取
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _petId) {
      _started = true;
      _petId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(petId);
      });
    }

    final diary = _diary;
    if (_loading || diary == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          _CardHeader(
            title: '今日冒险日记',
            onTapAll: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.petDiaries, arguments: _petId),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            // 点击进入日记详情页（detail 接口拉完整内容）
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    PetDiaryDetailPage(diaryId: diary.id, initial: diary),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _cover(diary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        diary.title.isEmpty ? '今日冒险' : diary.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: PetPage._ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        diary.summary.isEmpty ? '今天的故事还在路上…' : diary.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: PetPage._sub,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          // 气泡文案可能较长：占满剩余宽度并允许换行，保证完整展示
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child:
                                  (diary.bubble.isNotEmpty ||
                                      diary.weekLabel.isNotEmpty)
                                  ? _pill(
                                      diary.bubble.isNotEmpty
                                          ? diary.bubble
                                          : diary.weekLabel,
                                      PetPage._tagBg,
                                      PetPage._pinkText,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            diary.timeLabel,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFFC0B5B9),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 封面：后端没给图或加载失败时用本地图兜底
  Widget _cover(PetDiary diary) {
    final fallback = Image.asset(
      'assets/images/icon/group-banner-1.png',
      width: 80,
      height: 96,
      fit: BoxFit.cover,
    );
    final url = diary.coverUrl;
    if (url == null || url.isEmpty) return fallback;
    return Image.network(
      url,
      width: 80,
      height: 96,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: fg, height: 1.3)),
    );
  }
}

/// 今日集锦卡：竖排视频集锦（封面 + 播放按钮 + 时长 + 标题 + 日期 + 标签）。
/// 数据来自 GET /app/highlight/list（按宠物查询，按创建时间倒序）；无数据时整卡隐藏。
class _HighlightsCard extends StatefulWidget {
  const _HighlightsCard();

  @override
  State<_HighlightsCard> createState() => _HighlightsCardState();
}

class _HighlightsCardState extends State<_HighlightsCard> {
  List<PetHighlight> _items = const [];
  bool _loading = true;
  int? _petId;
  bool _started = false;

  static const int _pageSize = 5;

  Future<void> _load(int? petId) async {
    setState(() => _loading = true);
    final items = await PetHighlightApi.list(petId: petId, pageSize: _pageSize);
    if (!mounted || petId != _petId) return;
    setState(() {
      _items = items ?? const [];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 切换宠物后重新拉取（与今日冒险日记一致）
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _petId) {
      _started = true;
      _petId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(petId);
      });
    }

    final items = _items;
    // 首次加载中先隐藏；加载完成即使无数据也保留卡片，标题下方展示「暂无数据」
    if (_loading) return const SizedBox.shrink();

    final header = _CardHeader(
      title: '今日集锦',
      onTapAll: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const PetHighlightListPage())),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      // 卡片被拉伸撑满视口时（内容少），标题固定在顶部、空态内容在卡片内垂直居中；
      // 有集锦数据时按正常纵向列表排布
      child: items.isEmpty
          ? Stack(
              alignment: Alignment.center,
              children: [
                Positioned(top: 0, left: 0, right: 0, child: header),
                const Padding(
                  padding: EdgeInsets.only(top: 34),
                  child: EmptyView(text: '暂无数据', compact: true),
                ),
              ],
            )
          : Column(
              children: [
                header,
                const SizedBox(height: 12),
                for (int i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  _HighlightItem(item: items[i]),
                ],
              ],
            ),
    );
  }
}

/// 单条集锦：视频封面（播放按钮/纪实角标/时长）+ 标题 + 日期 + 标签。
class _HighlightItem extends StatelessWidget {
  final PetHighlight item;
  const _HighlightItem({required this.item});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 封面（点击播放成片）
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _play(context),
          child: _cover(),
        ),
        const SizedBox(height: 10),
        Text(
          item.title.isEmpty ? '精彩瞬间' : item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: PetPage._ink,
          ),
        ),
        if (item.dateLabel.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            item.dateLabel,
            style: const TextStyle(fontSize: 11, color: Color(0xFFC0B5B9)),
          ),
        ],
        if (item.tags.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tag in item.tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: PetPage._tagBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tag,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFFA97F8C),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  void _play(BuildContext context) {
    final url = item.url;
    if (url.isEmpty) return;
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MemoryVideoPlayerPage(url: url)));
  }

  Widget _cover() {
    // 封面加载中 / 加载失败 / 无 thumbUrl 时用中性占位，避免把无关的本地图当封面
    Widget placeholder() => Container(
      width: double.infinity,
      height: 180,
      color: const Color(0xFFEFE9EC),
      alignment: Alignment.center,
      child: const Icon(
        Icons.videocam_outlined,
        size: 32,
        color: Color(0xFFBBAEB4),
      ),
    );
    final cover = item.thumbUrl.isEmpty
        ? placeholder()
        : Image.network(
            item.thumbUrl,
            width: double.infinity,
            height: 180,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => placeholder(),
            loadingBuilder: (context, child, progress) =>
                progress == null ? child : placeholder(),
          );
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(width: double.infinity, height: 180, child: cover),
        ),
        // 居中播放按钮
        Positioned.fill(
          child: Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0x66000000),
                shape: BoxShape.circle,
              ),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Image.asset(
                    'assets/images/icon/vector-ico.png',
                    width: 22,
                    height: 22,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        // 左下「纪实」角标
        Positioned(
          left: 8,
          bottom: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              '纪实',
              style: TextStyle(fontSize: 10, color: Colors.white),
            ),
          ),
        ),
        // 右下时长（后端未给时长时不展示）
        if (item.durationSec > 0)
          Positioned(
            right: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.durationLabel,
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 底部 AI 问答浮条：与健康页一致（白底 + 阴影，紧贴胶囊 TabBar 上方）。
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
          const Icon(Icons.auto_awesome, size: 18, color: PetPage._brand),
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
              color: PetPage._brand,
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

/// 宠物页「实时画面」卡：取当前家庭里的设备（优先在线设备），
/// 内嵌设备详情页同款 16:9 直播画面；没有设备时整卡隐藏。
class _RealtimeCameraCard extends StatefulWidget {
  const _RealtimeCameraCard();

  @override
  State<_RealtimeCameraCard> createState() => _RealtimeCameraCardState();
}

class _RealtimeCameraCardState extends State<_RealtimeCameraCard> {
  FamilyState? _family;
  List<HomeDevice> _devices = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _family = context.read<FamilyState>()..addListener(_onFamilyChanged);
      if (!_family!.loaded) await _family!.load();
      if (mounted) await _loadDevices();
    });
  }

  @override
  void dispose() {
    _family?.removeListener(_onFamilyChanged);
    super.dispose();
  }

  /// 家庭信息就绪/变更后重新拉设备列表
  void _onFamilyChanged() {
    if (!mounted) return;
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    final homeId = _family?.home?.id ?? 0;
    if (homeId <= 0) {
      if (mounted && _devices.isNotEmpty) setState(() => _devices = const []);
      return;
    }
    final res = await DeviceService.getDeviceList(homeId: homeId);
    if (!mounted || !res.isSuccess) return;
    setState(() => _devices = res.devices);
  }

  /// 只展示在线设备；全部离线（无可用画面）时整块不显示
  HomeDevice? get _device {
    for (final d in _devices) {
      if (d.isOnline) return d;
    }
    return null;
  }

  Future<void> _openDetail(HomeDevice d) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            DeviceDetailPage(homeDeviceId: d.id, initialTitle: d.displayName),
      ),
    );
    if (!mounted) return;
    // 返回后刷新在线状态，避免卡片仍显示离线/在线旧状态
    await _loadDevices();
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    if (device == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  '实时画面',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: PetPage._ink,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7F2E7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 6, color: Color(0xFF4E9B58)),
                      SizedBox(width: 4),
                      Text(
                        '在线',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF4E9B58),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openDetail(device),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '查看详情',
                        style: TextStyle(
                          fontSize: 12,
                          color: PetPage._pinkText,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: PetPage._pinkText,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            DeviceStreamView(homeDeviceId: device.id, borderRadius: 14),
          ],
        ),
      ),
    );
  }
}
