import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';

/// Cảnh báo chưa ai xác nhận nằm trên; cảnh báo đã xem chỉ hiện khi mở ra.
class HealthAlertsSection extends StatefulWidget {
  final JsonList alerts;
  final bool isDark;
  final Future<void> Function(String id) onAcknowledge;

  const HealthAlertsSection({
    super.key,
    required this.alerts,
    required this.isDark,
    required this.onAcknowledge,
  });

  @override
  State<HealthAlertsSection> createState() => _HealthAlertsSectionState();
}

class _HealthAlertsSectionState extends State<HealthAlertsSection> {
  bool _showKnown = false;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final open = widget.alerts.where((a) => a['acked_at'] == null).toList();
    final known = widget.alerts.where((a) => a['acked_at'] != null).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in open) _card(a, isDark),
        if (known.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showKnown = !_showKnown),
              child: Text(
                _showKnown
                    ? 'Ẩn cảnh báo đã xem'
                    : 'Xem ${known.length} cảnh báo đã xem',
              ),
            ),
          ),
        if (_showKnown)
          for (final a in known) _card(a, isDark),
      ],
    );
  }

  Widget _card(JsonMap a, bool isDark) {
    final acked = a['acked_at'] != null;
    final danger = AppColors.getDanger(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    final level = a['severity'] == 'urgent' ? 'mức khẩn' : 'cần chú ý';
    final seen = acked
        ? ', ${a['acked_by'] ?? 'người đã xóa tài khoản'} đã xem'
        : '';
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AppColors.getCard(isDark).copyWith(
        border: Border.all(color: acked ? AppColors.getBorder(isDark) : danger),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            acked ? Icons.check : Icons.warning_amber_rounded,
            color: acked ? muted : danger,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${a['profile_name']}: $level',
                  style: TextStyle(
                    color: acked ? AppColors.getTextPrimary(isDark) : danger,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  a['message'].toString(),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 14,
                  ),
                ),
                Text(
                  '${formatHealthTime(a['created_at'].toString())}$seen',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                if (!acked) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => widget.onAcknowledge(a['id'].toString()),
                    child: const Text('Tôi đã biết'),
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
