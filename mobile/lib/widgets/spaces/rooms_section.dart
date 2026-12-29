import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';
import 'space_widgets.dart';

/// Danh sách phòng, lọc theo nhà.
class RoomsSection extends StatelessWidget {
  final bool isDark;
  final bool isAdmin;
  final Color cyan;
  final Color green;
  final JsonList houses;
  final JsonList rooms;
  final String filterHouseId;
  final void Function(String houseId) onFilterHouse;
  final String Function(String houseId) resolveHouseName;
  final int Function(String roomId) countDevices;
  final void Function(JsonMap room) onShowDetail;
  final void Function(String roomId) onShowDevices;
  final void Function(JsonMap room) onEdit;
  final void Function(JsonMap room) onDelete;

  const RoomsSection({
    super.key,
    required this.isDark,
    required this.isAdmin,
    required this.cyan,
    required this.green,
    required this.houses,
    required this.rooms,
    required this.filterHouseId,
    required this.onFilterHouse,
    required this.resolveHouseName,
    required this.countDevices,
    required this.onShowDetail,
    required this.onShowDevices,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final visibleRooms = filterHouseId == 'ALL'
        ? rooms
        : rooms
              .where((r) => (r['house_id'] ?? '').toString() == filterHouseId)
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (houses.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                SpacePill(
                  label: 'Tất cả nhà',
                  selected: filterHouseId == 'ALL',
                  color: cyan,
                  isDark: isDark,
                  onTap: () => onFilterHouse('ALL'),
                ),
                ...houses.map(
                  (h) => SpacePill(
                    label: (h['name'] ?? '').toString(),
                    selected: filterHouseId == h['id'].toString(),
                    color: cyan,
                    isDark: isDark,
                    onTap: () => onFilterHouse(h['id'].toString()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (visibleRooms.isEmpty)
          SpaceEmptyBox(
            isDark: isDark,
            text: 'Chưa có phòng nào thuộc lựa chọn hiện tại.',
          )
        else
          ...visibleRooms.map((r) {
            final id = r['id'].toString();
            final name = (r['name'] ?? 'Phòng').toString();
            final floor = r['floor'] ?? 1;
            final houseId = (r['house_id'] ?? '').toString();
            final houseName = (r['house_name'] ?? resolveHouseName(houseId))
                .toString();
            final devCount = countDevices(id);

            return GlassCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: AppColors.getGlass(isDark),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppColors.getBorder(isDark)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.getPrimaryTint(isDark, 0.15),
                    child: Icon(Icons.meeting_room, color: green, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$name (Tầng $floor)',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${houseName.isNotEmpty ? "$houseName • " : ""}$devCount thiết bị',
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.info_outline, color: green, size: 19),
                    tooltip: 'Xem chi tiết phòng',
                    onPressed: () => onShowDetail(r),
                  ),
                  IconButton(
                    icon: Icon(Icons.devices, color: cyan, size: 19),
                    tooltip: 'Xem thiết bị trong phòng',
                    onPressed: () => onShowDevices(id),
                  ),
                  if (isAdmin) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () => onEdit(r),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: AppColors.getDanger(isDark),
                      ),
                      onPressed: () => onDelete(r),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}
