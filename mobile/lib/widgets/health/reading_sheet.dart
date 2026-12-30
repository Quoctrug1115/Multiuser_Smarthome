import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Nhập một số đo bằng tay.
class ReadingSheet extends StatefulWidget {
  final JsonMap profile;
  final HealthKind initialKind;
  final ValueChanged<HealthKind> onSaved;

  const ReadingSheet({
    super.key,
    required this.profile,
    required this.initialKind,
    required this.onSaved,
  });

  @override
  State<ReadingSheet> createState() => _ReadingSheetState();
}

class _ReadingSheetState extends State<ReadingSheet> {
  late HealthKind _kind = widget.initialKind.sensorOnly
      ? HealthKind.all.first
      : widget.initialKind;
  final _value = TextEditingController();
  final _value2 = TextEditingController();
  final _note = TextEditingController();

  /// null là đo ngay bây giờ, giờ do máy chủ ghi.
  DateTime? _measuredAt;

  @override
  void dispose() {
    _value.dispose();
    _value2.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final current = _measuredAt ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      helpText: 'Ngày đo',
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      helpText: 'Giờ đo',
    );
    if (time == null || !mounted) return;
    setState(() {
      _measuredAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    final value = parseHealthNumber(_value.text);
    final low = _kind.isPressure ? parseHealthNumber(_value2.text) : null;
    if (value == null || (_kind.isPressure && low == null)) {
      throw const FormatException('Vui lòng nhập số đo');
    }
    await ApiService().addHealthReading(widget.profile['id'].toString(), {
      'kind': _kind.key,
      'value': value,
      'value2': low,
      'note': _note.text,
      'measured_at': _measuredAt?.toUtc().toIso8601String(),
    });
    widget.onSaved(_kind);
  }

  @override
  Widget build(BuildContext context) {
    final at = _measuredAt;
    return HealthSheet(
      title: 'Nhập số đo cho ${widget.profile['full_name']}',
      submitLabel: 'Lưu số đo',
      onSubmit: _save,
      children: [
        HealthKindField(
          value: _kind,
          manualOnly: true,
          onChanged: (k) => setState(() {
            _kind = k;
            _value.clear();
            _value2.clear();
          }),
        ),
        HealthField.number(
          label: _kind.isPressure
              ? 'Số trên, tâm thu (mmHg)'
              : '${_kind.label} (${_kind.unit})',
          controller: _value,
          example: _kind.example,
        ),
        if (_kind.isPressure)
          HealthField.number(
            label: 'Số dưới, tâm trương (mmHg)',
            controller: _value2,
            example: '80',
          ),
        HealthField(
          label: 'Ghi chú (không bắt buộc)',
          controller: _note,
          example: 'Sau khi ăn, vừa vận động...',
          maxLength: 300,
        ),
        OutlinedButton.icon(
          onPressed: _pickTime,
          icon: const Icon(Icons.schedule, size: 18),
          label: Text(
            at == null
                ? 'Đo lúc: bây giờ'
                : 'Đo lúc: ${formatHealthTime(at.toIso8601String())}',
          ),
        ),
      ],
    );
  }
}
