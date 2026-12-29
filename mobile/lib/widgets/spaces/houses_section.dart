import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';
import 'space_widgets.dart';

/// Danh sách ngôi nhà.
class HousesSection extends StatelessWidget {
  final bool isDark;
  final bool isAdmin;
  final Color cyan;
  final Color green;
  final JsonList houses;
  final int Function(String houseId) countRooms;
  final int Function(String houseId) countDevices;
  final void Function(JsonMap house) onEdit;
  final void Function(JsonMap house) onDelete;
  final void Function(String houseId) onShowRooms;

  const HousesSection({
    super.key,
    required this.isDark,
    required this.isAdmin,
    required this.cyan,
    required this.green,
    required this.houses,
    required this.countRooms,
    required this.countDevices,
    required this.onEdit,
    required this.onDelete,
    required this.onShowRooms,
  });

  @override
  Widget build(BuildContext context) {
    if (houses.isEmpty) {
      return SpaceEmptyBox(
        isDark: isDark,
        text: 'Chưa có ngôi nhà nào được tạo.\nNhấn "THÊM NHÀ" để khởi tạo không gian đầu tiên.',
      );
    }

    return Column(
      children: houses.map((h) {
        final id = h['id'].toString();
        final name = (h['name'] ?? 'Ngôi nhà').toString();
        final address = (h['address'] ?? 'Chưa cập nhật địa chỉ').toString();
        final roomCount = countRooms(id);
        final deviceCount = countDevices(id);

        return GlassCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: AppColors.getGlass(isDark),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.getBorder(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.getPrimaryTint(isDark, 0.15),
                    child: Icon(Icons.home_work, color: cyan, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          address,
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () => onEdit(h),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: AppColors.getDanger(isDark),
                      ),
                      onPressed: () => onDelete(h),
                    ),
                  ],
                ],
              ),
              const Divider(height: 20),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      '$roomCount phòng • $deviceCount thiết bị',
                      style: TextStyle(
                        color: green,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    InkWell(
                      onTap: () => onShowRooms(id),
                      child: Text(
                        'Xem danh sách phòng →',
                        style: TextStyle(
                          color: cyan,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
