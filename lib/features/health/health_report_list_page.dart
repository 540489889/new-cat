import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_common.dart';
import 'health_report_detail_page.dart';

/// 智能报告列表（P23）：HLT-14 `GET /app/health/reports`。
class HealthReportListPage extends StatefulWidget {
  const HealthReportListPage({super.key});

  @override
  State<HealthReportListPage> createState() => _HealthReportListPageState();
}

class _HealthReportListPageState extends State<HealthReportListPage> {
  static const List<(String, String)> _typeTabs = [
    ('', '全部'),
    ('weekly', '周报'),
    ('daily', '日报'),
    ('monthly', '月报'),
    ('yearly', '年报'),
  ];

  String _type = '';
  int _pageNum = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<HealthReport> _items = const [];

  bool _started = false;
  int? _loadedPetId;

  Future<void> _load({bool refresh = true}) async {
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
    final petId = mounted ? context.read<PetState>().selectedPet?.id : null;
    final page = refresh ? 1 : _pageNum + 1;
    final res = await HealthApi.fetchReports(
      petId: petId,
      type: _type.isEmpty ? null : _type,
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
        _items = refresh ? res.data!.rows : [..._items, ...res.data!.rows];
        _error = null;
      } else if (refresh) {
        _error = res.message;
      }
    });
  }

  void _openDetail(HealthReport report) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HealthReportDetailPage(reportId: report.id),
      ),
    );
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'daily':
        return '日报';
      case 'weekly':
        return '周报';
      case 'monthly':
        return '月报';
      case 'yearly':
        return '年报';
      default:
        return type.isEmpty ? '报告' : type;
    }
  }

  @override
  Widget build(BuildContext context) {
    final petId = context.select<PetState, int?>((s) => s.selectedPet?.id);
    if (!_started || petId != _loadedPetId) {
      _started = true;
      _loadedPetId = petId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    return HealthScaffold(
      title: '智能报告',
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _typeTabs.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (_type == _typeTabs[i].$1) return;
                          setState(() => _type = _typeTabs[i].$1);
                          _load();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _type == _typeTabs[i].$1
                                ? HealthColors.brand
                                : Colors.white,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _typeTabs[i].$2,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _type == _typeTabs[i].$1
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
          ),
          Expanded(
            child: _loading
                ? const HealthLoading()
                : _error != null && _items.isEmpty
                    ? HealthError(message: _error!, onRetry: _load)
                    : _items.isEmpty
                        ? const Center(child: EmptyView(text: '暂无健康报告'))
                        : RefreshIndicator(
                            color: HealthColors.brand,
                            onRefresh: _load,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                              children: [
                                for (final r in _items)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: HealthCard(
                                      margin: EdgeInsets.zero,
                                      onTap: () => _openDetail(r),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 42,
                                            height: 42,
                                            decoration: BoxDecoration(
                                              color: HealthColors.iconBg,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            alignment: Alignment.center,
                                            child: Image.asset(
                                              'assets/images/icon/m-b3.png',
                                              width: 24,
                                              height: 24,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: HealthColors
                                                            .iconBg,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                          6,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        _typeLabel(r.type),
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: HealthColors
                                                              .iconInk,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        r.rangeText,
                                                        style: const TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: HealthColors
                                                              .ink,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  '生成于 ${healthFmtDateTime(r.generatedAt)}',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: HealthColors.sub,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                            Icons.chevron_right,
                                            size: 18,
                                            color: HealthColors.sub,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (_items.length < _total)
                                  Center(
                                    child: TextButton(
                                      onPressed: _loadingMore
                                          ? null
                                          : () => _load(refresh: false),
                                      child: Text(
                                        _loadingMore
                                            ? '加载中...'
                                            : '加载更多（${_items.length}/$_total）',
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
