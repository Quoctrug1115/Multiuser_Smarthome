import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../services/medication_reminders.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';
import 'health_sheet.dart';
import 'medications_sheet.dart';

/// Các lần uống thuốc hôm nay. Đặt [key] theo hồ sơ để không lẫn thuốc của
/// người khác; [version] tăng lên thì tải lại.
class DosesSection extends StatefulWidget {
  final JsonMap profile;
  final int version;
  final bool isDark;
  final Future<void> Function(JsonMap dose, String status) onMark;
  final Future<void> Function() onChanged;

  const DosesSection({
    super.key,
    required this.profile,
    required this.version,
    required this.isDark,
    required this.onMark,
    required this.onChanged,
  });

  @override
  State<DosesSection> createState() => _DosesSectionState();
}

class _DosesSectionState extends State<DosesSection> {
  final _reminders = MedicationReminders.instance;
  JsonList? _doses;
  String? _error;
  bool _remind = false;
  int _request = 0;

  // Trạng thái đổi theo giờ dù không ai bấm gì, và qua nửa đêm là sang ngày mới
  late final Timer _timer;

  bool get _canEdit => widget.profile['access'] != 'view';

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
    _load();
    if (_reminders.isSupported) {
      _reminders.isOn(widget.profile).then((on) {
        if (mounted) setState(() => _remind = on);
      });
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(DosesSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final doses = await ApiService().getDoses(
        widget.profile['id'].toString(),
      );
      if (!mounted || request != _request) return;
      setState(() {
        _doses = doses;
        _error = null;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _manage() async {
    await showHealthSheet(context, MedicationsSheet(profile: widget.profile));
    await widget.onChanged();
    await _reminders.sync();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 14,
    );
    final doses = _doses;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                'Thuốc hôm nay',
                style: TextStyle(
                  color: AppColors.getTextPrimary(isDark),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton.icon(
                onPressed: _manage,
                icon: const Icon(Icons.medication_outlined, size: 18),
                label: Text(_canEdit ? 'Quản lý thuốc' : 'Xem lịch thuốc'),
              ),
            ],
          ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark)))
          else if (doses == null)
            Text('Đang tải lịch thuốc...', style: muted)
          else if (doses.isEmpty)
            Text('Hôm nay không có thuốc nào cần uống.', style: muted)
          else
            for (final d in doses) ...[
              const Divider(height: 1),
              _row(d, isDark),
            ],
          if (_reminders.isSupported) ...[
            const Divider(height: 1),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _remind,
              title: const Text(
                'Nhắc trên điện thoại này',
                style: TextStyle(fontSize: 14),
              ),
              subtitle: ValueListenableBuilder(
                valueListenable: _reminders.blocked,
                builder: (_, blocked, _) => Text(
                  blocked && _remind
                      ? 'Điện thoại đang chặn thông báo. Hãy bật thông báo '
                            'cho app trong Cài đặt của máy.'
                      : 'Nhắc uống thuốc và lịch tái khám, kể cả khi tắt app. '
                            'Thông báo không ghi tên người hay tên thuốc.',
                  style: TextStyle(
                    fontSize: 12,
                    color: blocked && _remind
                        ? AppColors.getDanger(isDark)
                        : AppColors.getTextSecondary(isDark),
                  ),
                ),
              ),
              onChanged: (on) {
                setState(() => _remind = on);
                _reminders.setOn(widget.profile, on);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(JsonMap d, bool isDark) {
    final ink = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    final status = d['status'];
    final done = status == 'taken' || status == 'skipped';
    final (label, color) = switch (status) {
      'taken' => ('Đã uống', AppColors.getPrimary(isDark)),
      'skipped' => ('Đã bỏ qua', muted),
      'due' => ('Đến giờ uống', AppColors.getPrimary(isDark)),
      'late' => ('Quá giờ, chưa xác nhận', AppColors.getDanger(isDark)),
      _ => ('Chưa tới giờ', muted),
    };
    final by = done && d['marked_at'] != null
        ? ': ${d['marked_by'] ?? 'người đã xóa tài khoản'}, '
              '${formatHealthClock(d['marked_at'].toString())}'
        : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(56),
            child: Text(
              formatHealthClock(d['due_at'].toString()),
              style: TextStyle(
                color: ink,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [d['name'], ?d['dose']].join(', '),
                  style: TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (d['note'] != null)
                  Text(
                    d['note'].toString(),
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                Text('$label$by', style: TextStyle(color: color, fontSize: 13)),
                if (_canEdit) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (done)
                        TextButton(
                          onPressed: () => widget.onMark(d, 'pending'),
                          child: const Text('Hoàn tác'),
                        )
                      else ...[
                        if (status == 'upcoming')
                          OutlinedButton(
                            onPressed: () => widget.onMark(d, 'taken'),
                            child: const Text('Đã uống'),
                          )
                        else
                          ElevatedButton(
                            onPressed: () => widget.onMark(d, 'taken'),
                            child: const Text('Đã uống'),
                          ),
                        TextButton(
                          onPressed: () => widget.onMark(d, 'skipped'),
                          child: const Text('Bỏ qua'),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
