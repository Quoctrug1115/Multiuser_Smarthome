import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';

/// Hộp thoại thêm hoặc sửa ngôi nhà.
void showHouseDialog({
  required BuildContext context,
  required bool isDark,
  required ApiService api,
  JsonMap? house,
  required void Function(String msg, {bool isError}) onSnack,
  required Future<void> Function() onRefresh,
}) {
  final isEdit = house != null;
  final nameCtrl = TextEditingController(
    text: house?['name']?.toString() ?? '',
  );
  final addrCtrl = TextEditingController(
    text: house?['address']?.toString() ?? '',
  );
  final cyan = AppColors.getPrimary(isDark);

  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.getSurface(isDark),
      title: Text(
        isEdit ? 'Cập nhật ngôi nhà' : 'Thêm ngôi nhà mới',
        style: TextStyle(
          color: AppColors.getTextPrimary(isDark),
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            style: TextStyle(color: AppColors.getTextPrimary(isDark)),
            decoration: const InputDecoration(labelText: 'Tên ngôi nhà'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: addrCtrl,
            style: TextStyle(color: AppColors.getTextPrimary(isDark)),
            decoration: const InputDecoration(labelText: 'Địa chỉ'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Hủy'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: cyan,
            foregroundColor: AppColors.getOnPrimary(isDark),
          ),
          onPressed: () async {
            if (nameCtrl.text.trim().isEmpty) return;
            Navigator.pop(ctx);
            try {
              if (isEdit) {
                await api.updateHouse(
                  house['id'].toString(),
                  name: nameCtrl.text.trim(),
                  address: addrCtrl.text.trim(),
                );
                onSnack('Đã cập nhật ngôi nhà');
              } else {
                await api.createHouse(
                  name: nameCtrl.text.trim(),
                  address: addrCtrl.text.trim(),
                );
                onSnack('Đã thêm ngôi nhà mới');
              }
              await onRefresh();
            } catch (e) {
              onSnack(
                e.toString().replaceFirst('Exception: ', ''),
                isError: true,
              );
            }
          },
          child: Text(isEdit ? 'Lưu' : 'Tạo mới'),
        ),
      ],
    ),
  );
}

/// Hộp thoại thêm hoặc sửa phòng.
void showRoomDialog({
  required BuildContext context,
  required bool isDark,
  required ApiService api,
  required JsonList houses,
  JsonMap? room,
  required void Function(String msg, {bool isError}) onSnack,
  required Future<void> Function() onRefresh,
}) {
  if (houses.isEmpty) {
    onSnack('Vui lòng tạo ít nhất 1 Ngôi nhà trước!', isError: true);
    return;
  }
  final isEdit = room != null;
  final nameCtrl = TextEditingController(text: room?['name']?.toString() ?? '');
  final floorCtrl = TextEditingController(
    text: (room?['floor'] ?? 1).toString(),
  );
  String selectedHouseId = (room?['house_id'] ?? houses.first['id']).toString();
  if (!houses.any((h) => h['id'].toString() == selectedHouseId)) {
    selectedHouseId = houses.first['id'].toString();
  }
  final cyan = AppColors.getPrimary(isDark);

  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDialogState) {
        return AlertDialog(
          backgroundColor: AppColors.getSurface(isDark),
          title: Text(
            isEdit ? 'Cập nhật phòng' : 'Thêm phòng mới',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedHouseId,
                dropdownColor: AppColors.getSurface(isDark),
                style: TextStyle(
                  color: AppColors.getTextPrimary(isDark),
                  fontSize: 14,
                ),
                decoration: const InputDecoration(labelText: 'Thuộc ngôi nhà'),
                items: houses
                    .map(
                      (h) => DropdownMenuItem(
                        value: h['id'].toString(),
                        child: Text((h['name'] ?? '').toString()),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() => selectedHouseId = val);
                  }
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                decoration: const InputDecoration(labelText: 'Tên phòng'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: floorCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                decoration: const InputDecoration(labelText: 'Tầng'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: cyan,
                foregroundColor: AppColors.getOnPrimary(isDark),
              ),
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final floor = int.tryParse(floorCtrl.text.trim()) ?? 1;
                Navigator.pop(ctx);
                try {
                  if (isEdit) {
                    await api.updateRoom(
                      room['id'].toString(),
                      houseId: selectedHouseId,
                      name: nameCtrl.text.trim(),
                      floor: floor,
                    );
                    onSnack('Đã cập nhật phòng');
                  } else {
                    await api.createRoom(
                      houseId: selectedHouseId,
                      name: nameCtrl.text.trim(),
                      floor: floor,
                    );
                    onSnack('Đã thêm phòng mới');
                  }
                  await onRefresh();
                } catch (e) {
                  onSnack(
                    e.toString().replaceFirst('Exception: ', ''),
                    isError: true,
                  );
                }
              },
              child: Text(isEdit ? 'Lưu' : 'Tạo mới'),
            ),
          ],
        );
      },
    ),
  );
}

/// Hỏi lại trước khi xóa.
Future<void> confirmDelete({
  required BuildContext context,
  required bool isDark,
  required String title,
  required String message,
  required Future<void> Function() onConfirm,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.getSurface(isDark),
      title: Text(
        title,
        style: TextStyle(
          color: AppColors.getTextPrimary(isDark),
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: Text(
        message,
        style: TextStyle(
          color: AppColors.getTextSecondary(isDark),
          fontSize: 14,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Hủy'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.getDanger(isDark),
            foregroundColor: AppColors.getOnDanger(isDark),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (ok == true) {
    await onConfirm();
  }
}
