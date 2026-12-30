import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';

/// Còn bao lâu tới ngày hẹn, và có cần chú ý không.
(String, bool) appointmentStatus(JsonMap appointment, DateTime now) {
  if (appointment['done'] == true) return ('Đã khám', false);
  final due = DateTime.parse(appointment['due_on'].toString());
  // Dùng UTC để ngày đổi giờ mùa hè không làm lệch số ngày
  final days = DateTime.utc(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    < 0 => ('Đã đi khám chưa?', true),
    0 => ('Hôm nay', true),
    1 => ('Ngày mai', true),
    _ => ('Còn $days ngày', false),
  };
}

/// Một lịch tái khám trong thẻ "Giấy khám và lịch hẹn".
class AppointmentRow extends StatelessWidget {
  final JsonMap appointment;
  final bool canEdit;
  final bool isDark;
  final VoidCallback onEdit;
  final ValueChanged<bool> onDone;
  final VoidCallback onReport;

  const AppointmentRow({
    super.key,
    required this.appointment,
    required this.canEdit,
    required this.isDark,
    required this.onEdit,
    required this.onDone,
    required this.onReport,
  });

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final done = a['done'] == true;
    final (status, needsCare) = appointmentStatus(a, DateTime.now());
    final muted = AppColors.getTextSecondary(isDark);
    final day = formatHealthDate(DateTime.parse(a['due_on'].toString()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        const SizedBox(height: 10),
        Text(
          ['Tái khám $day', ?a['due_time']].join(', '),
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        for (final text in [a['place'], a['note']])
          if (text != null)
            Text('$text', style: TextStyle(color: muted, fontSize: 13)),
        Text(
          status,
          style: TextStyle(
            color: needsCare ? AppColors.getPrimary(isDark) : muted,
            fontSize: 13,
            fontWeight: needsCare ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            if (canEdit && !done)
              OutlinedButton(
                onPressed: () => onDone(true),
                child: const Text('Đã đi khám'),
              ),
            if (canEdit && done)
              TextButton(
                onPressed: () => onDone(false),
                child: const Text('Hoàn tác'),
              ),
            if (!done)
              TextButton(onPressed: onReport, child: const Text('Tạo báo cáo')),
            if (canEdit)
              TextButton(onPressed: onEdit, child: const Text('Sửa')),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
