import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/router/app_router.dart';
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

  Future<void> _openAgreement() async {
    await Navigator.of(context).pushNamed(AppRoutes.valueAddedAgreement);
  }

  /// 会员到期剩余天数；解析失败或已过期返回 null / -1
  int? _daysLeft(String? expire) {
    if (expire == null || expire.trim().isEmpty) return null;
    final dt = DateTime.tryParse(expire.trim().replaceFirst(' ', 'T'));
    if (dt == null) return null;
    final diff = dt.difference(DateTime.now()).inDays;
    return diff >= 0 ? diff : -1;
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
    final isVip = vip == 1 && (vipExpire == null || vipExpire.trim().isNotEmpty);
    final vipText = isVip && vipExpire != null
        ? '会员有效期至 $vipExpire'
        : '暂未开通会员';
    final daysLeft = isVip ? _daysLeft(vipExpire) : null;

    return StatusBarStyle(
      child: Scaffold(
        backgroundColor: _bg,
        appBar: TNavBar(
          title: const Text('订阅服务权益详情'),
          useDefaultBack: true,
          useSafeArea: true,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 会员状态卡
              _VipHeaderCard(
                avatarUrl: userState.avatarUrl,
                username: userState.username,
                isVip: isVip,
                vipText: vipText,
                daysLeft: daysLeft,
                brand: brand,
                loading: _loadingPlans,
                onBuy: _showBuySheet,
              ),
              const SizedBox(height: 20),
              const _SectionTitle(
                title: '会员专属权益',
                subtitle: '开通会员即可解锁以下全部能力',
              ),
              const SizedBox(height: 10),
              const _BenefitCard(
                index: 1,
                icon: Icons.hd_outlined,
                title: '完整视频回看',
                body: '智能识别萌宠后自动录像并上传云端，完整记录爱宠日常点滴；'
                    '可选 3 天 / 7 天云端留存，全程加密传输与存储。',
                tags: ['3 天 / 7 天留存', '加密传输'],
              ),
              const SizedBox(height: 12),
              const _BenefitCard(
                index: 2,
                icon: Icons.movie_creation_outlined,
                title: '每日精彩短片',
                body: '自动汇总前一自然日的萌宠记录素材，一键生成约 30 秒趣味短片，'
                    '支持分享与下载。',
                tags: ['约 30 秒', '支持分享下载'],
              ),
              const SizedBox(height: 12),
              const _BenefitCard(
                index: 3,
                icon: Icons.cloud_done_outlined,
                title: '超大云储空间',
                body: '实拍视频云端存储，具体容量与留存规则以所选套餐为准；'
                    '加密传输与访问控制，守护爱宠隐私。',
                tags: ['云端安全存储', '隐私保护'],
              ),
              const SizedBox(height: 20),
              const _SectionTitle(
                title: '服务说明',
                subtitle: '购买前请了解以下规则',
              ),
              const SizedBox(height: 10),
              const _ServiceNotesCard(),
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
              // 协议勾选：必须勾选才能发起购买；协议名称可点击查看完整条款
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 0,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _agreed = !_agreed),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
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
                          const Text(
                            '我已阅读并同意',
                            style: TextStyle(fontSize: 12, color: _sub),
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _openAgreement,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '《增值服务协议》',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: brand,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 顶部会员状态卡：头像 / 昵称 / 会员状态 / 有效期 + 开通按钮 + 三列权益概览
class _VipHeaderCard extends StatelessWidget {
  const _VipHeaderCard({
    required this.avatarUrl,
    required this.username,
    required this.isVip,
    required this.vipText,
    required this.daysLeft,
    required this.brand,
    required this.loading,
    required this.onBuy,
  });

  final String? avatarUrl;
  final String username;
  final bool isVip;
  final String vipText;
  final int? daysLeft;
  final Color brand;
  final bool loading;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(brand, Colors.white, 0.74)!,
            Color.lerp(brand, Colors.white, 0.9)!,
            Colors.white,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: brand.withValues(alpha: 0.14),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            // 装饰圆：柔化卡片背景，不抢文字
            Positioned(
              top: -46,
              right: -30,
              child: _DecoCircle(
                size: 128,
                color: brand.withValues(alpha: 0.10),
              ),
            ),
            Positioned(
              top: 28,
              right: 46,
              child: _DecoCircle(
                size: 56,
                color: brand.withValues(alpha: 0.08),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                          child: avatarUrl != null
                              ? Image.network(
                                  avatarUrl!,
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
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: _SubscribePageState._ink,
                                    ),
                                  ),
                                ),
                                if (isVip) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: brand,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.workspace_premium,
                                          size: 11,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 2),
                                        Text(
                                          '会员',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              vipText,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isVip
                                    ? brand
                                    : _SubscribePageState._sub,
                              ),
                            ),
                            if (isVip && daysLeft != null && daysLeft! >= 0) ...[
                              const SizedBox(height: 2),
                              Text(
                                daysLeft == 0
                                    ? '今日到期，续费可延续权益'
                                    : '剩余 $daysLeft 天，到期不会自动扣费',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: _SubscribePageState._sub,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 36,
                        child: ElevatedButton(
                          onPressed: loading ? null : onBuy,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: brand,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          child: Text(
                            isVip ? '续费' : '开通会员',
                            style: const TextStyle(
                              fontSize: 13.5,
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
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Row(
                      children: [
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
          ],
        ),
      ),
    );
  }
}

/// 会员卡装饰圆
class _DecoCircle extends StatelessWidget {
  const _DecoCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

/// 分区标题：左侧品牌色竖条 + 主标题 + 副标题
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 3,
          height: 16,
          margin: const EdgeInsets.only(top: 3),
          decoration: BoxDecoration(
            color: brand,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _SubscribePageState._ink,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: _SubscribePageState._sub,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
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
          style: const TextStyle(fontSize: 10.5, color: _SubscribePageState._sub),
        ),
      ],
    );
  }
}

/// 单条权益卡：图标 + 标题 + 说明 + 卖点标签（紧凑、不占大图）
class _BenefitCard extends StatelessWidget {
  const _BenefitCard({
    required this.index,
    required this.icon,
    required this.title,
    required this.body,
    this.tags = const [],
  });

  final int index;
  final IconData icon;
  final String title;
  final String body;
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1E8E4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  brand.withValues(alpha: 0.18),
                  brand.withValues(alpha: 0.08),
                ],
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 22, color: brand),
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
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _SubscribePageState._ink,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: brand.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '权益 $index',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: brand,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.65,
                    color: _SubscribePageState._sub,
                  ),
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _SubscribePageState._cardBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(fontSize: 11, color: brand),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 服务说明卡：不自动续费 / 到期数据 / 退款 / 设备依赖
class _ServiceNotesCard extends StatelessWidget {
  const _ServiceNotesCard();

  static const List<(String, String)> _notes = [
    (
      '不自动续费',
      '当前为单次购买，会员到期后自动终止，不会自动扣费；如未来上线自动续费会单独明示并征得同意。'
    ),
    (
      '到期数据提醒',
      '会员到期后，超出留存时效的视频 / 短片可能无法访问或被清理，建议提前下载备份。'
    ),
    (
      '退款说明',
      '虚拟服务开通后原则上不支持无理由退款；重复扣费、支付后未开通等异常可联系在线客服处理。'
    ),
    (
      '设备依赖',
      '回看 / 短片 / 云存储需配合指定智能设备，并在设备在线、网络正常时使用。'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final brand = context.tTheme.brandColor;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1E8E4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _notes.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    color: brand,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _notes[i].$1,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _SubscribePageState._ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _notes[i].$2,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.6,
                          color: _SubscribePageState._sub,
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
  /// 微信支付入口开关：当前先隐藏，默认使用支付宝。
  static const bool _showWechatPay = false;

  int _payMethod = _showWechatPay ? 0 : 1; // 0 微信 / 1 支付宝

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
                      if (_showWechatPay) ...[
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
                      ],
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
