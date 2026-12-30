import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../glass.dart';
import 'appointment_row.dart';
import 'appointment_sheet.dart';
import 'exam_paper_sheet.dart';
import 'health_sheet.dart';
import 'photo_view.dart';
import 'report_sheet.dart';

/// "Huyết áp 145/92 mmHg, Cân nặng 58,5 kg"
String documentReadingsText(JsonMap document) => [
  for (final r in (document['readings'] as List).cast<Map>())
    '${HealthKind.of(r['kind']).label} ${formatHealthReading(r)} '
        '${HealthKind.of(r['kind']).unit}',
].join(', ');

String _dayText(JsonMap document) =>
    formatHealthDate(DateTime.parse(document['examined_on'].toString()));

/// Lịch tái khám và các lần đi khám đã lưu. Đặt [key] theo hồ sơ; [version] tăng lên thì tải lại.
class DocumentsSection extends StatefulWidget {
  final JsonMap profile;
  final int version;
  final bool isDark;
  final Future<void> Function() onChanged;

  const DocumentsSection({
    super.key,
    required this.profile,
    required this.version,
    required this.isDark,
    required this.onChanged,
  });

  @override
  State<DocumentsSection> createState() => _DocumentsSectionState();
}

class _DocumentsSectionState extends State<DocumentsSection> {
  static const _collapsed = 3;
  JsonList? _documents;
  JsonList _appointments = const [];
  String? _error;
  bool _showAll = false;
  int _request = 0;

  bool get _canEdit => widget.profile['access'] != 'view';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DocumentsSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final id = widget.profile['id'].toString();
      final (documents, appointments) = await (
        ApiService().getHealthDocuments(id),
        ApiService().getAppointments(id),
      ).wait;
      if (!mounted || request != _request) return;
      setState(() {
        _documents = documents;
        _appointments = appointments;
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      if (!mounted || request != _request) return;
      final (first, second) = e.errors as (AsyncError?, AsyncError?);
      setState(() => _error = healthErrorText((first ?? second)!.error));
    }
  }

  Future<void> _setDone(JsonMap appointment, bool done) async {
    try {
      await ApiService().saveAppointment(widget.profile['id'].toString(), {
        ...appointment,
        'done': done,
      }, id: appointment['id'].toString());
      await widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(healthErrorText(e))));
    }
  }

  Future<void> _open(Widget sheet) async {
    if (await showHealthSheet(context, sheet)) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 14,
    );
    final documents = _documents;
    // Người chỉ xem mà chưa có gì thì không cần thấy mục trống
    if (!_canEdit &&
        _error == null &&
        _appointments.isEmpty &&
        (documents ?? const []).isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(16),
        decoration: AppColors.getCard(isDark),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  'Giấy khám và lịch hẹn',
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_canEdit)
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: () =>
                            _open(ExamPaperSheet(profile: widget.profile)),
                        icon: const Icon(
                          Icons.document_scanner_outlined,
                          size: 18,
                        ),
                        label: const Text('Quét giấy khám'),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            _open(AppointmentSheet(profile: widget.profile)),
                        icon: const Icon(Icons.event_repeat, size: 18),
                        label: const Text('Thêm lịch hẹn'),
                      ),
                    ],
                  ),
              ],
            ),
            if (_error == null)
              for (final a in _appointments)
                AppointmentRow(
                  appointment: a,
                  canEdit: _canEdit,
                  isDark: isDark,
                  onEdit: () => _open(
                    AppointmentSheet(profile: widget.profile, appointment: a),
                  ),
                  onDone: (done) => _setDone(a, done),
                  onReport: () => showHealthSheet(
                    context,
                    ReportSheet(profile: widget.profile),
                  ),
                ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: AppColors.getDanger(isDark)),
              )
            else if (documents == null)
              Text('Đang tải giấy khám...', style: muted)
            else if (documents.isEmpty)
              Text(
                _canEdit
                    ? 'Đi khám về, chụp lại giấy khám để lưu ảnh và đưa các '
                          'chỉ số vào sổ.'
                    : 'Chưa có giấy khám nào.',
                style: muted,
              )
            else ...[
              for (final d in _showAll ? documents : documents.take(_collapsed))
                _row(d, isDark),
              if (documents.length > _collapsed)
                TextButton(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  child: Text(
                    _showAll
                        ? 'Thu gọn'
                        : 'Xem đủ ${documents.length} lần khám',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(JsonMap document, bool isDark) {
    final values = documentReadingsText(document);
    return Column(
      children: [
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: () =>
              _open(_DocumentSheet(document: document, canEdit: _canEdit)),
          title: Text(
            [_dayText(document), ?document['place']].join(', '),
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            values.isEmpty ? 'Chỉ lưu ảnh' : values,
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 13,
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

/// Xem lại một tờ giấy khám. Đóng với true khi đã xóa.
class _DocumentSheet extends StatefulWidget {
  final JsonMap document;
  final bool canEdit;

  const _DocumentSheet({required this.document, required this.canEdit});

  @override
  State<_DocumentSheet> createState() => _DocumentSheetState();
}

class _DocumentSheetState extends State<_DocumentSheet> {
  Uint8List? _photo;
  String? _error;

  String get _id => widget.document['id'].toString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await ApiService().getHealthDocumentImage(_id);
      if (mounted) setState(() => _photo = bytes);
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _delete() async {
    final agreed = await confirmHealthDelete(
      context,
      'Xóa giấy khám ngày ${_dayText(widget.document)}?',
      'Ảnh và các chỉ số chép từ tờ giấy này sẽ mất vĩnh viễn.',
    );
    if (!agreed) return;
    try {
      await ApiService().deleteHealthDocument(_id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = TextStyle(
      color: AppColors.getTextPrimary(isDark),
      fontSize: 14,
    );
    final d = widget.document;
    final values = documentReadingsText(d);
    final photo = _photo;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Khám ngày ${_dayText(d)}',
            style: ink.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          if (d['place'] != null) Text(d['place'].toString(), style: ink),
          const SizedBox(height: 12),
          if (photo != null)
            PhotoThumbnail(bytes: photo, height: 260)
          else if (_error == null)
            Text('Đang tải ảnh...', style: ink),
          if (_error != null)
            Text(_error!, style: TextStyle(color: AppColors.getDanger(isDark))),
          if (values.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(values, style: ink),
          ],
          if (d['conclusion'] != null) ...[
            const SizedBox(height: 12),
            Text('Kết luận: ${d['conclusion']}', style: ink),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              if (widget.canEdit) ...[
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.getDanger(isDark),
                    ),
                    onPressed: _delete,
                    child: const Text('Xóa'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Đóng'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
