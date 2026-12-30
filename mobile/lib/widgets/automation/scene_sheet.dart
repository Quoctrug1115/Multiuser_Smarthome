import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/scene_format.dart';
import '../health/health_sheet.dart';

/// Tạo hoặc sửa một kịch bản một chạm.
class SceneSheet extends StatefulWidget {
  /// null là tạo mới.
  final String? id;
  final String name;
  final Map<String, bool> actions;
  final List<Device> devices;

  const SceneSheet({
    super.key,
    this.id,
    this.name = '',
    this.actions = const {},
    required this.devices,
  });

  @override
  State<SceneSheet> createState() => _SceneSheetState();
}

class _SceneSheetState extends State<SceneSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final Map<String, bool?> _actions = {...widget.actions};
  late final _targets = switchable(widget.devices);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      throw const FormatException('Vui lòng nhập tên kịch bản');
    }
    final actions = {
      for (final d in _targets)
        if (_actions[d.id] != null) d.id: _actions[d.id]!,
    };
    if (actions.isEmpty) {
      throw const FormatException(
        'Hãy chọn Bật hoặc Tắt cho ít nhất một thiết bị',
      );
    }
    await ApiService().saveScene(widget.id, name, actions);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return HealthSheet(
      title: widget.id == null
          ? 'Tạo kịch bản một chạm'
          : 'Sửa kịch bản một chạm',
      hint: _targets.isEmpty
          ? 'Nhà chưa có thiết bị nào bật/tắt được.'
          : 'Chọn việc cần làm với từng thiết bị.',
      submitLabel: 'Lưu kịch bản',
      enabled: _targets.isNotEmpty,
      onSubmit: _save,
      children: [
        HealthField(
          label: 'Tên kịch bản',
          example: 'VD: Đi ngủ',
          controller: _name,
          maxLength: 60,
        ),
        for (final d in _targets) ...[
          Text(
            d.name,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          SegmentedButton<bool?>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: null, label: Text('Giữ nguyên')),
              ButtonSegment(value: true, label: Text('Bật')),
              ButtonSegment(value: false, label: Text('Tắt')),
            ],
            selected: {_actions[d.id]},
            onSelectionChanged: (choice) =>
                setState(() => _actions[d.id] = choice.first),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}
