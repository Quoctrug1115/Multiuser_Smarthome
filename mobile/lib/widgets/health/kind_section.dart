import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';
import '../home/home_pill.dart';
import 'level_badge.dart';
import 'reading_chart.dart';

/// Biểu đồ và lịch sử của một chỉ số. Đặt [key] theo hồ sơ và chỉ số để không
/// lẫn số liệu; [version] tăng lên thì tải lại.
class KindSection extends StatefulWidget {
  final JsonMap profile;
  final HealthKind kind;
  final int version;
  final bool isDark;
  final Future<void> Function(JsonMap reading) onDelete;

  const KindSection({
    super.key,
    required this.profile,
    required this.kind,
    required this.version,
    required this.isDark,
    required this.onDelete,
  });

  @override
  State<KindSection> createState() => _KindSectionState();
}

class _KindSectionState extends State<KindSection> {
  static const _collapsed = 10;

  final _api = ApiService();
  int _days = 30;
  bool _showAll = false;
  ({int days, JsonList readings, Map? limits})? _loaded;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(KindSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final days = _days;
    final id = widget.profile['id'].toString();
    try {
      final readings = await _api.getHealthReadings(
        id,
        kind: widget.kind.key,
        days: days,
      );
      final thresholds = await _api.getHealthThresholds(id);
      if (!mounted || request != _request) return;
      final limits = thresholds
          .where((t) => t['kind'] == widget.kind.key)
          .firstOrNull?['limits'];
      setState(() {
        _error = null;
        _loaded = (
          days: days,
          readings: readings,
          limits: limits is Map ? limits : null,
        );
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = healthErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final loaded = _loaded;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 14,
    );
    return GlassCard(
      padding: const EdgeInsets.all(16),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.kind.label} (${widget.kind.unit})',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            runSpacing: 8,
            children: [
              for (final days in const [7, 30, 90])
                HomePill(
                  label: '$days ngày',
                  selected: _days == days,
                  color: AppColors.getPrimary(isDark),
                  isDark: isDark,
                  onTap: () {
                    setState(() => _days = days);
                    _load();
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark)))
          else if (loaded == null)
            Text('Đang tải số đo...', style: muted)
          else if (loaded.readings.isEmpty)
            Text(
              'Chưa có số đo nào trong ${loaded.days} ngày qua.',
              style: muted,
            )
          else ...[
            ReadingChart(
              readings: loaded.readings,
              limits: loaded.limits,
              kind: widget.kind,
              days: loaded.days,
              isDark: isDark,
            ),
            const SizedBox(height: 8),
            for (final r
                in _showAll
                    ? loaded.readings
                    : loaded.readings.take(_collapsed)) ...[
              const Divider(height: 1),
              _row(r, isDark),
            ],
            if (loaded.readings.length > _collapsed)
              TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll
                      ? 'Thu gọn'
                      : 'Xem đủ ${loaded.readings.length} lần đo',
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _row(JsonMap r, bool isDark) {
    final note = r['note'] == null ? '' : ', ${r['note']}';
    final source = healthSourceText(r['source']);
    final small = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 12,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatHealthReading(r),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${formatHealthTime(r['measured_at'].toString())}$note',
                  style: small,
                ),
                if (source != null) Text(source, style: small),
              ],
            ),
          ),
          if (r['source'] != 'simulated')
            LevelBadge(level: r['level']?.toString(), isDark: isDark),
          if (widget.profile['access'] != 'view')
            IconButton(
              tooltip: 'Xóa số đo',
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: AppColors.getDanger(isDark),
              ),
              onPressed: () => widget.onDelete(r),
            ),
        ],
      ),
    );
  }
}
