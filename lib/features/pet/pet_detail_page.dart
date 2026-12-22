import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../core/pet/pet_api.dart';
import '../../core/pet/pet_models.dart';
import '../../core/pet/pet_state.dart';
import '../../core/router/app_router.dart';
import '../../shared/widgets/empty_view.dart';

/// 宠物详情页：按设计稿还原。
/// 顶部粉紫渐变标题栏（返回 / 居中标题；分享入口暂隐藏）→ 宠物信息卡（头像+名字+到家日期）
/// → 宠物画像卡（性格标签）→ 基础资料卡（两列键值对）。
/// 名字与头像取自当前选中宠物 [PetState]；画像与资料为本地 mock，接入后端后替换。
///
/// 动效：
/// - 顶部渐变上两团柔光缓慢呼吸漂移；
/// - 三张卡片依次淡入上移（[_Reveal]）；
/// - 头像带呼吸光晕，滚动时轻微上浮（视差）；
/// - 陪伴天数数字滚动递增；
/// - 返回 / 编辑按钮按压回弹。
class PetDetailPage extends StatefulWidget {
  const PetDetailPage({super.key, this.petId});

  /// 可选宠物 id；为空时取当前选中宠物
  final int? petId;

  // 设计稿色板（与宠物页/首页统一）
  static const Color _bg = Color(0xFFF5F0EA); // 页面暖米底
  static const Color _ink = Color(0xFF3D2E33); // 主文字
  static const Color _sub = Color(0xFFA89EA2); // 次要文字
  static const Color _pinkText = Color(0xFFB08CA0); // 编辑按钮粉
  static const Color _tagBg = Color(0xFFF6ECEF); // 编辑按钮底

  // 顶部渐变（与宠物页同款）：深紫棕→粉紫→浅粉，底部透明融入页面暖米底
  static const LinearGradient _topGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF8E6B84), // 顶部深紫棕
      Color(0xFFB48CA3), // 中部粉紫
      Color(0xFFE5D2DC), // 浅粉紫
      Color(0x00E5D2DC), // 渐变底部透明
    ],
    stops: [0.0, 0.42, 0.72, 0.89],
  );

  /// 顶部渐变背景层的总高度额外量（实际高度 = topInset + 该值）。
  static const double _gradientHeightExtra = 300.0;

  @override
  State<PetDetailPage> createState() => _PetDetailPageState();
}

class _PetDetailPageState extends State<PetDetailPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();

  /// 顶部柔光呼吸：驱动两团光斑缓慢上下漂移与明暗变化。
  late final AnimationController _breath;

  /// 详情接口返回的宠物资料；未拿到时回退到列表里的当前选中宠物
  PetInfo? _detailPet;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    )..repeat(reverse: true);
    _loadDetail();
  }

  /// 拉取宠物详情：GET /app/pet/detail/{id}
  Future<void> _loadDetail() async {
    final id = widget.petId ?? context.read<PetState>().selectedPet?.id;
    if (id == null || id <= 0) return;
    final res = await PetApiService.detail(id);
    if (!mounted || !res.isSuccess || !res.isMap) return;
    final data = res.asMap;
    // 兼容 {pet:{...}} / {petInfo:{...}} / 直接平铺宠物字段
    final nested =
        data['pet'] ?? data['petInfo'] ?? data['info'] ?? data['detail'];
    final map = nested is Map ? Map<String, dynamic>.from(nested) : data;
    final parsed = PetInfo.fromJson(map);
    // 接口没返回可用字段时不覆盖已有资料
    if (parsed.nickname.isEmpty &&
        parsed.headimg.isEmpty &&
        parsed.variety.isEmpty) {
      return;
    }
    setState(() => _detailPet = parsed);
  }

  /// 编辑保存返回：先丢弃旧详情，刷新列表后重新拉详情
  Future<void> _onPetEdited() async {
    if (mounted) setState(() => _detailPet = null);
    await _loadDetail();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _breath.dispose();
    super.dispose();
  }

  /// 顶部柔光层：右上粉光 + 左下暖白光，随 [_breath] 缓慢漂移。
  Widget _glowLayer() {
    return AnimatedBuilder(
      animation: _breath,
      builder: (context, _) {
        final v = Curves.easeInOut.transform(_breath.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -70 + 16 * v,
              right: -80,
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFFFD3E4)
                          .withValues(alpha: 0.40 - 0.14 * v),
                      const Color(0x00FFD3E4),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 130 - 12 * v,
              left: -90,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.18 - 0.08 * v),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    // 详情接口数据优先，未返回时先用列表里的当前选中宠物占位
    final pet = _detailPet ?? context.watch<PetState>().selectedPet;

    return Scaffold(
      backgroundColor: PetDetailPage._bg,
      body: Stack(
        children: [
          // 顶部渐变背景层：标题栏与首张卡片都落在渐变上；叠加缓慢漂移的柔光
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + PetDetailPage._gradientHeightExtra,
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: PetDetailPage._topGradient,
                      ),
                    ),
                  ),
                  Positioned.fill(child: IgnorePointer(child: _glowLayer())),
                ],
              ),
            ),
          ),
          // 滚动内容：三张白色卡片，依次淡入
          Positioned.fill(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.only(
                left: 12,
                right: 12,
                top: topInset + 62,
                bottom: bottomInset + 24,
              ),
              child: Column(
                children: [
                  // 刻意不用 const：保证热重载时子树正常重建
                  _Reveal(child: _ProfileCard(pet: pet, scroll: _scroll)),
                  const SizedBox(height: 12),
                  _Reveal(
                    delay: const Duration(milliseconds: 90),
                    child: _PortraitCard(personality: pet?.personality),
                  ),
                  const SizedBox(height: 12),
                  _Reveal(
                    delay: const Duration(milliseconds: 180),
                    child: _BaseInfoCard(pet: pet, onChanged: _onPetEdited),
                  ),
                ],
              ),
            ),
          ),
          // 顶部固定标题栏：返回 + 居中标题 + 分享
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _Header(topInset: topInset),
          ),
        ],
      ),
    );
  }
}

