import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../glass.dart';
import 'home_pill.dart';
import 'icon_orb.dart';

/// Bộ chọn không gian nhà và phòng.
class SpaceSelector extends StatelessWidget {
  final bool isDark;
  final bool isOwner;
  final Color cyan;
  final JsonList houses;
  final JsonList visibleRooms;
  final String selectedHouseId;
  final String selectedRoomId;
  final void Function(String houseId) onSelectHouse;
  final void Function(String roomId) onSelectRoom;
  final VoidCallback onManageSpaces;

  const SpaceSelector({
    super.key,
    required this.isDark,
    required this.isOwner,
    required this.cyan,
    required this.houses,
    required this.visibleRooms,
    required this.selectedHouseId,
    required this.selectedRoomId,
    required this.onSelectHouse,
    required this.onSelectRoom,
    required this.onManageSpaces,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.home_work_outlined, color: cyan, size: 17),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Không gian điều khiển',
                        style: TextStyle(
                          color: AppColors.getTextPrimary(isDark),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (isOwner)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onManageSpaces,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.getPrimaryTint(isDark, 0.15),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Thêm nhà / phòng',
                      style: TextStyle(
                        color: cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                HomePill(
                  label: 'Tất cả nhà (${houses.length})',
                  selected: selectedHouseId == 'ALL',
                  color: cyan,
                  isDark: isDark,
                  onTap: () => onSelectHouse('ALL'),
                ),
                ...houses.map(
                  (h) => HomePill(
                    label: (h['name'] ?? '').toString(),
                    selected: selectedHouseId == h['id'].toString(),
                    color: cyan,
                    isDark: isDark,
                    onTap: () => onSelectHouse(h['id'].toString()),
                  ),
                ),
              ],
            ),
          ),
          if (visibleRooms.isNotEmpty) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _RoomOrb(
                    icon: Icons.home_outlined,
                    label: 'Tất cả phòng',
                    selected: selectedRoomId == 'ALL',
                    isDark: isDark,
                    onTap: () => onSelectRoom('ALL'),
                  ),
                  ...visibleRooms.map(
                    (r) => _RoomOrb(
                      icon: Icons.meeting_room_outlined,
                      label: (r['name'] ?? '').toString(),
                      selected: selectedRoomId == r['id'].toString(),
                      isDark: isDark,
                      onTap: () => onSelectRoom(r['id'].toString()),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Nút tròn chọn phòng.
class _RoomOrb extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _RoomOrb({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 84,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            children: [
              IconOrb(icon: icon, isDark: isDark, active: selected, size: 48),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? AppColors.getTextPrimary(isDark)
                      : AppColors.getTextSecondary(isDark),
                  fontSize: 12,
                  height: 1.25,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
