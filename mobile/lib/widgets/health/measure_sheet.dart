import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../home/icon_orb.dart';

/// Đo nhịp tim, SpO2 và nhiệt độ da bằng ESP32, xem kết quả rồi mới lưu.
/// Đóng lại với kết quả true khi đã lưu.
class MeasureSheet extends StatefulWidget {
  final JsonMap profile;
  final VoidCallback onSaved;

  const MeasureSheet({super.key, required this.profile, required this.onSaved});

  @override
  State<MeasureSheet> createState() => _MeasureSheetState();
}

class _MeasureSheetState extends State<MeasureSheet> {
  static const _pollEvery = Duration(seconds: 1);

  /// Mạng chập chờn vài giây thì vẫn chờ tiếp, không bỏ lần đo.
  static const _maxPollErrors = 5;

  static const _phaseText = {
    'connecting': 'Đang gọi máy đo...',
    'waiting_finger': 'Đặt nhẹ đầu ngón tay lên cảm biến MAX30102',
    'measuring': 'Đang đo, hãy ngồi yên và giữ nguyên ngón tay',
  };

  final _api = ApiService();
  late final String _profileId = widget.profile['id'].toString();
  List<Map>? _chips;
  String? _chipId;

  /// Phiên chưa lưu, để báo máy đo dừng khi đóng.
  String? _session;
  JsonMap? _state;
  String? _error;
  bool _busy = false;
  Timer? _timer;
  int _pollErrors = 0;

  bool get _isDone => _state?['phase'] == 'done';
  bool get _isRunning => _phaseText.containsKey(_state?['phase']);

  @override
  void initState() {
    super.initState();
    _loadChips();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _drop();
    super.dispose();
  }

  /// Bỏ phiên đang mở. Không báo được thì máy chủ tự bỏ sau ít phút.
  void _drop() {
    final id = _session;
    _session = null;
    if (id != null) _api.cancelMeasure(id).ignore();
  }

  Future<void> _loadChips() async {
    try {
      final care = await _api.getCare(_profileId);
      if (!mounted) return;
      setState(() {
        final chips = (care['chips'] as List).cast<Map>();
        final saved = (care['settings'] as Map?)?['chip_id'];
        _chips = chips;
        // Cảm biến đã chọn có thể đã bị gỡ khỏi nhà
        _chipId =
            (chips.where((c) => c['chip_id'] == saved).firstOrNull ??
                    chips.firstOrNull)?['chip_id']
                ?.toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = healthErrorText(e));
    }
  }

  Future<void> _start() async {
    _timer?.cancel();
    _drop();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await _api.startMeasure(_profileId, _chipId!);
      if (!mounted) {
        _api.cancelMeasure(id).ignore();
        return;
      }
      _session = id;
      _pollErrors = 0;
      setState(() => _state = {'phase': 'connecting', 'progress': 0});
      _timer = Timer(_pollEvery, () => _poll(id));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = null;
        _error = healthErrorText(e);
      });
    }
    setState(() => _busy = false);
  }

  Future<void> _poll(String id) async {
    JsonMap? next;
    try {
      next = await _api.getMeasure(id);
      _pollErrors = 0;
    } catch (e) {
      if (++_pollErrors >= _maxPollErrors) {
        next = {'phase': 'failed', 'error': healthErrorText(e)};
      }
    }
    if (!mounted || id != _session) return;
    if (next != null) setState(() => _state = next);
    if (_isRunning) _timer = Timer(_pollEvery, () => _poll(id));
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.saveMeasure(_session!);
      _session = null;
      widget.onSaved();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = healthErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    final chips = _chips;
    final canStart = _state == null && _chipId != null;
    final error = _error ?? _state?['error']?.toString();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Đo cho ${widget.profile['full_name']}',
            style: TextStyle(
              color: ink,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Số đo từ cảm biến chỉ để tham khảo, không thay thế máy đo y tế '
            'hay bác sĩ.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          if (chips == null && _error == null)
            Text('Đang tìm máy đo...', style: TextStyle(color: muted)),
          if (chips != null && chips.isEmpty)
            Text(
              'Nhà chưa có ESP32 nào. Hãy thêm thiết bị ở mục Quản lý trước.',
              style: TextStyle(color: muted),
            ),
          if (canStart) ..._intro(chips!, ink),
          if (_isRunning) ..._progress(isDark),
          if (_isDone) ..._result(isDark),
          if (error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(
                  color: AppColors.getDanger(isDark),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (_isDone) ...[
            ElevatedButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Đang lưu...' : 'Lưu kết quả'),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(
                    _isRunning
                        ? 'Dừng đo'
                        : _isDone
                        ? 'Bỏ kết quả'
                        : 'Đóng',
                  ),
                ),
              ),
              if (canStart || (_state != null && !_isRunning)) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _isDone
                      ? OutlinedButton(
                          onPressed: _busy ? null : _start,
                          child: const Text('Đo lại'),
                        )
                      : ElevatedButton(
                          onPressed: _busy ? null : _start,
                          child: Text(canStart ? 'Bắt đầu đo' : 'Đo lại'),
                        ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _intro(List<Map> chips, Color ink) => [
    DropdownButtonFormField<String>(
      initialValue: _chipId,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Máy đo'),
      items: [
        for (final c in chips)
          DropdownMenuItem(
            value: c['chip_id'].toString(),
            child: Text(healthChipLabel(c), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) => setState(() => _chipId = id),
    ),
    const SizedBox(height: 14),
    for (final (i, step) in const [
      'Ngồi nghỉ vài phút, tay ấm và khô.',
      'Đặt nhẹ đầu ngón tay lên cảm biến MAX30102, không ấn mạnh.',
      'Để cảm biến MLX90614 cách trán hoặc cổ tay 2-3 cm. Không có thì bỏ '
          'qua bước này.',
      'Bấm bắt đầu rồi giữ yên khoảng 30 giây.',
    ].indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          '${i + 1}. $step',
          style: TextStyle(color: ink, fontSize: 14),
        ),
      ),
  ];

  List<Widget> _progress(bool isDark) => [
    Semantics(
      liveRegion: true,
      child: Text(
        _phaseText[_state!['phase']]!,
        style: TextStyle(
          color: AppColors.getTextPrimary(isDark),
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    const SizedBox(height: 14),
    LinearProgressIndicator(
      value: (_state!['progress'] as num? ?? 0) / 100,
      minHeight: 10,
      borderRadius: BorderRadius.circular(5),
      color: AppColors.getPrimary(isDark),
      backgroundColor: AppColors.getBorder(isDark),
      semanticsLabel: 'Tiến độ đo',
    ),
  ];

  List<Widget> _result(bool isDark) {
    final ink = AppColors.getTextPrimary(isDark);
    final muted = AppColors.getTextSecondary(isDark);
    return [
      if (_state!['simulated'] == true)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Giả lập: số mẫu để chạy thử, không phải số đo thật.',
            style: TextStyle(
              color: ink,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      for (final v in (_state!['values'] as List).cast<Map>())
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              IconOrb(
                icon: HealthKind.of(v['kind']).icon,
                isDark: isDark,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  HealthKind.of(v['kind']).label,
                  style: TextStyle(color: muted, fontSize: 14),
                ),
              ),
              Text.rich(
                TextSpan(
                  text: formatHealthNumber(v['value'] as num),
                  style: TextStyle(
                    color: ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                  children: [
                    TextSpan(
                      text: ' ${HealthKind.of(v['kind']).unit}',
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