/// 顶部标题栏：白色圆形返回钮 + 居中白字标题（右侧分享入口暂隐藏）。
class _Header extends StatelessWidget {
  final double topInset;
  const _Header({required this.topInset});

  @override
  Widget build(BuildContext context) {
    // 标题栏自带与背景层同款的渐变背景：取整条渐变的顶部一段，
    // 使其下沿颜色与背景层在同 y 处完全一致 → 上下无缝融为一体；
    // 同时保证滑动时下方白色卡片上移也不会穿透到标题（标题始终有底色）。
    final titleH = topInset + 10 + 36 + 8;
    final bgH = topInset + PetDetailPage._gradientHeightExtra;
    final endY = 2 * bgH / titleH - 1;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(0.0, -1.0),
          end: Alignment(0.0, endY),
          colors: PetDetailPage._topGradient.colors,
          stops: PetDetailPage._topGradient.stops,
        ),
      ),
      padding: EdgeInsets.only(left: 16, right: 16, top: topInset + 10, bottom: 8),
      child: Row(
        children: [
          // 返回：白色圆形按钮
          _Pressable(
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.chevron_left,
                  size: 22, color: PetDetailPage._ink),
            ),
          ),
          const Expanded(
            child: Center(
              child: Text('宠物详情',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
          ),
          // 分享入口暂时隐藏（保留占位保证标题居中，后续接入分享时恢复）
          const SizedBox(width: 36),
        ],
      ),
    );
  }
}

/// 宠物信息卡：与宠物页档案卡同款（粉圈头像 + 名字 + 陪伴天数 + 属性行），
/// 去除了轮播，仅静态展示当前选中宠物；保留同心圆装饰（左上 / 右下，同宠物页）。
/// 这里额外加了头像呼吸光晕、虚线环微摆、滚动视差与天数数字滚动。
class _ProfileCard extends StatefulWidget {
  /// 当前宠物资料（详情接口数据或列表项兜底）
  final PetInfo? pet;

