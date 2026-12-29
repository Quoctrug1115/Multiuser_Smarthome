import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import 'device_card.dart';
import 'home_pill.dart';

/// Ô tìm kiếm và bộ lọc loại thiết bị.
class DeviceFilterBar extends StatelessWidget {
  final bool isDark;
  final Color cyan;
  final TextEditingController searchController;
  final String selectedType;
  final VoidCallback onSearchChanged;
  final void Function(String type) onSelectType;

  const DeviceFilterBar({
    super.key,
    required this.isDark,
    required this.cyan,
    required this.searchController,
    required this.selectedType,
    required this.onSearchChanged,
    required this.onSelectType,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: searchController,
          onChanged: (_) => onSearchChanged(),
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 14,
          ),
          decoration: InputDecoration(
            hintText: 'Tìm thiết bị hoặc MQTT topic...',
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
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['TẤT CẢ', 'LIGHT', 'SWITCH', 'FAN', 'AC', 'SENSOR']
                .map(
                  (t) => HomePill(
                    label: HomeDeviceCard.labelForType(t),
                    selected: selectedType == t,
                    color: cyan,
                    isDark: isDark,
                    onTap: () => onSelectType(t),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}
