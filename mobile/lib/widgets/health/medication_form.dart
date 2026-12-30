import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Thêm hoặc sửa một loại thuốc.
class MedicationForm extends StatefulWidget {
  final String profileId;
  final JsonMap? medication;

  const MedicationForm({super.key, required this.profileId, this.medication});

  @override
  State<MedicationForm> createState() => _MedicationFormState();
}

class _MedicationFormState extends State<MedicationForm> {
  static const _maxTimes = 8;

  final _api = ApiService();
  late final _name = _text('name');
  late final _dose = _text('dose');
  late final _note = _text('note');
  late final List<String> _times = [
    ...?(widget.medication?['times'] as List?)?.cast<String>(),
  ];
  late int _days = widget.medication?['days'] as int? ?? 127;
  late String? _lightId = widget.medication?['light_device_id']?.toString();
  late bool _isActive = widget.medication?['is_active'] as bool? ?? true;
  JsonList _lights = [];

  TextEditingController _text(String key) =>
      TextEditingController(text: widget.medication?[key]?.toString());

  @override
  void initState() {
    super.initState();
    _loadLights();
  }

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadLights() async {
    try {
      final devices = await _api.getDevices();
      if (!mounted) return;
      setState(() {
        _lights = devices
            .where((d) => '${d['device_type']}'.toLowerCase().contains('light'))
            .toList();
      });
    } catch (_) {
      // Không tải được đèn thì vẫn lưu thuốc được, giữ nguyên đèn đã chọn
    }
  }

  Future<void> _pickTime([int? index]) async {
    final current = index == null ? '07:00' : _times[index];
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(current.substring(0, 2)),
        minute: int.parse(current.substring(3, 5)),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final time =
        '${'${picked.hour}'.padLeft(2, '0')}:'
        '${'${picked.minute}'.padLeft(2, '0')}';
    setState(() {
      if (index != null) _times.removeAt(index);
      if (!_times.contains(time)) _times.add(time);
      _times.sort();
    });
  }

  Future<void> _save() => _api.saveMedication(widget.profileId, {
    'name': _name.text,
    'dose': _dose.text,
    'note': _note.text,
    'times': _times,
    'days': _days,
    'light_device_id': _lightId,
    'is_active': _isActive,
  }, id: widget.medication?['id']?.toString());

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final label = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    return HealthSheet(
      title: widget.medication == null
          ? 'Thêm thuốc'
          : 'Sửa ${widget.medication!['name']}',
      submitLabel: 'Lưu thuốc',
      onSubmit: _save,
      children: [
        HealthField(label: 'Tên thuốc', controller: _name, maxLength: 100),
        HealthField(
          label: 'Liều dùng mỗi lần',
          controller: _dose,
          example: '1 viên',
          maxLength: 100,
        ),
        Text('Giờ uống', style: label),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (i, time) in _times.indexed)
              InputChip(
                label: Text(time),
                onPressed: () => _pickTime(i),
                deleteButtonTooltipMessage: 'Bỏ giờ $time',
                onDeleted: () => setState(() => _times.removeAt(i)),
              ),
            if (_times.length < _maxTimes)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Thêm giờ'),
                onPressed: _pickTime,
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Ngày trong tuần', style: label),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final (i, day) in weekdayLabels.indexed)
              FilterChip(
                label: Text(day),
                showCheckmark: false,
                selected: _days & (1 << i) != 0,
                onSelected: (_) => setState(() => _days ^= 1 << i),
              ),
          ],
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String?>(
          // Danh sách đèn tải xong sau khi biểu mẫu đã mở
          key: ValueKey(_lights.length),
          initialValue: _lights.any((d) => d['id'] == _lightId)
              ? _lightId
              : null,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Bật đèn để nhắc (không bắt buộc)',
          ),
          items: [
            const DropdownMenuItem(child: Text('Không dùng đèn')),
            for (final d in _lights)
              DropdownMenuItem(
                value: d['id'].toString(),
                child: Text(
                  [d['name'], ?d['room_name']].join(', '),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) => _lightId = id,
        ),
        const SizedBox(height: 14),
        HealthField(
          label: 'Ghi chú',
          controller: _note,
          example: 'Uống sau ăn',
          maxLength: 300,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
          title: const Text('Đang dùng', style: TextStyle(fontSize: 14)),
          subtitle: const Text(
            'Tắt để tạm ngừng nhắc',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}