  /// 页面滚动控制器：用于头像轻微上浮的视差效果。
  final ScrollController scroll;
  const _ProfileCard({required this.pet, required this.scroll});

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard>
    with SingleTickerProviderStateMixin {
  // 与宠物页档案卡同款配色
  static const Color _ring = Color(0xFFC48FA5); // 大头像描边
  static const Color _statIcon = Color(0xFFB98CA0); // 属性图标
  static const Color _statText = Color(0xFF5C4A50); // 属性文字

  /// 头像光晕呼吸 + 虚线环微摆（双向循环，成本低、只重绘头像区域）。
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  ImageProvider _avatarImg(String h) => h.isNotEmpty
      ? NetworkImage(h)
      : const AssetImage('assets/images/group-1.png');

  /// 大头像：呼吸光晕 + 粉色描边圆。
  Widget _avatarBlock(String head) {
    return SizedBox(
      width: 116,
      height: 116,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 呼吸光晕
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final v = Curves.easeInOut.transform(_pulse.value);
              return Container(
                width: 96 + 14 * v,
                height: 96 + 14 * v,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFF2D6E2).withValues(alpha: 0.55 - 0.3 * v),
                      const Color(0x00F2D6E2),
                    ],
                  ),
                ),
              );
            },
          ),
          // 头像本体
          Container(
            width: 80,
            height: 80,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _ring, width: 2),
              color: Colors.white,
            ),
            child: CircleAvatar(backgroundImage: _avatarImg(head)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pet = widget.pet;
    final name =
        (pet?.nickname.isNotEmpty == true) ? pet!.nickname : '超级神虎';
    final head = pet?.headimg ?? '';

    // 属性行五项取宠物档案字段，未填写时统一占位（与宠物页档案卡同口径）
    const emptyText = '未填写';
    final variety =
        (pet?.variety.isNotEmpty == true) ? pet!.variety : emptyText;
    final sex = pet?.sex ?? '';
    final genderIcon = sex == 'male' ? Icons.male : Icons.female;
    final genderText =
        sex.isEmpty ? emptyText : (sex == 'male' ? 'GG' : 'MM');
    final ageLabel = pet?.ageLabel ?? '/';
    final ageText = ageLabel == '/' ? emptyText : ageLabel;
    final sterilization = pet?.sterilization ?? '';
    final sterilizationText = sterilization.isEmpty
        ? emptyText
        : (sterilization == 'y' ? '已绝育' : '未绝育');
    final weight = pet?.weight ?? 0;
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

    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8E6B84).withValues(alpha: 0.10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 装饰：左上 / 右下 浅色同心圆（与宠物页同款）
          const Positioned(top: -80, left: -60, child: _DecoRings()),
          const Positioned(bottom: -80, right: -60, child: _DecoRings()),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              children: [
                // 头像视差：向上滚动时轻微上浮，制造层次
                AnimatedBuilder(
                  animation: widget.scroll,
                  builder: (context, child) {
                    final offset =
                        widget.scroll.hasClients ? widget.scroll.offset : 0.0;
                    final dy = -(offset * 0.06).clamp(-8.0, 0.0);
                    return Transform.translate(
                        offset: Offset(0, dy), child: child);
                  },
                  child: _avatarBlock(head),
                ),
                const SizedBox(height: 6),
                // 名字（详情页不切换宠物，无右箭头）
                Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: PetDetailPage._ink)),
                const SizedBox(height: 4),
                // 陪伴天数：数字从 0 滚动到目标值（按接口 createTime 计算，缺失时沿用 108）
                TweenAnimationBuilder<int>(
                  tween: IntTween(begin: 0, end: pet?.companionDays ?? 108),
                  duration: const Duration(milliseconds: 1400),
                  curve: Curves.easeOutCubic,
                  builder: (context, days, _) => Text('和$name的第$days天',
                      style: const TextStyle(
                          fontSize: 13, color: PetDetailPage._sub)),
                ),
                const SizedBox(height: 16),
                // 属性行：品种/性别/年龄/绝育/体重（与宠物页档案卡同款：五项等宽、图标在上文字在下）
                _Reveal(
                  delay: const Duration(milliseconds: 160),
                  dy: 0.12,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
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
          ),
        ],
      ),
    );
  }
}

/// 浅色同心圆装饰组（信息卡两角）。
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

/// 宠物画像卡：summary + 性格标签（两列，奇数落单时通栏）。
/// 数据来自 `/app/pet/detail/{id}` 的 `personality` 字段。
class _PortraitCard extends StatelessWidget {
  final PetPersonality? personality;
  const _PortraitCard({this.personality});

