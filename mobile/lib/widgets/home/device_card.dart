import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';
import 'icon_orb.dart';

/// Ô thiết bị: biểu tượng tròn và công tắc ở trên, tên và phòng ở dưới.
/// Công tắc luôn kèm chữ Bật/Tắt.
class HomeDeviceCard extends StatelessWidget {
  final JsonMap device;
  final String roomName;
  final bool isDark;
  final bool isOwner;
  final bool canControl;
  final Future<void> Function(bool newVal) onToggle;
  final VoidCallback onEdit;
  final Future<void> Function() onDelete;

  const HomeDeviceCard({
    super.key,
    required this.device,
    required this.roomName,
    required this.isDark,
    required this.isOwner,
    required this.canControl,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  static bool isDeviceOn(JsonMap device) {
    final raw = device['is_on'] ?? device['status'] ?? device['state'];
    if (raw is bool) return raw;
    final str = (raw ?? '').toString().trim().toLowerCase();
    return str == 'true' || str == 'on' || str == '1' || str == 'active';
  }

  static IconData iconForType(String type) {
    switch (type.toLowerCase()) {
      case 'light':
        return Icons.lightbulb_outline;
      case 'fan':
        return Icons.air;
      case 'ac':
        return Icons.ac_unit;
      case 'sensor':
        return Icons.sensors;
      default:
        return Icons.power_settings_new;
    }
  }

  /// Tên hiển thị của loại thiết bị; mã lạ giữ nguyên.
  static String labelForType(String type) {
    switch (type.toLowerCase()) {
      case 'light':
        return 'Đèn';
      case 'switch':
        return 'Công tắc';
      case 'fan':
        return 'Quạt';
      case 'ac':
        return 'Điều hòa';
      case 'sensor':
        return 'Cảm biến';
      case 'tất cả':
        return 'Tất cả';
      default:
        return type;
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (device['name'] ?? 'Thiết bị').toString();
    final type = (device['device_type'] ?? 'switch').toString();
    final topic = (device['mqtt_topic'] ?? '').toString();
    final isSensor = type.toLowerCase() == 'sensor';
    final isOn = isDeviceOn(device);
    final isOnline = device['is_online'] != false;
    final lit = isOn && isOnline && !isSensor;
    // Quyền theo từng thiết bị do backend trả về (khách có thời hạn)
    final deviceRight = device['can_control'];
    final allowed = deviceRight is bool ? deviceRight : canControl;

    final text = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    final danger = AppColors.getDanger(isDark);
    final small = TextStyle(color: muted, fontSize: 12, height: 1.4);

    return GlassBlur(
      borderRadius: BorderRadius.circular(22),
      child: AnimatedContainer(
        duration: MediaQuery.of(context).disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
        decoration: AppColors.getCard(isDark, on: lit),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  IconOrb(icon: iconForType(type), isDark: isDark, on: lit),
                  const Spacer(),
                  if (isSensor)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        isOnline ? 'Đang đo' : '',
                        style: small.copyWith(fontWeight: FontWeight.w600),
                      ),
                    )
                  else ...[
                    Text(
                      isOn ? 'Bật' : 'Tắt',
                      style: TextStyle(
                        color: lit ? AppColors.getLiveInk(isDark) : muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Semantics(
                      label: name,
                      child: Switch(
                        value: isOn,
                        onChanged: (allowed && isOnline)
                            ? (val) => onToggle(val)
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isOwner)
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.more_vert, color: muted, size: 20),
                    tooltip: 'Tùy chọn $name',
                    color: AppColors.getSurface(isDark),
                    onSelected: (action) async {
                      if (action == 'edit') {
                        onEdit();
                      } else if (action == 'delete') {
                        await onDelete();
                      }
                    },
                    itemBuilder: (_) => [
                      _menuItem(
                        'edit',
                        Icons.edit_outlined,
                        'Chỉnh sửa',
                        AppColors.getTextPrimary(isDark),
                      ),
                      _menuItem(
                        'delete',
                        Icons.delete_outline,
                        'Xóa thiết bị',
                        danger,
                      ),
                    ],
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    roomName.isNotEmpty
                        ? '$roomName • ${labelForType(type)}'
                        : labelForType(type),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                  Text(
                    topic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                  if (!allowed && !isSensor)
                    Text(
                      'Bạn chỉ có quyền xem',
                      style: small.copyWith(fontWeight: FontWeight.w600),
                    ),
                  if (!isOnline)
                    Text(
                      'Mất kết nối',
                      style: small.copyWith(
                        color: danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label,
    Color color,
  ) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: color, fontSize: 14)),
        ],
      ),
    );
  }
}
