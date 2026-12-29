import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';

/// Một cảnh báo bất thường.
class AlertCard extends StatelessWidget {
  final AiAlert alert;
  final bool isDark;
  final Color cyan;

  const AlertCard({
    super.key,
    required this.alert,
    required this.isDark,
    required this.cyan,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = _severityColor(alert.severity, cyan, isDark);
    final severityLabel = alert.severity.trim().isEmpty
        ? 'HIGH'
        : alert.severity.toUpperCase();

    final metaParts = <String>[];
    if (alert.deviceName != null && alert.deviceName!.trim().isNotEmpty) {
      metaParts.add('Thiết bị: ${alert.deviceName}');
    }
    if (alert.roomName != null && alert.roomName!.trim().isNotEmpty) {
      metaParts.add('Phòng: ${alert.roomName}');
    }
    if (alert.sensorValue != null) {
      metaParts.add('Giá trị đo: ${alert.sensorValue!.toStringAsFixed(1)}');
    }
    if (alert.zScore != null) {
      metaParts.add('Z-Score: ${alert.zScore!.toStringAsFixed(2)}');
    }

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: badgeColor.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: badgeColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  alert.title,
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.getTint(isDark, badgeColor, 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  severityLabel,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (alert.message.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              alert.message,
              style: TextStyle(
                color: AppColors.getTextSecondary(isDark),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          if (metaParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              metaParts.join(' • '),
              style: TextStyle(
                color: cyan,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Thời gian: ${_formatTimestamp(alert.createdAt)}',
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(String raw) {
    if (raw.trim().isEmpty) return 'Vừa xong';
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      final local = parsed.toLocal();
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      final ss = local.second.toString().padLeft(2, '0');
      final dd = local.day.toString().padLeft(2, '0');
      final mo = local.month.toString().padLeft(2, '0');
      return '$hh:$mm:$ss $dd/$mo';
    }
    return raw;
  }

  Color _severityColor(String severity, Color cyan, bool isDark) {
    switch (severity.trim().toLowerCase()) {
      case 'critical':
      case 'high':
        return AppColors.getDanger(isDark);
      case 'medium':
      case 'warning':
        return AppColors.getTextPrimary(isDark);
      default:
        return cyan;
    }
  }
}
