import 'package:provider/provider.dart';
import 'package:tdesign_flutter/tdesign_flutter.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/confirm_dialog.dart';
import '../../shared/widgets/date_picker_sheet.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_common.dart';

/// 健康/护理页（P20-P22）：护理提醒列表（HLT-08~12）+ 护理记录（HLT-13/16）。
class HealthCarePage extends StatefulWidget {
  const HealthCarePage({super.key, this.initialStatus, this.initialTab = 0});

  /// 初始状态筛选（如健康 Tab「还有N项待关注」传入 `EXPIRING`）。
  final String? initialStatus;

  /// 0 护理提醒 / 1 护理记录。
  final int initialTab;

  @override
  State<HealthCarePage> createState() => _HealthCarePageState();
}

class _HealthCarePageState extends State<HealthCarePage> {
  static const List<(String, String)> _categoryTabs = [
    ('', '全部'),
    ('HEALTH', '健康用药'),
    ('GROOMING', '护理美容'),
    ('CLEAN', '日常清洁'),
  ];
  static const List<(String, String)> _statusTabs = [
    ('', '全部状态'),
    ('EXPIRING', '即将到期'),
    ('EXPIRED', '已过期'),
    ('DONE', '已完成'),
  ];

  late int _tab;
  String _category = '';
  String _status = '';

  // 提醒状态
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _pageNum = 1;
  int _total = 0;
  List<CareReminder> _reminders = const [];

  // 记录状态
  bool _recLoading = true;
  bool _recLoadingMore = false;
  String? _recError;
  int _recPageNum = 1;
  int _recTotal = 0;
  List<CareRecord> _records = const [];

