import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../utils/health_format.dart';
import '../widgets/health/care_section.dart';
import '../widgets/health/documents_section.dart';
import '../widgets/health/doses_section.dart';
import '../widgets/health/health_alerts_section.dart';
import '../widgets/health/health_sheet.dart';
import '../widgets/health/kind_grid.dart';
import '../widgets/health/kind_section.dart';
import '../widgets/health/measure_sheet.dart';
import '../widgets/health/profile_card.dart';
import '../widgets/health/profile_sheet.dart';
import '../widgets/health/reading_sheet.dart';
import '../widgets/health/report_sheet.dart';
import '../widgets/health/sharing_sheet.dart';
import '../widgets/health/thresholds_sheet.dart';
import '../widgets/health/trends_section.dart';
import '../widgets/home/home_pill.dart';

class HealthScreen extends StatefulWidget {
  /// Số cảnh báo chưa ai xác nhận, để hiện huy hiệu trên thanh điều hướng.
  final ValueChanged<int>? onOpenAlerts;

  const HealthScreen({super.key, this.onOpenAlerts});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  final _api = ApiService();
  JsonList? _profiles;
  JsonList _alerts = [];
  String? _error;
  String? _selectedId;
  HealthKind _kind = HealthKind.all.first;

  /// Tăng lên mỗi lần tải lại, để biểu đồ cũng tải lại theo.
  int _version = 0;
  int _request = 0;
  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _load();
    final ws = WebSocketService();
    _subs
      ..add(ws.healthStream.listen((_) => _load()))
      // Vừa nối lại thì có thể đã lỡ thay đổi trong lúc mất kết nối
      ..add(
        ws.statusStream.listen((connected) {
          if (connected) _load();
        }),
      );
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || !_api.isAuthenticated) return;
    final request = ++_request;
    try {
      final (profiles, alerts) = await (
        _api.getHealthProfiles(),
        _api.getHealthAlerts(),
      ).wait;
      if (!mounted || request != _request) return;
      setState(() {
        _profiles = profiles;
        _alerts = alerts;
        _error = null;
        _version++;
      });
      widget.onOpenAlerts?.call(
        alerts.where((a) => a['acked_at'] == null).length,
      );
    } on ParallelWaitError catch (e) {
      if (!mounted || request != _request) return;
      final (first, second) = e.errors as (AsyncError?, AsyncError?);
      setState(() => _error = healthErrorText((first ?? second)!.error));
    }
  }

  void _snack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.accent : AppColors.secondary,
      ),
    );
  }

  /// Gọi máy chủ rồi tải lại; lỗi thì báo ở cuối màn hình.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      _snack(healthErrorText(e), isError: true);
    }
  }

  Future<void> _open(Widget sheet) async {
    if (await showHealthSheet(context, sheet)) await _load();
  }

  void _openProfileForm({JsonMap? profile, bool forSelf = false}) => _open(
    ProfileSheet(
      profile: profile,
      forSelf: forSelf,
      onSaved: (id) => _selectedId = id,
    ),
  );

  Future<void> _onAction(JsonMap profile, ProfileAction action) async {
    switch (action) {
      case ProfileAction.addReading:
        await _open(
          ReadingSheet(
            profile: profile,
            initialKind: _kind,
            onSaved: (k) => _kind = k,
          ),
        );
      case ProfileAction.measure:
        await _open(
          MeasureSheet(
            profile: profile,
            onSaved: () => _kind = HealthKind.of('heart_rate'),
          ),
        );
      case ProfileAction.report:
        await showHealthSheet(context, ReportSheet(profile: profile));
      case ProfileAction.share:
        await _open(SharingSheet(profile: profile));
      case ProfileAction.thresholds:
        await _open(ThresholdsSheet(profile: profile, initialKind: _kind));
      case ProfileAction.edit:
        _openProfileForm(profile: profile);
      case ProfileAction.delete:
        final agreed = await confirmHealthDelete(
          context,
          'Xóa hồ sơ của ${profile['full_name']}?',
          'Toàn bộ số đo, giấy khám, lịch hẹn, thuốc, ngưỡng và cảnh báo sẽ mất vĩnh viễn, không lấy lại '
              'được. Nếu cần giữ, hãy tải dữ liệu về trên bản web trước.',
        );
        if (agreed) {
          await _run(() => _api.deleteHealthProfile(profile['id'].toString()));
        }
    }
  }

  Future<void> _deleteReading(JsonMap r) async {
    final agreed = await confirmHealthDelete(
      context,
      'Xóa số đo này?',
      '${formatHealthReading(r)} lúc '
          '${formatHealthTime(r['measured_at'].toString())}',
    );
    if (agreed) {
      await _run(() => _api.deleteHealthReading(r['id'].toString()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final isAdmin = Provider.of<ApiService>(context).isAdmin;
    final muted = AppColors.getTextSecondary(isDark);
    final profiles = _profiles;
    final profile =
        profiles?.where((p) => p['id'] == _selectedId).firstOrNull ??
        profiles?.firstOrNull;
    // Chuyển sang người chưa có số đo này thì về chỉ số đầu tiên
    final hasKind =
        !_kind.sensorOnly || (profile?['latest'] as Map?)?[_kind.key] != null;
    final kind = hasKind ? _kind : HealthKind.all.first;
    final hasOwn = profiles?.any((p) => p['is_mine'] == true) ?? true;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        color: AppColors.getPrimary(isDark),
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              'Sức khỏe gia đình',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Chỉ để theo dõi, không thay thế bác sĩ. Khi có dấu hiệu nguy '
              'hiểm, hãy gọi 115.',
              style: TextStyle(color: muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(
                  color: AppColors.getDanger(isDark),
                  fontWeight: FontWeight.w600,
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _load,
                  child: const Text('Thử lại'),
                ),
              ),
            ],
            HealthAlertsSection(
              alerts: _alerts,
              isDark: isDark,
              onAcknowledge: (id) =>
                  _run(() => _api.acknowledgeHealthAlert(id)),
            ),
            if (!hasOwn || isAdmin) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!hasOwn)
                    ElevatedButton.icon(
                      onPressed: () => _openProfileForm(forSelf: true),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Tạo hồ sơ của tôi'),
                    ),
                  if (isAdmin)
                    OutlinedButton.icon(
                      onPressed: () => _openProfileForm(),
                      icon: const Icon(Icons.person_add_alt, size: 18),
                      label: const Text('Thêm người thân'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (profiles == null && _error == null)
              Text('Đang tải hồ sơ...', style: TextStyle(color: muted)),
            if (profiles != null && profiles.isEmpty)
              Text(
                'Chưa có hồ sơ nào. Tạo hồ sơ của bạn để ghi huyết áp, nhịp '
                'tim và các chỉ số khác. Chỉ mình bạn xem được cho tới khi '
                'bạn chia sẻ.',
                style: TextStyle(color: muted, fontSize: 14),
              ),
            if (profile != null) ...[
              if (profiles!.length > 1) ...[
                Wrap(
                  runSpacing: 8,
                  children: [
                    for (final p in profiles)
                      HomePill(
                        label: _pillLabel(p),
                        selected: p['id'] == profile['id'],
                        color: AppColors.getPrimary(isDark),
                        isDark: isDark,
                        onTap: () =>
                            setState(() => _selectedId = p['id'].toString()),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              ProfileCard(
                profile: profile,
                isDark: isDark,
                onAction: (action) => _onAction(profile, action),
              ),
              const SizedBox(height: 10),
              DosesSection(
                key: ValueKey('thuoc-${profile['id']}'),
                profile: profile,
                version: _version,
                isDark: isDark,
                onMark: (dose, status) =>
                    _run(() => _api.markDose(dose, status)),
                onChanged: _load,
              ),
              const SizedBox(height: 10),
              DocumentsSection(
                key: ValueKey('giay-kham-${profile['id']}'),
                profile: profile,
                version: _version,
                isDark: isDark,
                onChanged: _load,
              ),
              CareSection(
                key: ValueKey('cam-bien-${profile['id']}'),
                profile: profile,
                version: _version,
                isDark: isDark,
                onChanged: _load,
              ),
              TrendsSection(
                key: ValueKey('xu-huong-${profile['id']}'),
                profile: profile,
                version: _version,
                isDark: isDark,
              ),
              KindGrid(
                profile: profile,
                selected: kind,
                isDark: isDark,
                onSelect: (k) => setState(() => _kind = k),
              ),
              const SizedBox(height: 10),
              KindSection(
                key: ValueKey('${profile['id']}-${kind.key}'),
                profile: profile,
                kind: kind,
                version: _version,
                isDark: isDark,
                onDelete: _deleteReading,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _pillLabel(JsonMap p) {
    final open = p['open_alerts'] as int? ?? 0;
    return [
      p['is_mine'] == true ? '${p['full_name']} (tôi)' : '${p['full_name']}',
      if (open > 0) '$open cảnh báo',
    ].join(', ');
  }
}
