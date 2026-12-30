import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Thêm lịch tái khám, hoặc sửa và xóa [appointment] có sẵn.
class AppointmentSheet extends StatefulWidget {
  final JsonMap profile;
  final JsonMap? appointment;

  const AppointmentSheet({super.key, required this.profile, this.appointment});

  @override
  State<AppointmentSheet> createState() => _AppointmentSheetState();
}

class _AppointmentSheetState extends State<AppointmentSheet> {
  late final _old = widget.appointment;
  late final _place = TextEditingController(text: _old?['place']?.toString());
  late final _note = TextEditingController(text: _old?['note']?.toString());
  late DateTime? _day = DateTime.tryParse('${_old?['due_on']}');
  late String? _time = _old?['due_time']?.toString();

  @override
  void dispose() {
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final day = await pickFutureDay(context, _day, 'Ngày tái khám');
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _pickTime() async {
    final time = await pickHealthTime(context, _time ?? '08:00');
    if (time != null && mounted) setState(() => _time = time);
  }

  Future<void> _save() async {
    final day = _day;
    if (day == null) {
      throw const FormatException('Vui lòng chọn ngày tái khám');
    }
    await ApiService().saveAppointment(widget.profile['id'].toString(), {
      'due_on': isoDay(day),
      'due_time': _time,
      'place': _place.text,
      'note': _note.text,
      'done': _old?['done'] ?? false,
    }, id: _old?['id']?.toString());
  }

  Future<void> _delete() async {
    final agreed = await confirmHealthDelete(
      context,
      'Xóa lịch tái khám này?',
      'App sẽ không nhắc lịch này nữa.',
    );
    if (!agreed) return;
    try {
      await ApiService().deleteAppointment(_old!['id'].toString());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(healthErrorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final day = _day;
    return HealthSheet(
      title: _old == null
          ? 'Thêm lịch tái khám cho ${widget.profile['full_name']}'
          : 'Sửa lịch tái khám',
      hint: 'App nhắc trước một ngày.',
      submitLabel: 'Lưu lịch hẹn',
      onSubmit: _save,
      children: [
        OutlinedButton.icon(
          onPressed: _pickDay,
          icon: const Icon(Icons.event, size: 18),
          label: Text(
            day == null
                ? 'Chọn ngày tái khám'
                : 'Ngày tái khám: ${formatHealthDate(day)}',
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(
                  _time == null
                      ? 'Chọn giờ (không bắt buộc)'
                      : 'Giờ hẹn: $_time',
                ),
              ),
            ),
            if (_time != null)
              IconButton(
                tooltip: 'Bỏ giờ hẹn',
                onPressed: () => setState(() => _time = null),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        const SizedBox(height: 16),
        HealthField(label: 'Nơi khám', controller: _place, maxLength: 200),
        HealthField(
          label: 'Ghi chú (không bắt buộc)',
          controller: _note,
          example: 'Nhịn ăn sáng, mang kết quả cũ',
          maxLength: 300,
        ),
        if (_old != null)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.getDanger(isDark),
            ),
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Xóa lịch hẹn'),
          ),
      ],
    );
  }
}
