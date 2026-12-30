import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_report_pdf.dart';
import 'health_sheet.dart';

/// Tạo báo cáo PDF để in, gửi hoặc lưu trước khi đi khám.
class ReportSheet extends StatefulWidget {
  final JsonMap profile;

  /// Thay được trong bài kiểm thử; bình thường mở bảng chia sẻ của điện thoại.
  final Future<void> Function(Uint8List bytes, String name) share;

  const ReportSheet({
    super.key,
    required this.profile,
    this.share = _shareFile,
  });

  static Future<void> _shareFile(Uint8List bytes, String name) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
          fileNameOverrides: [name],
        ),
      );

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  static const _ranges = {30: '30 ngày', 90: '90 ngày', 180: '6 tháng'};
  int _days = 30;

  Future<void> _create() async {
    final report = await ApiService().getHealthReport(
      widget.profile['id'].toString(),
      _days,
    );
    final bytes = await buildHealthReportPdf(report);
    // Tên file không có tên người, vì ứng dụng nhận file có thể hiện nó ra
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    await widget.share(
      bytes,
      'bao-cao-suc-khoe-${now.year}-${two(now.month)}-${two(now.day)}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return HealthSheet(
      title: 'Báo cáo của ${widget.profile['full_name']}',
      hint:
          'File PDF gồm bảng tóm tắt, biểu đồ, các lần vượt ngưỡng và tình '
          'hình uống thuốc, để in hoặc đưa bác sĩ xem.',
      submitLabel: 'Tạo PDF',
      savingLabel: 'Đang tạo...',
      onSubmit: _create,
      children: [
        DropdownButtonFormField<int>(
          initialValue: _days,
          decoration: const InputDecoration(labelText: 'Khoảng thời gian'),
          items: [
            for (final MapEntry(:key, :value) in _ranges.entries)
              DropdownMenuItem(value: key, child: Text(value)),
          ],
          onChanged: (d) => setState(() => _days = d ?? _days),
        ),
        const SizedBox(height: 12),
        Text(
          'Báo cáo chứa thông tin riêng tư, hãy cẩn thận khi gửi cho người '
          'khác.',
          style: TextStyle(
            color: AppColors.getTextSecondary(isDark),
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}
