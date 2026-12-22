import 'package:tdesign_flutter/tdesign_flutter.dart';

/// 生日选择弹窗：tdesign 滚轮 [TDateTimePicker]（年/月/日）+ 顶部取消/确定。
///
/// 返回选中的日期（仅年月日，时分秒为 0）；取消或点蒙层返回 null。
Future<DateTime?> showBirthdayPicker(
  BuildContext context, {
  DateTime? initial,
}) {
  final now = DateTime.now();
  return showDateWheelPicker(
    context,
    initial: initial ?? DateTime(now.year - 3, now.month, now.day),
    title: '选择生日',
    firstDate: DateTime(1900, 1, 1),
    lastDate: DateTime(now.year, now.month, now.day),
  );
}

/// 通用日期滚轮选择弹窗（年/月/日，样式与生日选择一致）。
///
/// 默认可选范围 2000-01-01 ~ 2100-12-31，用于到期日期等可包含未来日期的场景。
Future<DateTime?> showDateWheelPicker(
  BuildContext context, {
  DateTime? initial,
  String title = '选择日期',
  DateTime? firstDate,
  DateTime? lastDate,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _DateWheelSheet(
      initial: initial,
      title: title,
      firstDate: firstDate ?? DateTime(2000, 1, 1),
      lastDate: lastDate ?? DateTime(2100, 12, 31),
    ),
  );
}

class _DateWheelSheet extends StatefulWidget {
  const _DateWheelSheet({
    required this.title,
    required this.firstDate,
    required this.lastDate,
    this.initial,
  });

  final String title;
  final DateTime firstDate;
  final DateTime lastDate;

  /// 当前已选日期（未设置时回落到今天）
  final DateTime? initial;

  @override
  State<_DateWheelSheet> createState() => _DateWheelSheetState();
}

class _DateWheelSheetState extends State<_DateWheelSheet> {
  static const Color _brand = Color(0xFF7F6370);
  static const Color _ink = Color(0xFF3D2E33);
  static const Color _sub = Color(0xFFA89EA2);

  late DateTime _selected;
  late TDateTimePickerValue _value;

  DateTime _clamp(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    if (day.isBefore(widget.firstDate)) return widget.firstDate;
    if (day.isAfter(widget.lastDate)) return widget.lastDate;
    return day;
  }

  @override
  void initState() {
    super.initState();
    _selected = _clamp(widget.initial ?? DateTime.now());
    _value = TDateTimePickerValue(
      year: _selected.year,
      month: _selected.month,
      day: _selected.day,
    );
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.firstDate;
    final end = widget.lastDate;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 顶部操作栏
          SizedBox(
            height: 52,
            child: Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    '取消',
                    style: TextStyle(fontSize: 15, color: _sub),
                  ),
                ),
                Expanded(
                  child: Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: _ink,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, _selected),
                  child: const Text(
                    '确定',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _brand,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 0.5, color: Color(0x14000000)),
          // tdesign 滚轮：年 / 月 / 日
          TDateTimePicker(
            value: _value,
            mode: DateTimePickerMode(dateMode: DateMode.date),
            start: TDateTimePickerValue(
              year: start.year,
              month: start.month,
              day: start.day,
            ),
            end: TDateTimePickerValue(
              year: end.year,
              month: end.month,
              day: end.day,
            ),
            onChanged: (v) {
              setState(() {
                _value = v;
                // 滚轮滚动时实时记录候选值，确定时回传
                _selected = v.toDateTime(fallback: _selected);
              });
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
