import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../home/device_card.dart';
import 'space_widgets.dart';

/// Danh sách thiết bị, tìm và lọc theo phòng, loại.
class DevicesSection extends StatelessWidget {
  final bool isDark;
  final bool isAdmin;
  final bool canControl;
  final Color cyan;
  final Color green;
  final Color amber;
  final JsonList devices;
  final JsonList rooms;
  final TextEditingController searchCtrl;
  final String filterRoomId;
  final String filterDeviceType;
  final VoidCallback onSearchChanged;
  final void Function(String roomId) onFilterRoom;
  final void Function(String type) onFilterType;
  final String Function(JsonMap device) resolveRoomName;
  final VoidCallback onOpenExcel;
  final Future<void> Function(JsonMap device, bool newVal) onToggle;
  final void Function(JsonMap device) onEdit;
  final Future<void> Function(JsonMap device) onDelete;

  const DevicesSection({
    super.key,
    required this.isDark,
    required this.isAdmin,
    required this.canControl,
    required this.cyan,
    required this.green,
    required this.amber,
    required this.devices,
    required this.rooms,
    required this.searchCtrl,
    required this.filterRoomId,
    required this.filterDeviceType,
    required this.onSearchChanged,
    required this.onFilterRoom,
    required this.onFilterType,
    required this.resolveRoomName,
    required this.onOpenExcel,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final query = searchCtrl.text.trim().toLowerCase();
    final filtered = devices.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();
      final topic = (d['mqtt_topic'] ?? '').toString().toLowerCase();
      final type = (d['device_type'] ?? 'switch').toString().toUpperCase();
      final roomId = (d['room_id'] ?? '').toString();

      final matchQuery =
          query.isEmpty || name.contains(query) || topic.contains(query);
      final matchType =
          filterDeviceType == 'TẤT CẢ' || type == filterDeviceType;
      final matchRoom =
          filterRoomId == 'ALL' ||
          (filterRoomId == 'UNASSIGNED' && roomId.isEmpty) ||
          roomId == filterRoomId;

      return matchQuery && matchType && matchRoom;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAdmin) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: green,
                side: BorderSide(color: green.withOpacity(0.6)),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onPressed: onOpenExcel,
              icon: const Icon(Icons.table_view, size: 18),
              label: const Text(
                'Nhập / xuất danh sách thiết bị Excel (.xlsx)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: searchCtrl,
          onChanged: (_) => onSearchChanged(),
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 14,
          ),
          decoration: InputDecoration(
            hintText: 'Tìm kiếm tên thiết bị hoặc MQTT topic...',
            hintStyle: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 13,
            ),
            prefixIcon: Icon(Icons.search, color: cyan, size: 19),
            filled: true,
            fillColor: AppColors.getPanel(isDark),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              SpacePill(
                label: 'Tất cả phòng',
                selected: filterRoomId == 'ALL',
                color: green,
                isDark: isDark,
                onTap: () => onFilterRoom('ALL'),
              ),
              SpacePill(
                label: 'Chưa gán phòng',
                selected: filterRoomId == 'UNASSIGNED',
                color: amber,
                isDark: isDark,
                onTap: () => onFilterRoom('UNASSIGNED'),
              ),
              ...rooms.map(
                (r) => SpacePill(
                  label: (r['name'] ?? '').toString(),
                  selected: filterRoomId == r['id'].toString(),
                  color: green,
                  isDark: isDark,
                  onTap: () => onFilterRoom(r['id'].toString()),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['TẤT CẢ', 'LIGHT', 'SWITCH', 'FAN', 'AC', 'SENSOR']
                .map(
                  (t) => SpacePill(
                    label: HomeDeviceCard.labelForType(t),
                    selected: filterDeviceType == t,
                    color: cyan,
                    isDark: isDark,
                    onTap: () => onFilterType(t),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          SpaceEmptyBox(
            isDark: isDark,
            text: 'Không có thiết bị nào khớp bộ lọc hiện tại.',
          )
        else
          ...filtered.map((device) {
            return HomeDeviceCard(
              device: device,
              roomName: resolveRoomName(device),
              isDark: isDark,
              isOwner: isAdmin,
              canControl: canControl,
              onToggle: (newVal) => onToggle(device, newVal),
              onEdit: () => onEdit(device),
              onDelete: () => onDelete(device),
            );
          }),
      ],
    );
  }
}
