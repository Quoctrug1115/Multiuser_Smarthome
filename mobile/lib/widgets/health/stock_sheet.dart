import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Nhập số viên đang có, hoặc cộng thêm khi mới mua.
class StockSheet extends StatefulWidget {
  final JsonMap medication;

  const StockSheet({super.key, required this.medication});

  @override
  State<StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends State<StockSheet> {
  late final _stock = widget.medication['stock'] as num?;
  late bool _adding = _stock != null;
  final _amount = TextEditingController();
  late final _perDose = TextEditingController(
    text: formatPills(widget.medication['per_dose'] as num),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _perDose.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseHealthNumber(_amount.text);
    final perDose = parseHealthNumber(_perDose.text);
    if (amount == null || perDose == null) {
      throw const FormatException('Vui lòng nhập số viên');
    }
    await ApiService().setMedicationStock(
      widget.medication['id'].toString(),
      adding: _adding,
      amount: amount,
      perDose: perDose,
    );
  }

  Future<void> _stop() async {
    try {
      await ApiService().setMedicationStock(
        widget.medication['id'].toString(),
        adding: false,
        amount: null,
        perDose: (widget.medication['per_dose'] as num).toDouble(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final stock = _stock;
    return HealthSheet(
      title: 'Số thuốc ${widget.medication['name']}',
      hint:
          '${stock == null ? '' : 'Đang còn ${formatPills(stock)} viên. '}'
          'Mỗi lần bấm "Đã uống", app trừ số viên của một lần. Quên bấm thì số '
          'này sẽ lệch, hãy đếm lại khi cần. Còn đủ dưới 5 ngày, app sẽ báo.',
      submitLabel: 'Lưu số viên',
      onSubmit: _save,
      children: [
        if (stock != null) ...[
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('Mới mua thêm')),
              ButtonSegment(value: false, label: Text('Đếm lại')),
            ],
            selected: {_adding},
            onSelectionChanged: (s) => setState(() => _adding = s.first),
          ),
          const SizedBox(height: 16),
        ],
        HealthField.number(
          label: _adding ? 'Số viên mới mua' : 'Số viên đang có',
          controller: _amount,
          example: '30',
        ),
        HealthField.number(
          label: 'Số viên mỗi lần uống',
          controller: _perDose,
          example: '1',
        ),
        if (stock != null)
          TextButton(
            onPressed: _stop,
            child: const Text('Thôi theo dõi số viên'),
          ),
        if (_error != null) Text(_error!),
      ],
    );
  }
}
