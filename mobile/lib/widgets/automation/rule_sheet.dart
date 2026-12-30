import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../services/api_service.dart';
import '../../utils/condition.dart';
import '../health/health_sheet.dart';
import 'condition_fields.dart';

/// Tạo một luật tự động. Các ô chọn viết sẵn câu IF và THEN, người dùng vẫn sửa
/// tay được.
class RuleSheet extends StatefulWidget {
  final List<Device> devices;

  const RuleSheet({super.key, required this.devices});

  @override
  State<RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<RuleSheet> {
  final _name = TextEditingController();
  final _if = TextEditingController();
  final _then = TextEditingController();
  List<RuleCondition> _conditions = [RuleCondition.of('Nhiệt độ')];
  late String _device = widget.devices.firstOrNull?.name ?? 'Quạt Phòng Khách';
  bool _turnOn = true;

  /// Đổi khi chọn mẫu, để các ô nhập ngưỡng lấy giá trị mới.
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _writeTexts();
  }

  @override
  void dispose() {
    for (final c in [_name, _if, _then]) {
      c.dispose();
    }
    super.dispose();
  }

  void _writeTexts() {
    _if.text = conditionText(_conditions);
    _then.text =
        '${_turnOn ? 'Bật' : 'Tắt'} $_device (${_turnOn ? 'ON' : 'OFF'})';
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _writeTexts();
  });

  void _usePreset(String name, String metric, RegExp kind) => _change(() {
    _version++;
    _name.text = name;
    _conditions = [RuleCondition.of(metric)];
    _turnOn = true;
    for (final d in widget.devices) {
      if (kind.hasMatch('${d.deviceType} ${d.name}')) {
        _device = d.name;
        break;
      }
    }
  });

  Future<void> _save() async {
    final name = _name.text.trim();
    final condition = _if.text.trim();
    if (name.isEmpty || condition.isEmpty) {
      throw const FormatException('Vui lòng nhập tên luật và điều kiện');
    }
    await ApiService().createAutomation(name, condition, _then.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final light = RegExp('light|led|đèn', caseSensitive: false);
    final fan = RegExp('fan|quạt', caseSensitive: false);
    // Hai thiết bị trùng tên thì ô chọn chỉ nhận một mục
    final names = {for (final d in widget.devices) d.name};
    return HealthSheet(
      title: 'Tạo luật tự động',
      hint: 'Mẫu kích hoạt nhanh Wokwi:',
      submitLabel: 'Lưu luật',
      onSubmit: _save,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (label, name, metric, kind) in [
              (
                'Nóng > 30°C → Bật Quạt',
                'Tự động làm mát khi nóng',
                'Nhiệt độ',
                fan,
              ),
              (
                'Tối < 300 lx → Bật Đèn',
                'Bật đèn khi trời tối',
                'Ánh sáng',
                light,
              ),
              (
                'Có chuyển động → Bật Đèn',
                'Cảnh báo chuyển động PIR',
                'Chuyển động',
                light,
              ),
            ])
              OutlinedButton(
                onPressed: () => _usePreset(name, metric, kind),
                child: Text(label),
              ),
          ],
        ),
        const SizedBox(height: 16),
        HealthField(label: 'Tên luật', controller: _name, maxLength: 100),
        ConditionFields(
          key: ValueKey(_version),
          value: _conditions,
          onChanged: (next) => _change(() => _conditions = next),
        ),
        const SizedBox(height: 16),
        if (names.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('device$_version'),
                  initialValue: _device,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Thiết bị thực thi',
                  ),
                  items: [
                    for (final n in names)
                      DropdownMenuItem(
                        value: n,
                        child: Text(n, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (n) => _change(() => _device = n ?? _device),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<bool>(
                  key: ValueKey('action$_version'),
                  initialValue: _turnOn,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Lệnh'),
                  items: const [
                    DropdownMenuItem(value: true, child: Text('Bật')),
                    DropdownMenuItem(value: false, child: Text('Tắt')),
                  ],
                  onChanged: (on) => _change(() => _turnOn = on ?? _turnOn),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        HealthField(
          label: 'Điều kiện kích hoạt (IF)',
          controller: _if,
          maxLines: 2,
          maxLength: 255,
        ),
        HealthField(label: 'Hành động thực thi (THEN)', controller: _then),
      ],
    );
  }
}
