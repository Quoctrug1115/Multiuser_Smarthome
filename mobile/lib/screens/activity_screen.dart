import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../utils/activity_format.dart';
import '../utils/health_format.dart';
import '../widgets/glass.dart';

/// Ai, luật nào hay công tắc nào đã bật/tắt thiết bị, và lúc nào.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final _api = ApiService();
  List<ActivityItem>? _items;
  JsonList _devices = [];
  String? _next;
  String? _error;
  String? _deviceId;
  String? _source;
  bool _busy = false;

  /// Đổi bộ lọc khi trang cũ chưa tải xong thì bỏ kết quả cũ.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    try {
      final devices = await _api.getDevices();
      if (!mounted) return;
      setState(
        () => _devices = [
          for (final d in devices)
            if (!const {
              'sensor',
              'dht22',
            }.contains('${d['device_type']}'.toLowerCase()))
              d,
        ],
      );
    } catch (_) {
      // Không có danh sách thì vẫn xem được lịch sử, chỉ thiếu ô lọc thiết bị
    }
  }

  Future<void> _load({String? cursor}) async {
    final request = ++_request;
    setState(() => _busy = true);
    try {
      final page = await _api.getActivity(
        deviceId: _deviceId,
        source: _source,
        cursor: cursor,
      );
      if (!mounted || request != _request) return;
      final items = [
        for (final item in page['items'] as List)
          ActivityItem.fromJson(item as Map),
      ];
      setState(() {
        _items = cursor == null ? items : [...?_items, ...items];
        _next = page['next']?.toString();
        _error = null;
        _busy = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = healthErrorText(e);
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final muted = AppColors.getTextSecondary(isDark);
    final items = _items;
    final days = <String, List<ActivityItem>>{};
    for (final item in items ?? const <ActivityItem>[]) {
      days.putIfAbsent(formatActivityDay(item.time), () => []).add(item);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.getTextPrimary(isDark),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.getTextPrimary(isDark),
        ),
        title: const Text('Lịch sử hoạt động'),
      ),
      body: RefreshIndicator(
        color: AppColors.getPrimary(isDark),
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _filter(
              label: 'Thiết bị',
              all: 'Tất cả thiết bị',
              value: _deviceId,
              options: {
                for (final d in _devices) d['id'].toString(): '${d['name']}',
              },
              onChanged: (v) => _deviceId = v,
            ),
            const SizedBox(height: 12),
            _filter(
              label: 'Bật/tắt bằng',
              all: 'Tất cả',
              value: _source,
              options: activitySources,
              onChanged: (v) => _source = v,
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(
                  color: AppColors.getDanger(isDark),
                  fontWeight: FontWeight.w600,
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _load,
                  child: const Text('Thử lại'),
                ),
              ),
            ] else if (items == null)
              Text('Đang tải lịch sử...', style: TextStyle(color: muted))
            else if (items.isEmpty)
              Text(
                _deviceId != null || _source != null
                    ? 'Không có lần bật/tắt nào khớp bộ lọc.'
                    : 'Chưa có lần bật/tắt nào được ghi lại.',
                style: TextStyle(color: muted),
              ),
            for (final MapEntry(key: day, value: list) in days.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _DayCard(day: day, items: list, isDark: isDark),
              ),
            if (_next != null)
              Center(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _load(cursor: _next),
                  child: Text(_busy ? 'Đang tải...' : 'Xem thêm'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _filter({
    required String label,
    required String all,
    required String? value,
    required Map<String, String> options,
    required ValueChanged<String?> onChanged,
  }) => DropdownButtonFormField<String?>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      DropdownMenuItem(child: Text(all)),
      for (final MapEntry(:key, value: text) in options.entries)
        DropdownMenuItem(
          value: key,
          child: Text(text, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      onChanged(v);
      _load();
    },
  );
}

class _DayCard extends StatelessWidget {
  final String day;
  final List<ActivityItem> items;
  final bool isDark;

  const _DayCard({
    required this.day,
    required this.items,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            day,
            style: TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          for (final (i, item) in items.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.getBorder(isDark)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Icon(
                    Icons.power_settings_new,
                    size: 20,
                    color: item.isOn ? AppColors.getPrimary(isDark) : muted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: TextStyle(
                            color: ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${formatActivityClock(item.time)}, ${item.cause}',
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.isOn ? 'Bật' : 'Tắt',
                    style: TextStyle(
                      color: item.isOn ? AppColors.getPrimary(isDark) : muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
