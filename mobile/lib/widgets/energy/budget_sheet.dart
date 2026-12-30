import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/energy_format.dart';
import '../health/health_sheet.dart';

/// Đặt hạn mức tiền điện và giá điện trung bình. Chỉ Chủ nhà và Admin.
class BudgetSheet extends StatefulWidget {
  final JsonMap budget;

  const BudgetSheet({super.key, required this.budget});

  @override
  State<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<BudgetSheet> {
  late final _limit = TextEditingController(
    text: amountInput(widget.budget['monthly_limit'] as num?),
  );
  late final _price = TextEditingController(
    text: amountInput(widget.budget['unit_price'] as num),
  );

  @override
  void dispose() {
    _limit.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final price = parseAmount(_price.text);
    if (price == null) throw const FormatException('Vui lòng nhập giá điện');
    await ApiService().setEnergyBudget(
      unitPrice: price,
      monthlyLimit: parseAmount(_limit.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return HealthSheet(
      title: 'Hạn mức tiền điện',
      hint:
          'Giá trung bình: lấy tổng tiền trên hóa đơn chia cho số kWh. App báo '
          'cả nhà khi dùng tới 80% và khi vượt hạn mức, mỗi mức một lần trong '
          'tháng.',
      submitLabel: 'Lưu',
      onSubmit: _save,
      children: [
        HealthField.number(
          label: 'Hạn mức mỗi tháng (đ), có thể để trống',
          controller: _limit,
          example: '500.000',
        ),
        HealthField.number(
          label: 'Giá điện trung bình (đ/kWh)',
          controller: _price,
          example: amountInput(widget.budget['default_unit_price'] as num),
        ),
      ],
    );
  }
}
