import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';

enum ProfileAction {
  addReading,
  measure,
  report,
  share,
  thresholds,
  edit,
  delete,
}

/// Thông tin của người đang xem và các thao tác họ cho phép.
class ProfileCard extends StatelessWidget {
  final JsonMap profile;
  final bool isDark;
  final ValueChanged<ProfileAction> onAction;

  const ProfileCard({
    super.key,
    required this.profile,
    required this.isDark,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    final access = profile['access'];
    final phone = profile['emergency_phone']?.toString();
    final sex = healthSexLabels[profile['sex']];
    final height = profile['height_cm'];
    final facts = [
      '${profile['age']} tuổi',
      ?sex,
      if (height is num) 'cao ${formatHealthNumber(height)} cm',
    ].join(', ');

    final report = OutlinedButton.icon(
      onPressed: () => onAction(ProfileAction.report),
      icon: const Icon(Icons.description_outlined, size: 18),
      label: const Text('Báo cáo'),
    );

    return GlassCard(
      padding: const EdgeInsets.all(16),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile['full_name'].toString(),
                      style: TextStyle(
                        color: ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(facts, style: TextStyle(color: muted, fontSize: 13)),
                  ],
                ),
              ),
              if (access == 'manage')
                PopupMenuButton<ProfileAction>(
                  tooltip: 'Thao tác khác',
                  icon: Icon(Icons.more_vert, color: muted),
                  color: AppColors.getSurface(isDark),
                  onSelected: onAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: ProfileAction.edit,
                      child: Text('Sửa hồ sơ'),
                    ),
                    PopupMenuItem(
                      value: ProfileAction.delete,
                      child: Text('Xóa hồ sơ'),
                    ),
                  ],
                ),
            ],
          ),
          if (profile['conditions'] != null) ...[
            const SizedBox(height: 8),
            Text(
              profile['conditions'].toString(),
              style: TextStyle(color: ink, fontSize: 14),
            ),
          ],
          if (phone != null)
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: phone));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Đã sao chép số điện thoại'),
                    backgroundColor: AppColors.secondary,
                  ),
                );
              },
              icon: const Icon(Icons.phone_outlined, size: 18),
              label: Text(
                '${profile['emergency_name'] ?? 'Liên hệ khẩn cấp'}: $phone',
              ),
            ),
          const SizedBox(height: 10),
          if (access == 'view') ...[
            Text(
              'Bạn được chia sẻ quyền xem hồ sơ này.',
              style: TextStyle(color: muted, fontSize: 13),
            ),
            const SizedBox(height: 8),
            report,
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => onAction(ProfileAction.addReading),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nhập số đo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => onAction(ProfileAction.measure),
                  icon: const Icon(Icons.sensors, size: 18),
                  label: const Text('Đo bằng cảm biến'),
                ),
                report,
                if (access == 'manage') ...[
                  OutlinedButton(
                    onPressed: () => onAction(ProfileAction.share),
                    child: const Text('Chia sẻ'),
                  ),
                  OutlinedButton(
                    onPressed: () => onAction(ProfileAction.thresholds),
                    child: const Text('Ngưỡng'),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
