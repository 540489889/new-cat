import '../http/api_client.dart';

/// VIP 会员接口（对齐参考项目 f-cat 的 `VipApiService`）。
///
/// 接口：`GET /app/vip/vips`，data 为套餐数组。
class VipApiService {
  VipApiService._();

  static final ApiClient _api = ApiClient.instance;

  /// 获取 VIP 套餐列表。
  static Future<VipListResult> getVipPlans() async {
    final res = await _api.get('/app/vip/vips');
    if (!res.isSuccess) return VipListResult.fail(res.message);
    final plans = res.asList
        .whereType<Map<String, dynamic>>()
        .map(VipPlan.fromJson)
        .toList();
    return VipListResult.ok(plans);
  }
}

/// 会员套餐（字段对齐后端：title / price / orgPrice / tag / subtitle）。
class VipPlan {
  const VipPlan({
    required this.id,
    required this.name,
    required this.price,
    required this.originalPrice,
    this.tag,
    this.saveLabel,
  });

  final int id;
  final String name;
  final double price;
  final double originalPrice;
  final String? tag;

  /// 副标题，如「立省 30 元」
  final String? saveLabel;

  factory VipPlan.fromJson(Map<String, dynamic> json) {
    return VipPlan(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['title']?.toString() ?? '',
      price: (json['price'] as num?)?.toDouble() ?? 0,
      originalPrice: (json['orgPrice'] as num?)?.toDouble() ?? 0,
      tag: json['tag']?.toString(),
      saveLabel: json['subtitle']?.toString(),
    );
  }
}

class VipListResult {
  VipListResult._({
    required this.isSuccess,
    required this.message,
    this.plans = const [],
  });

  final bool isSuccess;
  final String message;
  final List<VipPlan> plans;

  factory VipListResult.ok(List<VipPlan> plans) =>
      VipListResult._(isSuccess: true, message: '成功', plans: plans);

  factory VipListResult.fail([String? msg]) => VipListResult._(
        isSuccess: false,
        message: msg ?? '请求失败',
      );
}
