import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Bật và cài đặt theo dõi bằng cảm biến trong nhà.
class CareSheet extends StatefulWidget {
  final String profileId;

  /// Kết quả của [HealthApi.getCare].
  final JsonMap care;

  const CareSheet({super.key, required this.profileId, required this.care});

  @override
  State<CareSheet> createState() => _CareSheetState();
}

class _CareSheetState extends State<CareSheet> {
  late final List<Map> _chips = (widget.care['chips'] as List).cast<Map>();
  late final Map _saved = widget.care['settings'] as Map? ?? const {};

  late String? _chipId =
      _saved['chip_id']?.toString() ??
      _chips.firstOrNull?['chip_id'].toString();
  late bool _motion = _saved['motion_enabled'] as bool? ?? true;
  late bool _climate = _saved['climate_enabled'] as bool? ?? true;
  late String _from = _saved['active_from']?.toString() ?? '07:00';
  late String _to = _saved['active_to']?.toString() ?? '21:00';
  late final _hours = _number('motion_hours', 4);
  late final _temperature = _number('max_temperature', 35);
  late final _humidity = _number('max_humidity', 80);

  TextEditingController _number(String key, num fallback) =>
      TextEditingController(
        text: formatHealthNumber(_saved[key] as num? ?? fallback),
      );

  @override
  void dispose() {
    _hours.dispose();
    _temperature.dispose();
    _humidity.dispose();
    super.dispose();
  }

  double _read(TextEditingController field, String label) =>
      parseHealthNumber(field.text) ??
      (throw FormatException('Vui lòng nhập $label'));

  Future<void> _save() => ApiService().saveCare(widget.profileId, {
    'chip_id': _chipId,
    'motion_enabled': _motion,
    'motion_hours': _read(_hours, 'số giờ'),
    'active_from': _from,
    'active_to': _to,
    'climate_enabled': _climate,
    'max_temperature': _read(_temperature, 'nhiệt độ'),
    'max_humidity': _read(_humidity, 'độ ẩm'),
  });

  Widget _timeButton(String label, String value, ValueChanged<String> onPick) =>
      OutlinedButton(
        onPressed: () async {
          final time = await pickHealthTime(context, value);
          if (time != null && mounted) setState(() => onPick(time));
        },
        child: Text('$label $value'),
      );

  @override
  Widget build(BuildContext context) {
    // Cảm biến đã chọn có thể đã bị gỡ khỏi nhà
    final isMissing =
        _chipId != null && !_chips.any((c) => c['chip_id'] == _chipId);
    return HealthSheet(
      title: 'Theo dõi bằng cảm biến trong nhà',
      hint:
          'Hợp với người ở một mình hoặc phòng riêng, vì cảm biến chỉ biết có '
          'người, không biết là ai. Đây là tính năng nhắc nhở, không thay cho '
          'việc gọi hỏi thăm hay gọi 115.',
      submitLabel: 'Lưu cài đặt',
      enabled: _chipId != null,
      onSubmit: _save,
      children: [
        if (_chipId == null)
          const Text(
            'Nhà chưa có cảm biến nào. Hãy thêm thiết bị ở mục Quản lý trước.',
          )
        else ...[
          DropdownButtonFormField<String>(
            initialValue: _chipId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Cảm biến'),
            items: [
              if (isMissing)
                DropdownMenuItem(
                  value: _chipId,
                  child: Text('$_chipId (không còn trong nhà)'),
                ),
              for (final c in _chips)
                DropdownMenuItem(
                  value: c['chip_id'].toString(),
                  child: Text(
                    '${c['rooms']}'.isEmpty
                        ? '${c['chip_id']}'
                        : '${c['rooms']} (${c['chip_id']})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _chipId = id),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _motion,
            onChanged: (v) => setState(() => _motion = v),
            title: const Text(
              'Báo khi lâu không thấy chuyển động',
              style: TextStyle(fontSize: 14),
            ),
          ),
          if (_motion) ...[
            const SizedBox(height: 8),
            HealthField.number(label: 'Sau số giờ', controller: _hours),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _timeButton('Từ', _from, (t) => _from = t),
                _timeButton('Đến', _to, (t) => _to = t),
              ],
            ),
            const SizedBox(height: 8),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _climate,
            onChanged: (v) => setState(() => _climate = v),
            title: const Text(
              'Báo khi phòng quá nóng hoặc quá ẩm liên tục 10 phút',
              style: TextStyle(fontSize: 14),
            ),
          ),
          if (_climate) ...[
            const SizedBox(height: 8),
            HealthField.number(
              label: 'Nhiệt độ từ (°C)',
              controller: _temperature,
            ),
            HealthField.number(label: 'Độ ẩm từ (%)', controller: _humidity),
          ],
        ],
      ],
    );
  }
}
