import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/api_service.dart';
import '../../services/paper_reader.dart';
import '../../theme/app_colors.dart';
import '../../utils/exam_paper.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';
import 'photo_view.dart';

/// Chụp giấy khám, đọc sẵn các chỉ số rồi để người dùng kiểm tra trước khi lưu.
class ExamPaperSheet extends StatefulWidget {
  final JsonMap profile;

  /// Hai phần dưới thay được trong bài kiểm thử.
  final Future<XFile?> Function(ImageSource source) pick;
  final Future<List<PaperLine>> Function(String path)? read;

  ExamPaperSheet({
    super.key,
    required this.profile,
    this.pick = _pickPhoto,
    Future<List<PaperLine>> Function(String path)? read,
  }) : read = read ?? (PaperReader.isSupported ? PaperReader.read : null);

  // Đủ nét để đọc chữ mà vẫn nhẹ khi gửi về máy chủ
  static Future<XFile?> _pickPhoto(ImageSource source) =>
      ImagePicker().pickImage(
        source: source,
        maxWidth: 2400,
        maxHeight: 2400,
        imageQuality: 85,
      );

  @override
  State<ExamPaperSheet> createState() => _ExamPaperSheetState();
}

class _ExamPaperSheetState extends State<ExamPaperSheet> {
  static final _kinds = HealthKind.all.where((k) => !k.sensorOnly).toList();
  late final _values = {for (final k in _kinds) k.key: TextEditingController()};
  final _low = TextEditingController();
  final _place = TextEditingController();
  final _conclusion = TextEditingController();
  DateTime? _day;
  DateTime? _followUp;
  Uint8List? _photo;
  bool _reading = false;
  String? _message;
  bool _isWarning = false;

