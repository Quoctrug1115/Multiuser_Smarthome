import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/away_format.dart';
import '../../utils/health_format.dart';
import '../../utils/scene_format.dart';
import '../glass.dart';
import '../health/health_sheet.dart';
import 'away_sheet.dart';

/// Bật/tắt chế độ vắng nhà trên màn Tổng quan.
class AwayCard extends StatefulWidget {
  /// Báo khi có người vừa bật, tắt hoặc đổi cài đặt.
  final Stream<void> changes;

  /// Chủ nhà và Admin. Thành viên khác chỉ bật và tắt.
  final bool canEdit;

  const AwayCard({super.key, required this.changes, required this.canEdit});

  @override
  State<AwayCard> createState() => _AwayCardState();
}

class _AwayCardState extends State<AwayCard> {
  JsonMap? _away;
  String? _error;
  String? _message;
  bool _busy = false;
  StreamSubscription<void>? _sub;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = widget.changes.listen((_) => _load());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final away = await ApiService().getAway();
      if (mounted) {
        setState(() {
          _away = away;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _toggle(bool isOn) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final away = await ApiService().setAway(isOn);
      final ran = away['scene_run'];
      if (!mounted) return;
      setState(() {
        _away = away;
        _error = null;
        if (ran is Map) {
          _message = describeRun('${ran['name']}', JsonMap.from(ran));
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    final saved = await showHealthSheet(
      context,
      AwaySheet(settings: JsonMap.from(_away!['settings'] as Map)),
    );
    if (saved) _load();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final danger = AppColors.getDanger(isDark);
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    final away = _away;
    final isOn = away?['is_on'] == true;
    final started = isOn
        ? DateTime.parse('${away!['started_at']}').toLocal()
        : null;
    final now = DateTime.now();
    final armsAt = started == null
        ? null
        : awayArmsAt(started, away!['grace_minutes'] as int, now);
    final sensors = away == null
        ? null
        : awaySensorText(away['sensors'] as List);

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            started == null
                ? 'Vắng nhà'
                : 'Đang vắng nhà từ ${awaySince(started, now)}',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            started == null
                ? 'Báo khi có chuyển động, bật tắt đèn như có người ở'
                : '${away!['started_by'] ?? 'Một thành viên'} đã bật. '
                      '${armsAt == null ? 'Đang canh.' : 'Bắt đầu canh lúc $armsAt.'}',
            style: muted,
          ),
          if (sensors?.ok != null) ...[
            const SizedBox(height: 8),
            Text(
              '${isOn ? 'Cảm biến đang hoạt động' : 'Cảm biến sẵn sàng'}: '
              '${sensors!.ok}.',
              style: muted,
            ),
          ],
          if (sensors?.problem != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    sensors!.problem!,
                    style: TextStyle(
                      color: danger,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: danger, fontSize: 13),
              ),
            ),
          ],
          // Kết quả chạy kịch bản chỉ còn đúng khi chế độ đang bật
          if (isOn && _message != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(_message!, style: muted)),
          ],
          if (away != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy ? null : () => _toggle(!isOn),
                    child: Text(isOn ? 'Tôi đã về' : 'Bật vắng nhà'),
                  ),
                ),
                if (widget.canEdit) ...[
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Cài đặt vắng nhà',
                    onPressed: _edit,
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
