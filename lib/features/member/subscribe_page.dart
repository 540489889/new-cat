import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/user/user_state.dart';
import '../../core/user/vip_api.dart';
import '../../shared/widgets/status_bar_style.dart';

/// 会员权益页（移植自参考项目 f-cat 的 `pages/member/subscribe_infor.dart`）。
///
/// 数据来源：
/// - 会员状态：`UserState`（来自登录响应 / `GET /app/member/info` 的 vip / vipExpire）
/// - 套餐列表：`GET /app/vip/vips`
///
/// 支付：后端暂无会员下单/支付接口（与 f-cat 一致），
/// 弹层完成套餐与支付方式选择后给出提示。
class SubscribePage extends StatefulWidget {
  const SubscribePage({super.key});

  @override
  State<SubscribePage> createState() => _SubscribePageState();
}

class _SubscribePageState extends State<SubscribePage> {
  static const Color _bg = Color(0xFFFFF7F3);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);
  static const Color _cardBg = Color(0xFFFFEFE7);

  List<VipPlan> _plans = const [];
  bool _loadingPlans = false;
  bool _sheetOpen = false;

  /// 是否已勾选《增值服务协议》
  bool _agreed = false;

  @override
  void initState() {
    super.initState();
    // 进页面刷新一次会员信息，保证 vip / vipExpire 是最新的
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<UserState>().refreshFromServer();
    });
  }

  Future<void> _showBuySheet() async {
    if (_sheetOpen || _loadingPlans) return;
    if (!_agreed) {
      TToast.showText('请先阅读并同意《增值服务协议》', context: context);
      return;
    }
    _sheetOpen = true;
    setState(() => _loadingPlans = true);
    final result = await VipApiService.getVipPlans();
    if (!mounted) return;
    setState(() {
      _plans = result.plans;
      _loadingPlans = false;
    });
    if (!result.isSuccess || _plans.isEmpty) {
      _sheetOpen = false;
      TToast.showText(
        result.isSuccess ? '暂无可用套餐' : result.message,
        context: context,
      );
      return;
    }
    final chosen = await showModalBottomSheet<VipPlan>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BuySheet(plans: _plans),
    );
    _sheetOpen = false;
    if (!mounted || chosen == null) return;
    // 后端暂未提供会员下单/支付接口，这里只回执用户选择
    TToast.showText('已选择「${chosen.name}」，会员支付即将开放', context: context);
  }

  @override
  Widget build(BuildContext context) {
    final userState = context.watch<UserState>();
    final brand = context.tTheme.brandColor;
    final info = userState.userInfo;
    final vip = (info?['vip'] as num?)?.toInt() ?? 0;
    final vipExpire = info?['vipExpire']?.toString();
    final isVip = vip == 1;
    final vipText = isVip && vipExpire != null
        ? '会员有效期至 $vipExpire'
        : '暂未开通会员';

    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: TNavBar(
          title: const Text('订阅服务权益详情'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 会员状态卡
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFFE0D4), Color(0xFFFFF1EA)],
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: ClipOval(
                            child: userState.avatarUrl != null
                                ? Image.network(
                                    userState.avatarUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Image.asset(
                                      'assets/images/group-1.png',
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                : Image.asset(
                                    'assets/images/group-1.png',
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                userState.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: _ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                vipText,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isVip ? brand : _sub,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          height: 38,
                          child: ElevatedButton(
                            onPressed: _loadingPlans ? null : _showBuySheet,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: brand,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(19),
                              ),
                            ),
                            child: Text(
                              isVip ? '续费' : '开通会员',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // 三个核心权益概览
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: const [
                          Expanded(
                            child: _FeatureItem(
                              icon: Icons.hd_outlined,
                              label: '完整回看',
                              desc: '不错过重要时刻',
                            ),
                          ),
                          Expanded(
                            child: _FeatureItem(
                              icon: Icons.video_collection_outlined,
                              label: '每日短片',
                              desc: '智能剪辑萌宠日常',
                            ),
                          ),
                          Expanded(
                            child: _FeatureItem(
                              icon: Icons.cloud_outlined,
                              label: '云储空间',
                              desc: '安全存储更省心',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _BenefitCard(
                index: 1,
                title: '完整视频回看',
                body: '智能识别萌宠自动录像，完整记录爱宠日常点滴。'
                    '可选 3 天 / 7 天云端留存，支持加密传输与存储。',
                image: 'assets/images/device/device1.png',
              ),
              const SizedBox(height: 12),
              _BenefitCard(
                index: 2,
                title: '每日精彩短片',
                body: '自动汇总昨日萌宠日常，一键生成 30 秒趣味短片，支持分享与下载。',
                image: 'assets/images/device/device2.png',
              ),
              const SizedBox(height: 12),
              _BenefitCard(
                index: 3,
                title: '超大云储空间',
                body: '实拍视频足量存储，海量萌宠影像随心存。全程加密保护，隐私无忧。',
                image: 'assets/images/device/device3.png',
              ),
              const SizedBox(height: 22),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _loadingPlans ? null : _showBuySheet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                  child: _loadingPlans
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          isVip ? '续费会员' : '开通会员',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              // 协议勾选：必须勾选才能发起购买（未勾选时点按钮会提示）
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _agreed = !_agreed),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _agreed ? brand : _sub,
                          width: 1.2,
                        ),
                        color: _agreed ? brand : Colors.transparent,
                      ),
                      child: _agreed
                          ? const Icon(
                              Icons.check,
                              size: 11,
                              color: Colors.white,
                            )
                          : null,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          text: '我已阅读并同意',
                          style: const TextStyle(fontSize: 12, color: _sub),
                          children: [
                            TextSpan(
                              text: '《增值服务协议》',
                              style: TextStyle(fontSize: 12, color: brand),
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
        ),
      ),
    );
  }
}

/// 顶部三列权益概览
class _FeatureItem extends StatelessWidget {
  const _FeatureItem({
    required this.icon,
    required this.label,
    required this.desc,
  });

  final IconData icon;
  final String label;
  final String desc;

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: brand.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 20, color: brand),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _SubscribePageState._ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          desc,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: _SubscribePageState._sub),
        ),
      ],
    );
  }
}

