import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';

bool isDeviceOn(JsonMap d) {
  final v = d['is_on'] ?? d['isOn'] ?? d['power'] ?? d['state'];
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = (v ?? '').toString().trim().toLowerCase();
  return s == 'true' || s == '1' || s == 'on' || s == 'bật' || s == 'active';
}

/// Bảng chi tiết phòng: thiết bị, điện năng ước tính và kịch bản liên quan.
void showRoomDetailSheet({
  required BuildContext context,
  required bool isDark,
  required bool isAdmin,
  required ApiService api,
  required JsonMap room,
  // Hàm thay vì danh sách, để bảng đang mở luôn thấy trạng thái mới nhất
  required JsonList Function() devices,
  required String Function(String houseId) resolveHouseName,
  required Future<void> Function(JsonMap device) onToggle,
  required VoidCallback onEdit,
  required VoidCallback onManageDevices,
}) {
  final roomId = (room['id'] ?? '').toString();
  final name = (room['name'] ?? 'Phòng').toString();
  final floor = room['floor'] ?? 1;
  final houseId = (room['house_id'] ?? '').toString();
  final houseName = (room['house_name'] ?? resolveHouseName(houseId))
      .toString();
  final cyan = AppColors.getPrimary(isDark);
  final green = AppColors.getPrimary(isDark);
  final amber = AppColors.getTextSecondary(isDark);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.getSurface(isDark),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (context, setSheetState) {
        final liveRoomDevices = devices()
            .where((d) => (d['room_id'] ?? '').toString() == roomId)
            .toList();
        final activeCount = liveRoomDevices.where((d) => isDeviceOn(d)).length;
        final liveWatt = liveRoomDevices
            .where((d) => isDeviceOn(d))
            .fold<int>(0, (sum, d) => sum + _estimatedDeviceWatt(d));
        final estKwhPerDay = liveRoomDevices.fold<double>(0.0, (sum, d) {
          final base = isDeviceOn(d)
              ? _estimatedDeviceWatt(d).toDouble()
              : _estimatedDeviceWatt(d) * 0.15;
          return sum + (base * 24.0) / 1000.0;
        });

        return FutureBuilder<JsonList>(
          future: api.getAutomations().catchError((_) => <JsonMap>[]),
          builder: (context, snap) {
            final rules = snap.data ?? const <JsonMap>[];
            final roomLower = name.trim().toLowerCase();
            final relatedRules = rules.where((r) {
              final text = [
                r['name'] ?? '',
                r['condition_text'] ?? '',
                r['action_text'] ?? '',
                r['action'] ?? '',
              ].join(' ').toLowerCase();
              return (roomLower.isNotEmpty && text.contains(roomLower)) ||
                  liveRoomDevices.any((d) {
                    final dn = (d['name'] ?? '')
                        .toString()
                        .trim()
                        .toLowerCase();
                    return dn.isNotEmpty && text.contains(dn);
                  });
            }).toList();

            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.getPrimaryTint(
                            isDark,
                            0.16,
                          ),
                          child: Icon(Icons.meeting_room, color: green),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$name • Tầng $floor',
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(isDark),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                houseName.isNotEmpty
                                    ? 'Ngôi nhà: $houseName'
                                    : 'Ngôi nhà: Nhà chính',
                                style: TextStyle(
                                  color: AppColors.getTextSecondary(isDark),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(
                            Icons.close,
                            color: AppColors.getTextSecondary(isDark),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _buildStatChip(
                            isDark,
                            'Thiết bị',
                            '${liveRoomDevices.length} ($activeCount bật)',
                            cyan,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildStatChip(
                            isDark,
                            'Điện năng ~',
                            '~${liveWatt}W • ${estKwhPerDay.toStringAsFixed(2)} kWh/ng',
                            amber,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Thiết bị trong phòng (${liveRoomDevices.length})',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (liveRoomDevices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Chưa có thiết bị nào trong phòng này.',
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 13,
                          ),
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: liveRoomDevices.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final dev = liveRoomDevices[idx];
                          final isOn = isDeviceOn(dev);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.getBackground(isDark),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppColors.getBorder(isDark),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (dev['name'] ?? 'Thiết bị').toString(),
                                        style: TextStyle(
                                          color: AppColors.getTextPrimary(
                                            isDark,
                                          ),
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '~${_estimatedDeviceWatt(dev)}W • ${(dev['mqtt_topic'] ?? '').toString()}',
                                        style: TextStyle(
                                          color: AppColors.getTextSecondary(
                                            isDark,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: isOn,
                                  onChanged: (_) async {
                                    await onToggle(dev);
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 14),
                    Text(
                      'Kịch bản tự động hóa liên quan (${relatedRules.length})',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (relatedRules.isEmpty)
                      Text(
                        'Chưa có kịch bản tự động hóa nào gắn với phòng hoặc thiết bị này.',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(isDark),
                          fontSize: 13,
                        ),
                      )
                    else
                      ...relatedRules.map((rule) {
                        final rName = (rule['name'] ?? 'Kịch bản').toString();
                        final cond = (rule['condition_text'] ?? '').toString();
                        final act =
                            (rule['action_text'] ?? rule['action'] ?? '')
                                .toString();
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.getBackground(isDark),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: AppColors.getBorder(isDark),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rName,
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(isDark),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              if (cond.isNotEmpty || act.isNotEmpty)
                                Text(
                                  'IF $cond → $act',
                                  style: TextStyle(
                                    color: AppColors.getTextSecondary(isDark),
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        );
                      }),
                    if (isAdmin) ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                onEdit();
                              },
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Sửa phòng'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: cyan,
                                foregroundColor: AppColors.getOnPrimary(isDark),
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                onManageDevices();
                              },
                              icon: const Icon(Icons.devices, size: 16),
                              label: const Text('Quản lý TB'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

Widget _buildStatChip(bool isDark, String label, String value, Color accent) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.getBackground(isDark),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.getBorder(isDark)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.getTextSecondary(isDark),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: accent,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}

int _estimatedDeviceWatt(JsonMap d) {
  final t = (d['device_type'] ?? d['type'] ?? '').toString().toLowerCase();
  if (t.contains('ac') || t.contains('air') || t.contains('heater'))
    return 1200;
  if (t.contains('fan')) return 45;
  if (t.contains('light')) return 15;
  if (t.contains('sensor')) return 2;
  return 25;
}
