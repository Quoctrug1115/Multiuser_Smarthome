import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Đặt mức nhắc nhở và mức khẩn cho từng chỉ số.
class ThresholdsSheet extends StatefulWidget {
  final JsonMap profile;
  final HealthKind initialKind;

  const ThresholdsSheet({
    super.key,
    required this.profile,
    required this.initialKind,
  });

  @override
  State<ThresholdsSheet> createState() => _ThresholdsSheetState();
}

class _ThresholdsSheetState extends State<ThresholdsSheet> {
  static const _labels = {
    'notice_low': 'Nhắc khi dưới',
    'urgent_low': 'Khẩn khi dưới',
    'notice_high': 'Nhắc khi từ',
    'urgent_high': 'Khẩn khi từ',
    'notice_high2': 'Số dưới: nhắc khi từ',
    'urgent_high2': 'Số dưới: khẩn khi từ',
  };

  final _api = ApiService();
  late final String _id = widget.profile['id'].toString();
  late HealthKind _kind = widget.initialKind;
  JsonList? _thresholds;
  String? _loadError;
  bool _useDefault = false;
  final _fields = {
    for (final key in _labels.keys) key: TextEditingController(),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await _api.getHealthThresholds(_id);
      if (!mounted) return;
      setState(() {
        _thresholds = list;
        _show();
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = healthErrorText(e));
    }
  }

  JsonMap? get _current =>
      _thresholds?.where((t) => t['kind'] == _kind.key).firstOrNull;

  void _show() {
    final limits = _current?['limits'];
    _fields.forEach((key, controller) {
      final value = limits is Map ? limits[key] : null;
      controller.text = value is num ? formatHealthNumber(value) : '';
    });
    _useDefault = false;
  }

  Iterable<String> get _visible =>
      _labels.keys.where((key) => _kind.isPressure || !key.endsWith('2'));

  Future<void> _save() async {
    await _api.saveHealthThreshold(
      _id,
      _kind.key,
      _useDefault
          ? null
          : {
              for (final key in _visible)
                key: parseHealthNumber(_fields[key]!.text),
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isCustom = _current?['is_custom'] == true;
    return HealthSheet(
      title: 'Ngưỡng nhắc nhở của ${widget.profile['full_name']}',
      hint:
          'Ngưỡng có sẵn chỉ là mốc chung cho người lớn. Người có bệnh nền, '
          'người đang dùng thuốc và trẻ em nên đặt theo lời dặn của bác sĩ. '
          'Để trống tất cả là không nhắc chỉ số này.',
      submitLabel: 'Lưu ngưỡng',
      enabled: _thresholds != null,
      onSubmit: _save,
      children: [
        HealthKindField(
          value: _kind,
          onChanged: (k) => setState(() {
            _kind = k;
            _show();
          }),
        ),
        if (_loadError != null)
          Text(
            _loadError!,
            style: TextStyle(color: AppColors.getDanger(isDark)),
          ),
        if (isCustom)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _useDefault,
            onChanged: (v) => setState(() => _useDefault = v ?? false),
            title: const Text(
              'Bỏ ngưỡng riêng, dùng lại mặc định',
              style: TextStyle(fontSize: 14),
            ),
          ),
        if (!_useDefault)
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 12,
              children: [
                for (final key in _visible)
                  SizedBox(
                    width: (box.maxWidth - 12) / 2,
                    child: HealthField.number(
                      label: _labels[key]!,
                      controller: _fields[key]!,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
