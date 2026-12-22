import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/health/health_api.dart';
import '../../core/pet/pet_state.dart';
import '../../shared/widgets/empty_view.dart';
import 'health_anomaly_detail_page.dart';
import 'health_common.dart';

/// 近期异常列表（HLT-05 `GET /app/health/anomalies`，分页 + 状态筛选）。
class HealthAnomalyListPage extends StatefulWidget {
  const HealthAnomalyListPage({super.key});

  @override
  State<HealthAnomalyListPage> createState() => _HealthAnomalyListPageState();
}

class _HealthAnomalyListPageState extends State<HealthAnomalyListPage> {
  static const List<(String, String)> _statusTabs = [
    ('ALL', '全部'),
    ('PENDING', '待处理'),
    ('RECOVERED', '已恢复'),
    ('HANDLED', '已处理'),
  ];

  String _status = 'ALL';
  int _pageNum = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<HealthAnomaly> _items = const [];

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
    final res = await HealthApi.fetchAnomalies(
      petId: petId,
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
        _items = refresh
            ? res.data!.rows
            : [..._items, ...res.data!.rows];
        _error = null;
      } else if (refresh) {
        _error = res.message;
      }
    });
  }

  Future<void> _openDetail(HealthAnomaly item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HealthAnomalyDetailPage(
          anomalyId: item.id,
          initial: item,
        ),
      ),
    );
    // 详情页可能标记已处理，返回后统一刷新
    if (mounted) _load();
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
      title: '近期异常',
      body: Column(
        children: [
          // 状态筛选
          SizedBox(
            height: 46,
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _statusTabs.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (_status == _statusTabs[i].$1) return;
                          setState(() => _status = _statusTabs[i].$1);
                          _load();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _status == _statusTabs[i].$1
                                ? HealthColors.brand
                                : Colors.white,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _statusTabs[i].$2,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _status == _statusTabs[i].$1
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
                        ? const Center(child: EmptyView(text: '暂无异常记录'))
                        : RefreshIndicator(
                            color: HealthColors.brand,
                            onRefresh: _load,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                              children: [
                                for (final item in _items)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _AnomalyCard(
                                      item: item,
                                      onTap: () => _openDetail(item),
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
                                  )
                                else if (_items.length > 4)
                                  const Center(
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        '没有更多了',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: HealthColors.sub,
                                        ),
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

class _AnomalyCard extends StatelessWidget {
  const _AnomalyCard({required this.item, required this.onTap});

  final HealthAnomaly item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDevice = item.type.toUpperCase() == 'DEVICE';
    return HealthCard(
      margin: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/images/icon/lb-ico.png',
                width: 16,
                height: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: HealthColors.ink,
                  ),
                ),
              ),
              HealthTagPill(code: item.statusTag.code, text: item.statusTag.text),
            ],
          ),
          if (item.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.description,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: HealthColors.body,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: isDevice
                      ? const Color(0xFFECEEFA)
                      : HealthColors.iconBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isDevice ? '设备异常' : '行为异常',
                  style: TextStyle(
                    fontSize: 10,
                    color: isDevice
                        ? HealthColors.purple
                        : HealthColors.iconInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                item.occurredDate,
                style: const TextStyle(fontSize: 11, color: HealthColors.sub),
              ),
              const Spacer(),
              const Icon(
                Icons.chevron_right,
                size: 16,
                color: HealthColors.sub,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