  bool _started = false;
  int? _loadedPetId;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    final st = widget.initialStatus ?? '';
    _status = const ['EXPIRING', 'EXPIRED', 'DONE'].contains(st) ? st : '';
  }

  int? get _petId => context.read<PetState>().selectedPet?.id;

  Future<void> _loadReminders({bool refresh = true}) async {
    if (refresh) {
      if (mounted) {
        setState(() {
          _loading = true;
          _error = null;
          _pageNum = 1;
        });
      }
    } else {
      if (_loadingMore) return;
      setState(() => _loadingMore = true);
    }
    final page = refresh ? 1 : _pageNum + 1;
    final res = await HealthApi.fetchCareReminders(
      petId: _petId,
      category: _category,
      status: _status,
      pageNum: page,
      pageSize: 10,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      if (res.isSuccess && res.data != null) {
        _total = res.data!.total;
        _pageNum = page;
        _reminders = refresh
            ? res.data!.rows
            : [..._reminders, ...res.data!.rows];
        _error = null;
      } else if (refresh) {
        _error = res.message;
      }
    });
  }

  Future<void> _loadRecords({bool refresh = true}) async {
    if (refresh) {
      if (mounted) {
        setState(() {
          _recLoading = true;
          _recError = null;
          _recPageNum = 1;
        });
      }
    } else {
      if (_recLoadingMore) return;
      setState(() => _recLoadingMore = true);
    }
    final page = refresh ? 1 : _recPageNum + 1;
    final res = await HealthApi.fetchCareRecords(
      petId: _petId,
      pageNum: page,
      pageSize: 10,
    );
    if (!mounted) return;
    setState(() {
      _recLoading = false;
      _recLoadingMore = false;
      if (res.isSuccess && res.data != null) {
        _recTotal = res.data!.total;
        _recPageNum = page;
        _records = refresh
            ? res.data!.rows
            : [..._records, ...res.data!.rows];
        _recError = null;
      } else if (refresh) {
        _recError = res.message;
      }
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    TToast.showText(msg, context: context);
  }

  Future<void> _addReminder() async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReminderEditorSheet(petId: _petId),
    );
    if (body == null || !mounted) return;
    final res = await HealthApi.createCareReminder(body);
    if (!mounted) return;
    _toast(res.isSuccess ? '已添加护理提醒' : res.message);
    if (res.isSuccess) _loadReminders();
  }

  Future<void> _editReminder(CareReminder r) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReminderEditorSheet(petId: _petId, initial: r),
    );
    if (body == null || !mounted) return;
    final res = await HealthApi.updateCareReminder(r.id, body);
    if (!mounted) return;
    _toast(res.isSuccess ? '已更新护理提醒' : res.message);
    if (res.isSuccess) _loadReminders();
  }

  Future<void> _completeReminder(CareReminder r) async {
    final res = await HealthApi.completeCareReminder(r.id);
    if (!mounted) return;
    _toast(res.isSuccess ? '已完成打卡' : res.message);
    if (res.isSuccess) {
      _loadReminders();
      _loadRecords();
    }
  }

  Future<void> _deleteReminder(CareReminder r) async {
    final ok = await showConfirmDialog(
      context,
      content: '确认删除「${r.title}」吗？',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    final res = await HealthApi.deleteCareReminder(r.id);
    if (!mounted) return;
    _toast(res.isSuccess ? '已删除' : res.message);
    if (res.isSuccess) _loadReminders();
  }

  Future<void> _addRecord() async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordEditorSheet(petId: _petId),
    );
    if (body == null || !mounted) return;
    final res = await HealthApi.createCareRecord(body);
    if (!mounted) return;
    _toast(res.isSuccess ? '已添加护理记录' : res.message);
    if (res.isSuccess) _loadRecords();
  }

  @override
  Widget build(BuildContext context) {
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _loadedPetId) {
      _started = true;
      _loadedPetId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadReminders();
        _loadRecords();
      });
    }

    return HealthScaffold(
      title: '健康/护理',
      actions: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tab == 0 ? _addReminder : _addRecord,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: HealthColors.iconBg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add, size: 16, color: HealthColors.brand),
                const SizedBox(width: 2),
                Text(
                  _tab == 0 ? '提醒' : '记录',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: HealthColors.brand,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      body: Column(
        children: [
          // 顶部 Tab：护理提醒 / 护理记录
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < 2; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _tab = i),
                        child: Container(
                          height: 34,
                          width: double.infinity,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _tab == i
                                ? HealthColors.brand
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Center(
                            child: Text(
                              i == 0 ? '护理提醒' : '护理记录',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _tab == i
                                    ? Colors.white
                                    : HealthColors.ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: _tab == 0 ? _buildReminders() : _buildRecords()),
        ],
      ),
    );
  }

  Widget _chipRow({
    required List<(String, String)> tabs,
    required String selected,
    required ValueChanged<String> onSelected,
  }) {
    return SizedBox(
      height: 38,
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var j = 0; j < tabs.length; j++) ...[
                if (j > 0) const SizedBox(width: 8),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (selected == tabs[j].$1) return;
                    onSelected(tabs[j].$1);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: selected == tabs[j].$1
                          ? HealthColors.brand
                          : Colors.white,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      tabs[j].$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: selected == tabs[j].$1
                            ? Colors.white
                            : HealthColors.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReminders() {
    return Column(
      children: [
        _chipRow(
          tabs: _categoryTabs,
          selected: _category,
          onSelected: (v) {
            setState(() => _category = v);
            _loadReminders();
          },
        ),
        const SizedBox(height: 6),
        _chipRow(
          tabs: _statusTabs,
          selected: _status,
          onSelected: (v) {
            setState(() => _status = v);
            _loadReminders();
          },
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _loading
              ? const HealthLoading()
              : _error != null && _reminders.isEmpty
                  ? HealthError(message: _error!, onRetry: _loadReminders)
                  : _reminders.isEmpty
                      ? const Center(child: EmptyView(text: '暂无护理提醒'))
                      : RefreshIndicator(
                          color: HealthColors.brand,
                          onRefresh: _loadReminders,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                            children: [
                              for (final r in _reminders)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _ReminderCard(
                                    reminder: r,
                                    onEdit: () => _editReminder(r),
                                    onDelete: () => _deleteReminder(r),
                                    onComplete: () => _completeReminder(r),
                                  ),
                                ),
                              if (_reminders.length < _total)
                                Center(
                                  child: TextButton(
                                    onPressed: _loadingMore
                                        ? null
                                        : () => _loadReminders(refresh: false),
                                    child: Text(
                                      _loadingMore
                                          ? '加载中...'
                                          : '加载更多（${_reminders.length}/$_total）',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _buildRecords() {
    return Expanded(
      child: _recLoading
          ? const HealthLoading()
          : _recError != null && _records.isEmpty
              ? HealthError(message: _recError!, onRetry: _loadRecords)
              : _records.isEmpty
                  ? const Center(child: EmptyView(text: '暂无护理记录'))
                  : RefreshIndicator(
                      color: HealthColors.brand,
                      onRefresh: _loadRecords,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        children: [
                          for (final r in _records)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _RecordCard(record: r),
                            ),
                          if (_records.length < _recTotal)
                            Center(
                              child: TextButton(
                                onPressed: _recLoadingMore
                                    ? null
                                    : () => _loadRecords(refresh: false),
                                child: Text(
                                  _recLoadingMore
                                      ? '加载中...'
                                      : '加载更多（${_records.length}/$_recTotal）',
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}

String _careTypeLabel(String careType) {
  switch (careType.toUpperCase()) {
    case 'DEWORM':
      return '驱虫';
    case 'VACCINE':
      return '疫苗';
    case 'MEDICATION':
      return '给药';
    case 'CHECKUP':
      return '体检';
    case 'VISIT_VET':
      return '看病';
    case 'HOSPITAL':
      return '住院';
    case 'BATH':
      return '洗澡';
    case 'NAIL_TRIM':
      return '剪指甲';
    case 'HAIR_TRIM':
      return '修剪毛发';
    case 'GROOMING':
      return '美容';
    case 'LITTER_CHANGE':
      return '换猫砂';
    case 'LITTER_WASH':
      return '清洗猫砂盆';
    case 'BOWL_WASH':
      return '清洗水碗';
    case 'FOOD_BOWL_WASH':
      return '清洗食碗';
    default:
      return careType.isEmpty ? '护理' : careType;
  }
}

String _careCategoryLabel(String category) {
  switch (category.toUpperCase()) {
    case 'HEALTH':
      return '健康用药';
    case 'GROOMING':
      return '护理美容';
    case 'CLEAN':
      return '日常清洁';
    default:
      return '护理';
  }
}

({String asset, String title}) _careStyle(CareReminder r) {
  switch (r.careType.toUpperCase()) {
    case 'VACCINE':
    case 'MEDICATION':
    case 'CHECKUP':
    case 'VISIT_VET':
    case 'HOSPITAL':
      return (asset: 'assets/images/icon/w-1.png', title: '健康');
    case 'DEWORM':
    case 'LITTER_CHANGE':
    case 'LITTER_WASH':
    case 'BOWL_WASH':
    case 'FOOD_BOWL_WASH':
      return (asset: 'assets/images/icon/w-2.png', title: '清洁');
    case 'NAIL_TRIM':
    case 'HAIR_TRIM':
    case 'BATH':
    case 'GROOMING':
      return (asset: 'assets/images/icon/w-3.png', title: '洗护');
    default:
      break;
  }
  switch (r.category.toUpperCase()) {
    case 'HEALTH':
      return (asset: 'assets/images/icon/w-1.png', title: '健康');
    case 'CLEAN':
      return (asset: 'assets/images/icon/w-2.png', title: '清洁');
    case 'GROOMING':
      return (asset: 'assets/images/icon/w-3.png', title: '洗护');
    default:
      return (asset: 'assets/images/icon/w-1.png', title: '护理');
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.onEdit,
    required this.onDelete,
    required this.onComplete,
  });

  final CareReminder reminder;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final style = _careStyle(reminder);
    final done = reminder.statusTag.code.toUpperCase() == 'DONE';
    final repeat = reminder.repeatRule;
    return HealthCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFE5F3EE),
                ),
                alignment: Alignment.center,
                child: Image.asset(style.asset, width: 20, height: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          style.title,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: HealthColors.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _careTypeLabel(reminder.careType),
                          style: const TextStyle(
                            fontSize: 11,
                            color: HealthColors.iconInk,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      reminder.title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: HealthColors.body,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  HealthTagPill(
                    code: reminder.statusTag.code,
                    text: reminder.statusTag.text.isEmpty
                        ? '待处理'
                        : reminder.statusTag.text,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reminder.dueDate,
                    style: const TextStyle(
                      fontSize: 10,
                      color: HealthColors.sub,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if ((reminder.remark ?? '').isNotEmpty ||
              (repeat?.enabled ?? false)) ...[
            const SizedBox(height: 8),
            Text(
              [
                if ((reminder.remark ?? '').isNotEmpty) reminder.remark!,
                if (repeat?.enabled == true && repeat?.intervalDays != null)
                  '每 ${repeat!.intervalDays} 天重复',
              ].join(' · '),
              style: const TextStyle(fontSize: 11, color: HealthColors.sub),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _ActionChip(
                label: '编辑',
                onTap: onEdit,
              ),
              const SizedBox(width: 8),
              _ActionChip(
                label: '删除',
                onTap: onDelete,
              ),
              if (!done) ...[
                const SizedBox(width: 8),
                _ActionChip(
                  label: '完成打卡',
                  primary: true,
                  onTap: onComplete,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record});

  final CareRecord record;

  @override
  Widget build(BuildContext context) {
    final style = _careStyle(
      CareReminder(careType: record.careType, category: record.category),
    );
    final title = record.title.isNotEmpty
        ? record.title
        : _careTypeLabel(record.careType);
    return HealthCard(
      margin: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFF3E9EF),
            ),
            alignment: Alignment.center,
            child: Image.asset(style.asset, width: 20, height: 20),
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
                    fontWeight: FontWeight.w700,
                    color: HealthColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    style.title,
                    if (record.source.isNotEmpty)
                      record.source.toUpperCase() == 'MANUAL' ? '手动添加' : '提醒打卡',
                    if (record.remark.isNotEmpty) record.remark,
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 11,
                    color: HealthColors.sub,
                  ),
                ),
              ],
            ),
          ),
          Text(
            healthFmtDateTime(record.occurredAt),
            style: const TextStyle(fontSize: 10, color: HealthColors.sub),
          ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: primary ? HealthColors.brand : HealthColors.iconBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: primary ? Colors.white : HealthColors.brand,
          ),
        ),
      ),
    );
  }
}

const _careTypeOptions = [
  'VACCINE',
  'DEWORM',
  'MEDICATION',
  'CHECKUP',
  'VISIT_VET',
  'HOSPITAL',
  'BATH',
  'NAIL_TRIM',
  'HAIR_TRIM',
  'GROOMING',
  'LITTER_CHANGE',
  'LITTER_WASH',
  'BOWL_WASH',
  'FOOD_BOWL_WASH',
];

String _dateOnly(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 新建/编辑护理提醒底部弹层。
class _ReminderEditorSheet extends StatefulWidget {
  const _ReminderEditorSheet({this.petId, this.initial});

  final int? petId;
  final CareReminder? initial;

  @override
  State<_ReminderEditorSheet> createState() => _ReminderEditorSheetState();
}

class _ReminderEditorSheetState extends State<_ReminderEditorSheet> {
  late final TextEditingController _titleCtrl;
  late String _category;
  late String _careType;
  late DateTime _dueDate;
  late final TextEditingController _remarkCtrl;
  late bool _repeatEnabled;
  late final TextEditingController _intervalCtrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _titleCtrl = TextEditingController(text: i?.title ?? '');
    _category = i?.category.isNotEmpty == true ? i!.category : 'HEALTH';
    _careType = i?.careType.isNotEmpty == true ? i!.careType : 'VACCINE';
    _dueDate = DateTime.tryParse(i?.dueDate ?? '') ?? DateTime.now();
    _remarkCtrl = TextEditingController(text: i?.remark ?? '');
    _repeatEnabled = i?.repeatRule?.enabled ?? false;
    _intervalCtrl = TextEditingController(
      text: '${i?.repeatRule?.intervalDays ?? 30}',
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _remarkCtrl.dispose();
    _intervalCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDateWheelPicker(
      context,
      initial: _dueDate,
      title: '选择到期日期',
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) setState(() => _dueDate = picked);
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入提醒标题');
      return;
    }
    final body = <String, dynamic>{
      if (widget.petId != null && widget.petId! > 0) 'petId': widget.petId,
      'category': _category,
      'careType': _careType,
      'title': title,
      'dueDate': _dateOnly(_dueDate),
      'remark': _remarkCtrl.text.trim().isEmpty
          ? null
          : _remarkCtrl.text.trim(),
      'repeatRule': _repeatEnabled
          ? {
              'enabled': true,
              'intervalDays': int.tryParse(_intervalCtrl.text.trim()) ?? 30,
            }
          : null,
    };
    Navigator.of(context).pop(body);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.initial == null ? '新建护理提醒' : '编辑护理提醒',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: HealthColors.ink,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: '标题'),
            ),
            const SizedBox(height: 12),
            const Text(
              '护理大类',
              style: TextStyle(fontSize: 12, color: HealthColors.sub),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final c in const ['HEALTH', 'GROOMING', 'CLEAN'])
                  _Choice(
                    label: _careCategoryLabel(c),
                    selected: _category == c,
                    onTap: () => setState(() => _category = c),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              '护理类型',
              style: TextStyle(fontSize: 12, color: HealthColors.sub),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _careTypeOptions)
                  _Choice(
                    label: _careTypeLabel(c),
                    selected: _careType == c,
                    onTap: () => setState(() => _careType = c),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text(
                  '到期日期',
                  style: TextStyle(fontSize: 12, color: HealthColors.sub),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: HealthColors.iconBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _dateOnly(_dueDate),
                      style: const TextStyle(
                        fontSize: 13,
                        color: HealthColors.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _remarkCtrl,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Checkbox(
                  value: _repeatEnabled,
                  activeColor: HealthColors.brand,
                  onChanged: (v) =>
                      setState(() => _repeatEnabled = v ?? false),
                ),
                const Text(
                  '周期提醒',
                  style: TextStyle(fontSize: 13, color: HealthColors.ink),
                ),
                if (_repeatEnabled) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 64,
                    child: TextField(
                      controller: _intervalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(hintText: '间隔'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '天',
                    style: TextStyle(fontSize: 13, color: HealthColors.ink),
                  ),
                ],
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  color: HealthColors.warnInk,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: HealthColors.brand,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submit,
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 手动添加护理记录底部弹层（HLT-16）。
class _RecordEditorSheet extends StatefulWidget {
  const _RecordEditorSheet({this.petId});

  final int? petId;

  @override
  State<_RecordEditorSheet> createState() => _RecordEditorSheetState();
}

class _RecordEditorSheetState extends State<_RecordEditorSheet> {
  final _titleCtrl = TextEditingController();
  final _remarkCtrl = TextEditingController();
  final _dateCtrl = TextEditingController(text: _dateOnly(DateTime.now()));
  String _careType = 'VACCINE';
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _remarkCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '请输入记录标题');
      return;
    }
    final body = <String, dynamic>{
      if (widget.petId != null && widget.petId! > 0) 'petId': widget.petId,
      'careType': _careType,
      'title': title,
      'occurredAt': _dateCtrl.text.trim(),
      'remark': _remarkCtrl.text.trim().isEmpty
          ? null
          : _remarkCtrl.text.trim(),
    };
    Navigator.of(context).pop(body);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '添加护理记录',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: HealthColors.ink,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(labelText: '标题'),
            ),
            const SizedBox(height: 12),
            const Text(
              '护理类型',
              style: TextStyle(fontSize: 12, color: HealthColors.sub),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _careTypeOptions)
                  _Choice(
                    label: _careTypeLabel(c),
                    selected: _careType == c,
                    onTap: () => setState(() => _careType = c),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dateCtrl,
              decoration: const InputDecoration(
                labelText: '记录时间',
                hintText: '2026-12-18 或 ISO8601',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _remarkCtrl,
              decoration: const InputDecoration(labelText: '备注（选填）'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  color: HealthColors.warnInk,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: HealthColors.brand,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submit,
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? HealthColors.brand : HealthColors.iconBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : HealthColors.brand,
          ),
        ),
      ),
    );
  }
}