/// 单条权益卡
class _BenefitCard extends StatelessWidget {
  const _BenefitCard({
    required this.index,
    required this.title,
    required this.body,
    required this.image,
  });

  final int index;
  final String title;
  final String body;
  final String image;

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: brand.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '权益 $index',
                  style: TextStyle(fontSize: 12, color: brand),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _SubscribePageState._ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 120,
            decoration: BoxDecoration(
              color: _SubscribePageState._cardBg,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Image.asset(image, width: 180, fit: BoxFit.contain),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              color: _SubscribePageState._sub,
            ),
          ),
        ],
      ),
    );
  }
}

/// 购买会员底部弹层：套餐选择 + 支付方式。
class _BuySheet extends StatefulWidget {
  const _BuySheet({required this.plans});

  final List<VipPlan> plans;

  @override
  State<_BuySheet> createState() => _BuySheetState();
}

class _BuySheetState extends State<_BuySheet> {
  static const Color _ink = Color(0xFF3D2E33);

  int _selected = 0;
  int _payMethod = 0; // 0 微信 / 1 支付宝

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    final plans = widget.plans;
    if (_selected >= plans.length) _selected = 0;
    final plan = plans[_selected];

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Text(
                    '购买会员',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: _SubscribePageState._ink,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: const Icon(
                        Icons.close,
                        size: 22,
                        color: _SubscribePageState._sub,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1EAE4)),
            // 套餐用 Wrap 排布：卡片高度由内容决定，不再被固定高度的横向
            // ListView 约束。固定高 + Column 在系统字号放大/小屏时会报
            // “bottom overflowed”（常见 by 36px）。
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 12.0;
                  final columns = plans.length >= 3 ? 3 : plans.length;
                  final cardWidth =
                      (constraints.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var i = 0; i < plans.length; i++)
                        SizedBox(
                          width: cardWidth,
                          child: _PlanCard(
                            plan: plans[i],
                            active: i == _selected,
                            onTap: () => setState(() => _selected = i),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            // 支付方式
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '支付方式',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _PayOption(
                          label: '微信支付',
                          active: _payMethod == 0,
                          activeColor: const Color(0xFF09BB07),
                          onTap: () => setState(() => _payMethod = 0),
                          leading: Image.asset(
                            'assets/images/icon/login-1.png',
                            width: 22,
                            height: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _PayOption(
                          label: '支付宝',
                          active: _payMethod == 1,
                          activeColor: const Color(0xFF1677FF),
                          onTap: () => setState(() => _payMethod = 1),
                          leading: Container(
                            width: 22,
                            height: 22,
                            decoration: const BoxDecoration(
                              color: Color(0xFF1677FF),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              '支',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(plan),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  child: Text(
                    '确认支付 ¥${plan.price.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            // 协议已在进入弹层前勾选，这里只留底部安全留白
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }
}

/// 单个套餐卡（高度随内容与字号自适应，不设固定高度）
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.active,
    required this.onTap,
  });

  final VipPlan plan;
  final bool active;
  final VoidCallback onTap;

  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: active ? brand.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? brand : const Color(0xFFEDE5E0),
            width: active ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (plan.tag != null && plan.tag!.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: active ? brand : const Color(0xFFF5F1EE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  plan.tag!,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: active ? Colors.white : _sub,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              plan.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '¥${plan.price.toStringAsFixed(0)}',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: active ? brand : _ink,
              ),
            ),
            Text(
              '¥${plan.originalPrice.toStringAsFixed(0)}',
              style: const TextStyle(
                fontSize: 12,
                color: _sub,
                decoration: TextDecoration.lineThrough,
              ),
            ),
            const SizedBox(height: 6),
            if (plan.saveLabel != null && plan.saveLabel!.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: active
                      ? brand.withValues(alpha: 0.1)
                      : const Color(0xFFFAF8F6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  plan.saveLabel!,
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? brand : _sub,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 支付方式单选卡
class _PayOption extends StatelessWidget {
  const _PayOption({
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    required this.leading,
  });

  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? activeColor : const Color(0xFFE8E8E8),
            width: active ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            leading,
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active
                    ? const Color(0xFF333333)
                    : const Color(0xFF999999),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
