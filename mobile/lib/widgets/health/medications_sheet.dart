import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';
import 'medication_form.dart';
import 'stock_sheet.dart';

/// Danh sách thuốc của một người.
class MedicationsSheet extends StatefulWidget {
  final JsonMap profile;

  const MedicationsSheet({super.key, required this.profile});

  @override
  State<MedicationsSheet> createState() => _MedicationsSheetState();
}

class _MedicationsSheetState extends State<MedicationsSheet> {
  final _api = ApiService();
  JsonList? _medications;
  String? _error;

  late final String _id = widget.profile['id'].toString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _api.getMedications(_id);
      if (!mounted) return;
      setState(() {
        _medications = list;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _edit([JsonMap? medication]) async {
    final saved = await showHealthSheet(
      context,
      MedicationForm(profileId: _id, medication: medication),
    );
    if (saved) await _load();
  }

  Future<void> _count(JsonMap m) async {
    final saved = await showHealthSheet(context, StockSheet(medication: m));
    if (saved) await _load();
  }

  Future<void> _delete(JsonMap m) async {
    final agreed = await confirmHealthDelete(
      context,
      'Xóa ${m['name']}?',
      'Lịch sử uống thuốc này cũng sẽ mất. Nếu chỉ tạm ngừng, hãy bấm sửa rồi '
          'tắt "Đang dùng".',
    );
    if (!agreed) return;
    try {
      await _api.deleteMedication(m['id'].toString());
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canEdit = widget.profile['access'] != 'view';
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 13,
    );
    final list = _medications;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Thuốc của ${widget.profile['full_name']}',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Ứng dụng chỉ nhắc theo lịch bạn nhập. Thuốc và liều dùng phải '
            'theo chỉ định của bác sĩ.',
            style: muted,
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark)))
          else if (list == null)
            Text('Đang tải...', style: muted)
          else if (list.isEmpty)
            Text('Chưa có thuốc nào.', style: muted),
          for (final m in list ?? const <JsonMap>[]) ...[
            const Divider(height: 1),
            _row(m, isDark, canEdit, muted),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Đóng'),
                ),
              ),
              if (canEdit) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _edit,
                    child: const Text('Thêm thuốc'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(JsonMap m, bool isDark, bool canEdit, TextStyle muted) {
    final facts = [
      ?m['dose'],
      (m['times'] as List).join(', '),
      formatWeekdays(m['days'] as int),
      if (m['is_active'] != true) 'đã ngừng',
    ].join(' · ');
    final stock = medicationStockText(m);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m['name'].toString(),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(facts, style: muted),
                if (m['note'] != null) Text(m['note'].toString(), style: muted),
                if (stock != null)
                  Text(
                    stock,
                    style: m['is_low'] == true
                        ? muted.copyWith(
                            color: AppColors.getDanger(isDark),
                            fontWeight: FontWeight.w600,
                          )
                        : muted,
                  ),
                if (canEdit && m['is_active'] == true) ...[
                  const SizedBox(height: 6),
                  OutlinedButton(
                    onPressed: () => _count(m),
                    child: Text(
                      stock == null ? 'Theo dõi số thuốc' : 'Cập nhật số thuốc',
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (canEdit) ...[
            IconButton(
              tooltip: 'Sửa ${m['name']}',
              icon: Icon(
                Icons.edit_outlined,
                size: 20,
                color: AppColors.getPrimary(isDark),
              ),
              onPressed: () => _edit(m),
            ),
            IconButton(
              tooltip: 'Xóa ${m['name']}',
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: AppColors.getDanger(isDark),
              ),
              onPressed: () => _delete(m),
            ),
          ],
        ],
      ),
    );
  }
}
