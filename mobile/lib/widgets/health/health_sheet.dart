import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';

/// Mở một biểu mẫu từ dưới lên. Trả về true khi đã lưu.
Future<bool> showHealthSheet(BuildContext context, Widget sheet) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.getSurface(isDark),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => sheet,
  );
  return saved ?? false;
}

/// Hỏi lại trước khi xóa. Trả về true khi người dùng đồng ý.
Future<bool> confirmHealthDelete(
  BuildContext context,
  String title,
  String body,
) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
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
  return agreed ?? false;
}

/// Chọn giờ dạng 24 giờ, nhận và trả về "HH:MM".
Future<String?> pickHealthTime(BuildContext context, String current) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(
      hour: int.parse(current.substring(0, 2)) % 24,
      minute: int.parse(current.substring(3, 5)),
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (picked == null) return null;
  final hour = '${picked.hour}'.padLeft(2, '0');
  return '$hour:${'${picked.minute}'.padLeft(2, '0')}';
}

/// Chọn một ngày từ hôm nay trở đi, tối đa 5 năm.
Future<DateTime?> pickFutureDay(
  BuildContext context,
  DateTime? current,
  String title,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return showDatePicker(
    context: context,
    initialDate: current == null || current.isBefore(today) ? today : current,
    firstDate: today,
    lastDate: DateTime(now.year + 5, now.month, now.day),
    helpText: title,
  );
}

/// Khung chung của các biểu mẫu sức khỏe: tiêu đề, báo lỗi, nút Đóng và Lưu.
class HealthSheet extends StatefulWidget {
  final String title;
  final String? hint;
  final String submitLabel;
  final String savingLabel;

  /// Lưu lên máy chủ. Ném lỗi thì lỗi hiện ngay trên biểu mẫu.
  final Future<void> Function() onSubmit;
  final bool enabled;
  final List<Widget> children;

  const HealthSheet({
    super.key,
    required this.title,
    this.hint,
    required this.submitLabel,
    this.savingLabel = 'Đang lưu...',
    required this.onSubmit,
    this.enabled = true,
    required this.children,
  });

  @override
  State<HealthSheet> createState() => _HealthSheetState();
}

class _HealthSheetState extends State<HealthSheet> {
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = healthErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (widget.hint != null) ...[
              const SizedBox(height: 4),
              Text(
                widget.hint!,
                style: TextStyle(
                  color: AppColors.getTextSecondary(isDark),
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 16),
            ...widget.children,
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: AppColors.getDanger(isDark),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Đóng'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _saving || !widget.enabled ? null : _submit,
                    child: Text(
                      _saving ? widget.savingLabel : widget.submitLabel,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ô nhập một dòng, có khoảng cách bên dưới.
class HealthField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? example;
  final TextInputType? keyboard;
  final int maxLines;
  final int? maxLength;

  const HealthField({
    super.key,
    required this.label,
    required this.controller,
    this.example,
    this.keyboard,
    this.maxLines = 1,
    this.maxLength,
  });

  const HealthField.number({
    super.key,
    required this.label,
    required this.controller,
    this.example,
  }) : keyboard = const TextInputType.numberWithOptions(decimal: true),
       maxLines = 1,
       maxLength = null;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
        maxLength: maxLength,
        decoration: InputDecoration(
          labelText: label,
          hintText: example,
          counterText: '',
        ),
      ),
    );
  }
}

/// Ô chọn chỉ số, dùng chung cho nhập số đo và đặt ngưỡng.
class HealthKindField extends StatelessWidget {
  final HealthKind value;
  final ValueChanged<HealthKind> onChanged;

  /// Bỏ các chỉ số chỉ đo được bằng cảm biến.
  final bool manualOnly;

  const HealthKindField({
    super.key,
    required this.value,
    required this.onChanged,
    this.manualOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DropdownButtonFormField<HealthKind>(
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Chỉ số'),
        items: [
          for (final k in HealthKind.all)
            if (!manualOnly || !k.sensorOnly)
              DropdownMenuItem(value: k, child: Text('${k.label} (${k.unit})')),
        ],
        onChanged: (k) => k == null ? null : onChanged(k),
      ),
    );
  }
}