  @override
  void dispose() {
    for (final c in [..._values.values, _low, _place, _conclusion]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _choose(ImageSource source) async {
    final XFile? file;
    try {
      file = await widget.pick(source);
    } catch (_) {
      _say('Không mở được máy ảnh hoặc thư viện ảnh.', isWarning: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() {
      _reading = true;
      _message = null;
    });
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _photo = bytes);
      await _fill(file.path);
    } catch (e) {
      debugPrint('Không đọc được giấy khám: $e');
      _say(
        'Không đọc được chữ trên ảnh. Hãy chụp lại rõ hơn hoặc tự nhập.',
        isWarning: true,
      );
    } finally {
      // Android đưa bản sao trong bộ nhớ đệm, có thông tin riêng tư nên không
      // để lại. Máy tính đưa thẳng file gốc của người dùng: không được xóa.
      if (PaperReader.isSupported) File(file.path).delete().ignore();
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _fill(String path) async {
    final read = widget.read;
    if (read == null) {
      _say('Máy này không đọc được chữ trên ảnh. Hãy nhập theo giấy.');
      return;
    }
    final paper = parseExamPaper(await read(path), today: DateTime.now());
    if (!mounted) return;
    for (final k in _kinds) {
      final value = paper.values[k.key];
      _values[k.key]!.text = value == null ? '' : formatHealthNumber(value.$1);
    }
    final low = paper.values['blood_pressure']?.$2;
    _low.text = low == null ? '' : formatHealthNumber(low);
    _place.text = paper.place ?? '';
    _conclusion.text = paper.conclusion ?? '';
    _day = paper.examinedOn;
    _followUp = paper.followUpOn;
    final count = paper.values.length;
    _say(
      count == 0
          ? 'Không tìm thấy chỉ số nào trên ảnh. Hãy nhập theo giấy.'
          : 'Đọc được $count chỉ số. Máy có thể đọc nhầm, hãy so từng số với '
                'giấy trước khi lưu.'
                '${paper.glucoseConverted ? ' Đường huyết đã đổi từ mg/dL sang mmol/L.' : ''}'
                '${paper.followUpOn != null ? ' Kiểm tra cả ngày tái khám.' : ''}',
      isWarning: count == 0,
    );
  }

  void _say(String message, {bool isWarning = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _isWarning = isWarning;
    });
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(now.year - 30),
      lastDate: now,
      helpText: 'Ngày khám',
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _pickFollowUp() async {
    final day = await pickFutureDay(context, _followUp, 'Ngày tái khám');
    if (day != null && mounted) setState(() => _followUp = day);
  }

  Future<void> _save() async {
    final day = _day;
    final followUp = _followUp;
    if (day == null) throw const FormatException('Vui lòng chọn ngày khám');
    final low = parseHealthNumber(_low.text);
    final readings = <JsonMap>[];
    for (final k in _kinds) {
      final value = parseHealthNumber(_values[k.key]!.text);
      if (k.isPressure && (value == null) != (low == null)) {
        throw const FormatException('Huyết áp cần đủ số trên và số dưới');
      }
      if (value == null) continue;
      readings.add({
        'kind': k.key,
        'value': value,
        'value2': k.isPressure ? low : null,
      });
    }
    await ApiService().addHealthDocument(widget.profile['id'].toString(), {
      'examined_on': isoDay(day),
      'place': _place.text,
      'conclusion': _conclusion.text,
      'image': base64Encode(_photo!),
      'readings': readings,
      'follow_up_on': followUp == null ? null : isoDay(followUp),
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final photo = _photo;
    return HealthSheet(
      title: 'Giấy khám của ${widget.profile['full_name']}',
      hint: !PaperReader.isSupported
          ? 'Máy này không chụp và không đọc được chữ trên ảnh. Bạn vẫn có thể '
                'chọn ảnh rồi tự nhập chỉ số. Muốn quét, hãy mở app trên điện '
                'thoại Android.'
          : photo == null
          ? 'Đặt giấy trên mặt phẳng, đủ sáng, chụp thẳng và lấy trọn trang. '
                'Chữ được đọc ngay trên điện thoại; ảnh chỉ lưu ở máy chủ của '
                'nhà bạn.'
          : 'Chạm vào ảnh để phóng to. Ô để trống sẽ không được lưu.',
      submitLabel: 'Lưu giấy khám',
      enabled: photo != null && !_reading,
      onSubmit: _save,
      children: [
        if (photo != null) ...[
          PhotoThumbnail(bytes: photo, height: 180),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (PaperReader.isSupported)
              OutlinedButton.icon(
                onPressed: _reading ? null : () => _choose(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(photo == null ? 'Chụp giấy khám' : 'Chụp lại'),
              ),
            OutlinedButton.icon(
              onPressed: _reading ? null : () => _choose(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: const Text('Chọn ảnh có sẵn'),
            ),
          ],
        ),
        if (_reading) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          const Text('Đang đọc chữ trên ảnh...'),
        ],
        if (_message != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              _message!,
              style: TextStyle(
                color: _isWarning
                    ? AppColors.getDanger(isDark)
                    : AppColors.getTextPrimary(isDark),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        if (photo != null && !_reading) ..._form(),
      ],
    );
  }

  List<Widget> _form() {
    final day = _day;
    final followUp = _followUp;
    return [
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _pickDay,
        icon: const Icon(Icons.event, size: 18),
        label: Text(
          day == null
              ? 'Chọn ngày khám'
              : 'Ngày khám: ${formatHealthDate(day)}',
        ),
      ),
      const SizedBox(height: 16),
      HealthField(label: 'Nơi khám', controller: _place, maxLength: 200),
      for (final k in _kinds)
        if (k.isPressure) ...[
          HealthField.number(
            label: 'Huyết áp, số trên (mmHg)',
            controller: _values[k.key]!,
          ),
          HealthField.number(
            label: 'Huyết áp, số dưới (mmHg)',
            controller: _low,
          ),
        ] else
          HealthField.number(
            label: '${k.label} (${k.unit})',
            controller: _values[k.key]!,
          ),
      HealthField(
        label: 'Kết luận của bác sĩ',
        controller: _conclusion,
        maxLines: 4,
        maxLength: 2000,
      ),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _pickFollowUp,
              icon: const Icon(Icons.event_repeat, size: 18),
              label: Text(
                followUp == null
                    ? 'Chọn ngày tái khám (nếu có)'
                    : 'Ngày tái khám: ${formatHealthDate(followUp)}',
              ),
            ),
          ),
          if (followUp != null)
            IconButton(
              tooltip: 'Bỏ ngày tái khám',
              onPressed: () => setState(() => _followUp = null),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
    ];
  }
}
