import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';
import 'care_sheet.dart';
import 'health_sheet.dart';

/// Tình trạng cảm biến trong nhà. Đặt [key] theo hồ sơ để không lẫn số liệu;
/// [version] tăng lên thì tải lại.
class CareSection extends StatefulWidget {
  final JsonMap profile;
  final int version;
  final bool isDark;
  final Future<void> Function() onChanged;

  const CareSection({
    super.key,
    required this.profile,
    required this.version,
    required this.isDark,
    required this.onChanged,
  });

  @override
  State<CareSection> createState() => _CareSectionState();
}

class _CareSectionState extends State<CareSection> {
  /// Quá lâu không có số liệu thì đừng để người xem tưởng số cũ là hiện tại.
  static const _staleAfter = Duration(minutes: 2);

  JsonMap? _care;
  String? _error;
  int _request = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
    _load();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(CareSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final care = await ApiService().getCare(widget.profile['id'].toString());
      if (!mounted || request != _request) return;
      setState(() {
        _care = care;
        _error = null;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _edit() async {
    final saved = await showHealthSheet(
      context,
      CareSheet(profileId: widget.profile['id'].toString(), care: _care!),
    );
    if (saved) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final canManage = widget.profile['access'] == 'manage';
    final settings = _care?['settings'] as Map?;
    final isOn =
        settings != null &&
        (settings['motion_enabled'] == true ||
            settings['climate_enabled'] == true);
    // Người chỉ được xem không cần thấy mục chưa bật
    if (!canManage && !isOn) return const SizedBox.shrink();

    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Theo dõi bằng cảm biến trong nhà',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text('Cảm biến chỉ biết có người, không biết là ai.', style: muted),
          const SizedBox(height: 8),
          if (_error != null)
            Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark)))
          else if (_care == null)
            Text('Đang tải...', style: muted)
          else if (!isOn)
            Text(
              'Chưa bật. Khi bật, bạn được báo nếu lâu không thấy chuyển động, '
              'hoặc phòng quá nóng, quá ẩm.',
              style: muted,
            )
          else
            ..._status(settings, isDark, muted),
          if (canManage && _care != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.sensors, size: 18),
                  label: Text(isOn ? 'Cài đặt theo dõi' : 'Bật theo dõi'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _status(Map settings, bool isDark, TextStyle muted) {
    final latest = _care!['latest'] as Map?;
    final seen = latest == null
        ? null
        : DateTime.parse(latest['last_seen'].toString());
    final isStale =
        seen == null || DateTime.now().difference(seen) > _staleAfter;

    String measure(String key, String unit) {
      final value = latest?[key];
      return value is num ? '${formatHealthNumber(value)}$unit' : '--';
    }

    final motion = latest?['has_motion'] == false
        ? 'Cảm biến này không đo chuyển động'
        : latest?['last_motion'] == null
        ? 'Chưa thấy'
        : formatHealthTime(latest!['last_motion'].toString());

    return [
      if (isStale)
        Text(
          seen == null
              ? 'Chưa nhận được số liệu từ cảm biến'
              : 'Mất kết nối từ ${formatHealthTime(seen.toIso8601String())}',
          style: TextStyle(
            color: AppColors.getDanger(isDark),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      if (settings['motion_enabled'] == true)
        _fact('Lần cuối thấy chuyển động', motion, isDark, muted),
      if (settings['climate_enabled'] == true && !isStale)
        Wrap(
          spacing: 24,
          children: [
            _fact(
              'Nhiệt độ (báo từ '
              '${formatHealthNumber(settings['max_temperature'] as num)}°C)',
              measure('temperature', '°C'),
              isDark,
              muted,
            ),
            _fact(
              'Độ ẩm (báo từ '
              '${formatHealthNumber(settings['max_humidity'] as num)}%)',
              measure('humidity', '%'),
              isDark,
              muted,
            ),
          ],
        ),
      if (settings['motion_enabled'] == true)
        Text(
          'Báo khi ${formatHealthNumber(settings['motion_hours'] as num)} giờ '
          'không thấy chuyển động, trong khung '
          '${settings['active_from']}–${settings['active_to']}.',
          style: muted,
        ),
    ];
  }

  Widget _fact(String label, String value, bool isDark, TextStyle muted) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
