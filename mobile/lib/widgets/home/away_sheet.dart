import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../health/health_sheet.dart';

/// Chọn đèn, khung giờ và kịch bản cho chế độ vắng nhà. Chỉ Chủ nhà và Admin.
class AwaySheet extends StatefulWidget {
  final JsonMap settings;

  const AwaySheet({super.key, required this.settings});

  @override
  State<AwaySheet> createState() => _AwaySheetState();
}

class _AwaySheetState extends State<AwaySheet> {
  late final _chosen = {
    for (final id in widget.settings['lights'] as List) '$id',
  };
  late String _from = '${widget.settings['lights_from']}';
  late String _to = '${widget.settings['lights_to']}';
  late String? _sceneId = widget.settings['scene_id'] as String?;
  JsonList? _lights;
  JsonList _scenes = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (devices, scenes) = await (
        ApiService().getDevices(),
        ApiService().getScenes(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _lights = [
          for (final d in devices)
            if ('${d['device_type']}'.toLowerCase().contains('light')) d,
        ];
        _scenes = scenes;
        // Đèn hoặc kịch bản đã bị xóa thì bỏ khỏi lựa chọn
        _chosen.retainWhere((id) => _lights!.any((d) => '${d['id']}' == id));
        if (!scenes.any((s) => s['id'] == _sceneId)) _sceneId = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Không tải được danh sách đèn, hãy mở lại.');
      }
    }
  }

  Future<void> _save() => ApiService().saveAwaySettings(
    lights: _chosen.toList(),
    from: _from,
    to: _to,
    sceneId: _sceneId,
  );

  Widget _time(String label, String value, ValueChanged<String> onPick) =>
      Expanded(
        child: OutlinedButton(
          onPressed: () async {
            final time = await pickHealthTime(context, value);
            if (time != null && mounted) setState(() => onPick(time));
          },
          child: Text('$label $value'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    final lights = _lights;
    return HealthSheet(
      title: 'Cài đặt vắng nhà',
      submitLabel: 'Lưu',
      enabled: lights != null,
      onSubmit: _save,
      children: [
        if (_error != null)
          Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark)))
        else if (lights == null)
          Text('Đang tải...', style: muted)
        else ...[
          DropdownButtonFormField<String?>(
            initialValue: _sceneId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Khi bật thì chạy kịch bản',
            ),
            items: [
              const DropdownMenuItem(child: Text('Không chạy')),
              for (final s in _scenes)
                DropdownMenuItem(
                  value: '${s['id']}',
                  child: Text('${s['name']}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _sceneId = id),
          ),
          const SizedBox(height: 16),
          Text('Đèn bật tắt như có người ở', style: muted),
          if (lights.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Nhà chưa có đèn nào.'),
            ),
          for (final d in lights)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: _chosen.contains('${d['id']}'),
              onChanged: (on) => setState(
                () => on == true
                    ? _chosen.add('${d['id']}')
                    : _chosen.remove('${d['id']}'),
              ),
              title: Text(
                [d['name'], ?d['room_name']].join(', '),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          if (_chosen.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                _time('Bật từ', _from, (t) => _from = t),
                const SizedBox(width: 8),
                _time('Tắt lúc', _to, (t) => _to = t),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Giờ bật tắt đèn mỗi ngày lệch đi một chút. App bắt đầu canh sau '
            '5 phút để kịp ra khỏi nhà, và báo mỗi cảm biến tối đa 15 phút '
            'một lần.',
            style: muted,
          ),
          const SizedBox(height: 6),
          Text(
            'Theo dõi người thân bằng cảm biến vẫn chạy khi vắng nhà. Đây là '
            'lớp báo thêm, không thay cho hệ thống chống trộm.',
            style: muted,
          ),
        ],
      ],
    );
  }
}
