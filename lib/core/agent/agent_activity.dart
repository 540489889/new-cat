/// Agent 动态条目（后端 `GET /app/agent/feed` 返回的 `AgentActivityVo`）。
class AgentActivity {
  final String activityId;
  final String petId;

  /// 类型：`insight`（洞察）/ `suggestion`（建议）
  final String type;
  final String title;
  final String content;

  /// 发生时间（`yyyy-MM-dd HH:mm:ss`）
  final String occurredAt;

  /// 相对时间文案（如「昨天 18:00」）
  final String relativeText;

  /// 关联设备 SN（无则空串）
  final String deviceSn;

  const AgentActivity({
    required this.activityId,
    required this.petId,
    required this.type,
    required this.title,
    required this.content,
    required this.occurredAt,
    required this.relativeText,
    required this.deviceSn,
  });

  bool get isSuggestion => type.toLowerCase() == 'suggestion';

  /// 卡片/全屏面板展示的时间：优先 relativeText，缺失时从 occurredAt 取 MM-dd HH:mm
  String get timeLabel {
    final rel = relativeText.trim();
    if (rel.isNotEmpty) return rel;
    final raw = occurredAt.trim();
    if (raw.length >= 16) return raw.substring(5, 16);
    return raw;
  }

  factory AgentActivity.fromJson(Map<String, dynamic> json) {
    return AgentActivity(
      activityId: json['activityId']?.toString() ?? '',
      petId: json['petId']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      occurredAt: (json['occurredAt'] ?? json['createTime'] ?? '').toString(),
      relativeText: (json['relativeText'] ?? '').toString(),
      deviceSn: (json['deviceSn'] ?? '').toString(),
    );
  }
}