  // 标签循环取色（图标色, 底色），沿用设计稿色板
  static const List<(Color, Color)> _palette = [
    (Color(0xFF8B6FA8), Color(0xFFF3EBF6)),
    (Color(0xFF4CAF6D), Color(0xFFE9F4EC)),
    (Color(0xFFE8975A), Color(0xFFFBEFE3)),
    (Color(0xFFF0A24A), Color(0xFFFCF4E3)),
    (Color(0xFF5B8DEF), Color(0xFFEAF1FC)),
  ];

  @override
  Widget build(BuildContext context) {
    final p = personality;
    final tags = p?.tags ?? const <PetPersonalityTag>[];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8E6B84).withValues(alpha: 0.07),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 卡片头：标题 + 来源说明
          const Row(
            children: [
              Text('宠物画像',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: PetDetailPage._ink)),
              Spacer(),
              Text('来自日常行为观察',
                  style: TextStyle(
                      fontSize: 12, color: PetDetailPage._sub)),
            ],
          ),
          const SizedBox(height: 14),
          if (p != null && p.summary.isNotEmpty) ...[
            Text(
              p.summary,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: PetDetailPage._sub,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (tags.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFAF6F4),
                borderRadius: BorderRadius.circular(14),
              ),
              child: EmptyView(
                text: p == null ? '画像分析中，敬请期待' : '暂无性格标签',
                compact: true,
              ),
            )
          else
            // 每行两个；最后落单的标签通栏（对齐设计稿第 5 条通栏）
            for (int i = 0; i < tags.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              if (i + 1 < tags.length)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _Reveal(
                          delay: Duration(milliseconds: 40 + 80 * i),
                          dy: 0.08,
                          child: _PersonaTile(
                            data: _personaFrom(
                              tags[i],
                              _palette[i % _palette.length],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Reveal(
                          delay: Duration(milliseconds: 120 + 80 * i),
                          dy: 0.08,
                          child: _PersonaTile(
                            data: _personaFrom(
                              tags[i + 1],
                              _palette[(i + 1) % _palette.length],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                _Reveal(
                  delay: Duration(milliseconds: 40 + 80 * i),
                  dy: 0.08,
                  child: _PersonaTile(
                    data: _personaFrom(tags[i], _palette[i % _palette.length]),
                  ),
                ),
            ],
        ],
      ),
    );
  }

  static _Persona _personaFrom(PetPersonalityTag tag, (Color, Color) palette) {
    return _Persona(
      icon: _iconFor(tag.key),
      logo: tag.logo,
      color: palette.$1,
      bg: palette.$2,
      title: tag.name,
      desc: tag.explanation,
    );
  }

  /// key → 兜底 Material 图标（SVG logo 缺失/异常时用）
  static IconData _iconFor(String key) {
    switch (key.toLowerCase()) {
      case 'active':
        return Icons.bolt_rounded;
      case 'docile':
        return Icons.favorite_rounded;
      case 'curious':
        return Icons.explore_rounded;
      case 'foodie':
        return Icons.restaurant_rounded;
      case 'sunny':
        return Icons.wb_sunny_rounded;
      case 'guard':
        return Icons.verified_user_rounded;
      case 'night':
        return Icons.dark_mode_rounded;
      default:
        return Icons.auto_awesome_rounded;
    }
  }
}

/// 单个画像标签数据。
class _Persona {
  final IconData icon;

  /// 后端返回的 SVG 字符串（可为空）
  final String logo;
  final Color color;
  final Color bg;
  final String title;
  final String desc;
  const _Persona({
    required this.icon,
    this.logo = '',
    required this.color,
    required this.bg,
    required this.title,
    required this.desc,
  });
}

/// 单个画像标签：白圆彩icon + 标题 + 描述。
class _PersonaTile extends StatelessWidget {
  final _Persona data;
  const _PersonaTile({required this.data});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: data.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: data.color.withValues(alpha: 0.16),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: _logoIcon(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(data.title,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: PetDetailPage._ink)),
                if (data.desc.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(data.desc,
                      style: const TextStyle(
                          fontSize: 12,
                          color: PetDetailPage._sub,
                          height: 1.4)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 标签图标：优先渲染后端返回的 SVG 字符串（按标签主色着色），失败/缺失走兜底图标
  Widget _logoIcon() {
    final logo = data.logo;
    if (logo.contains('<svg')) {
      return SvgPicture.string(
        logo,
        width: 16,
        height: 16,
        colorFilter: ColorFilter.mode(data.color, BlendMode.srcIn),
        errorBuilder: (_, _, _) => Icon(data.icon, size: 16, color: data.color),
      );
    }
    return Icon(data.icon, size: 16, color: data.color);
  }
}

/// 基础资料卡：标题 + 编辑按钮 + 两列键值对，数据取当前选中宠物档案。
class _BaseInfoCard extends StatelessWidget {
  /// 当前宠物资料（详情接口数据或列表项兜底）
  final PetInfo? pet;

  /// 编辑保存返回后触发页面重新拉取详情
  final Future<void> Function()? onChanged;

  const _BaseInfoCard({this.pet, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final pet = this.pet;
    const empty = '未填写';
    final typeText = switch (pet?.type ?? '') {
      'cat' => '猫猫',
      'dog' => '狗狗',
      '' => empty,
      final t => t,
    };
    final variety = (pet?.variety.isNotEmpty == true) ? pet!.variety : empty;
    final sexText = switch (pet?.sex ?? '') {
      'male' => '♂ 公',
      'female' => '♀ 母',
      '' => empty,
      final s => s,
    };
    final ageLabel = pet?.ageLabel ?? '/';
    final ageText = ageLabel == '/' ? empty : ageLabel;
    final weight = pet?.weight ?? 0;
    final weightText = weight <= 0
        ? empty
        : '${weight == weight.roundToDouble() ? weight.toInt() : weight.toStringAsFixed(1)}kg';
    final sterilization = pet?.sterilization ?? '';
    final sterilizationText = sterilization.isEmpty
        ? empty
        : (sterilization == 'y' ? '已绝育' : '未绝育');
    // 每行两个键值对
    final rows = <List<(String, String)>>[
      [('类型', typeText), ('品种', variety)],
      [('性别', sexText), ('年龄', ageText)],
      [('体重', weightText), ('绝育', sterilizationText)],
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF8E6B84).withValues(alpha: 0.07),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 卡片头：标题 + 编辑胶囊
          Row(
            children: [
              const Text('基础资料',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: PetDetailPage._ink)),
              const Spacer(),
              _Pressable(
                onTap: () async {
                  final petState = context.read<PetState>();
                  // 优先用详情接口返回的宠物数据（含最新 petUserShow 视频字段）
                  final current = pet ?? petState.selectedPet;
                  if (current == null) return;
                  final changed = await Navigator.of(context).pushNamed<bool>(
                    AppRoutes.petEdit,
                    arguments: current,
                  );
                  if (changed == true) {
                    await petState.refresh();
                    await onChanged?.call();
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: PetDetailPage._tagBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text('编辑',
                      style: TextStyle(
                          fontSize: 12, color: PetDetailPage._pinkText)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 两列键值对
          for (int i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            _Reveal(
              delay: Duration(milliseconds: 60 * i),
              dy: 0.16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int j = 0; j < rows[i].length; j++) ...[
                    if (j > 0) const SizedBox(width: 16),
                    Expanded(
                      child: _InfoItem(
                          label: rows[i][j].$1, value: rows[i][j].$2),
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

/// 单个键值对：灰 label + 深色 value。
class _InfoItem extends StatelessWidget {
  final String label;
  final String value;
  const _InfoItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style:
                const TextStyle(fontSize: 14, color: PetDetailPage._sub)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: PetDetailPage._ink)),
        ),
      ],
    );
  }
}

/// 入场揭示：淡入 + 轻微上移，可设置延迟做依次出现的节奏。
class _Reveal extends StatefulWidget {
  const _Reveal({
    required this.child,
    this.delay = Duration.zero,
    this.dy = 0.05,
  });

  final Widget child;

  /// 出现延迟，用于交错（stagger）节奏。
  final Duration delay;

  /// 初始下移量（相对自身高度的比例）。
  final double dy;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  bool _on = false;

  @override
  void initState() {
    super.initState();
    // 首帧后再置位，保证隐式动画有初值可比对
    Future<void>.delayed(widget.delay, () {
      if (mounted) setState(() => _on = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _on ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _on ? Offset.zero : Offset(0, widget.dy),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 按压缩放反馈：按下轻微缩小，松开回弹。
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
