import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/app_notifications.dart';
import '../services/medication_reminders.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import 'ai_alerts_screen.dart';
import 'automation_screen.dart';
import 'energy_screen.dart';
import 'health_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'space_device_management_screen.dart';
import '../widgets/glass.dart';

class MainTabScreen extends StatefulWidget {
  const MainTabScreen({super.key});

  @override
  State<MainTabScreen> createState() => _MainTabScreenState();
}

enum _Tab { home, spaces, energy, automation, alerts, health, settings }

class _MainTabScreenState extends State<MainTabScreen> {
  _Tab _current = _Tab.home;
  int _unreadAlerts = 0;
  int _openHealthAlerts = 0;
  StreamSubscription? _alertSub;
  StreamSubscription? _suggestionSub;
  StreamSubscription? _healthSub;
  StreamSubscription? _statusSub;
  final _reminders = MedicationReminders.instance;

  @override
  void initState() {
    super.initState();
    final api = ApiService();
    final ws = WebSocketService();
    if (api.isAuthenticated && !ws.isConnected) {
      ws.connect(api.wsUrl);
    }
    _alertSub = ws.aiAlertStream.listen((_) {
      if (!mounted) return;
      if (_current != _Tab.alerts) {
        setState(() => _unreadAlerts++);
      }
    });
    _suggestionSub = ws.aiSuggestionStream.listen((_) {
      if (!mounted) return;
      if (_current != _Tab.alerts) {
        setState(() => _unreadAlerts++);
      }
    });
    _healthSub = ws.healthStream.listen(_onHealthEvent);
    // Lịch thuốc có thể đã đổi ở máy khác trong lúc app này đóng
    AppNotifications.instance.openedHealth.addListener(_openHealth);
    AppNotifications.instance.openedAlerts.addListener(_openAlerts);
    _reminders.sync();
    _statusSub = ws.statusStream.listen((connected) {
      if (connected) _reminders.sync();
    });
  }

  void _openHealth() {
    if (mounted) setState(() => _current = _Tab.health);
  }

  void _openAlerts() {
    if (!mounted) return;
    setState(() {
      _current = _Tab.alerts;
      _unreadAlerts = 0;
    });
  }

  // Người khác có thể đang nhìn màn hình: không ghi tên, số đo hay tên thuốc
  Future<void> _onHealthEvent(Map<String, dynamic> data) async {
    switch (data['event']) {
      case 'HEALTH_CHANGED':
        _reminders.sync();
      case 'HEALTH_ALERT':
        _showHealthSnack(
          data['severity'] == 'urgent'
              ? 'Có cảnh báo sức khỏe khẩn'
              : 'Có nhắc nhở sức khỏe mới',
          AppColors.accent,
        );
      case 'MEDICATION_DUE':
        if (await _shouldRemind(data['profile_id'])) {
          _showHealthSnack('Đến giờ uống thuốc', AppColors.secondary);
        }
    }
  }

  /// Chỉ nhắc thuốc của mình và của người không có tài khoản; người khác đã
  /// được nhắc trên máy của họ.
  Future<bool> _shouldRemind(Object? profileId) async {
    try {
      final profiles = await ApiService().getHealthProfiles();
      return profiles.any(
        (p) =>
            p['id'] == profileId &&
            (p['is_mine'] == true || p['has_account'] != true),
      );
    } catch (_) {
      return false;
    }
  }

  void _showHealthSnack(String message, Color color) {
    if (!mounted || _current == _Tab.health) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'Xem',
          textColor: Colors.white,
          onPressed: _openHealth,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _alertSub?.cancel();
    _suggestionSub?.cancel();
    _healthSub?.cancel();
    _statusSub?.cancel();
    AppNotifications.instance.openedHealth.removeListener(_openHealth);
    AppNotifications.instance.openedAlerts.removeListener(_openAlerts);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final apiService = Provider.of<ApiService>(context);
    final isDark = themeProvider.isDarkMode;

    // Khách không có sổ sức khỏe. "Thành viên" mở từ Cài đặt.
    final tabs = [
      for (final tab in _Tab.values)
        if (tab != _Tab.health || apiService.canUseHealth) tab,
    ];
    final current = tabs.contains(_current) ? _current : _Tab.home;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: isDark
            ? Colors.transparent
            : AppColors.getSurface(isDark),
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: isDark
            ? null
            : Border(bottom: BorderSide(color: AppColors.getBorder(isDark))),
        title: Row(
          children: [
            Icon(Icons.hub, color: AppColors.getPrimary(isDark), size: 22),
            const SizedBox(width: 8),
            Text(
              'Smarthome',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              isDark ? Icons.light_mode : Icons.dark_mode,
              color: AppColors.getTextSecondary(isDark),
            ),
            tooltip: 'Đổi giao diện Sáng / Tối',
            onPressed: () => themeProvider.toggleTheme(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: IndexedStack(
        index: tabs.indexOf(current),
        children: [
          for (final tab in tabs)
            KeyedSubtree(key: ValueKey(tab), child: _screen(tab)),
        ],
      ),
      // Thanh điều hướng nổi, bo tròn hai đầu
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: GlassBlur(
          borderRadius: BorderRadius.circular(31),
          child: Material(
            color: AppColors.getPanel(isDark),
            clipBehavior: Clip.antiAlias,
            shape: StadiumBorder(
              side: BorderSide(color: AppColors.getBorder(isDark)),
            ),
            child: Container(
              height: 62,
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  for (final tab in tabs)
                    _buildNavItem(
                      tab: tab,
                      selected: tab == current,
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _current = tab;
                          if (tab == _Tab.alerts) _unreadAlerts = 0;
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _screen(_Tab tab) => switch (tab) {
    _Tab.home => const HomeScreen(),
    _Tab.spaces => const SpaceDeviceManagementScreen(),
    _Tab.energy => const EnergyScreen(),
    _Tab.automation => const AutomationScreen(),
    _Tab.alerts => AiAlertsScreen(
      onViewed: () {
        if (mounted && _unreadAlerts > 0) {
          setState(() => _unreadAlerts = 0);
        }
      },
    ),
    _Tab.health => HealthScreen(
      onOpenAlerts: (count) {
        if (mounted && count != _openHealthAlerts) {
          setState(() => _openHealthAlerts = count);
        }
      },
    ),
    _Tab.settings => const SettingsScreen(),
  };

  /// Biểu tượng khi chưa chọn, khi đang chọn, và nhãn.
  static (IconData, IconData, String) _navInfo(_Tab tab) => switch (tab) {
    _Tab.home => (Icons.dashboard_outlined, Icons.dashboard, 'Tổng quan'),
    _Tab.spaces => (Icons.home_work_outlined, Icons.home_work, 'Quản lý'),
    _Tab.energy => (Icons.bolt_outlined, Icons.bolt, 'Điện năng'),
    _Tab.automation => (
      Icons.auto_awesome_outlined,
      Icons.auto_awesome,
      'Tự động',
    ),
    _Tab.alerts => (
      Icons.warning_amber_outlined,
      Icons.warning_amber_rounded,
      'Cảnh báo',
    ),
    _Tab.health => (Icons.favorite_outline, Icons.favorite, 'Sức khỏe'),
    _Tab.settings => (Icons.settings_outlined, Icons.settings, 'Cài đặt'),
  };

  /// Mục đang chọn hiện nhãn; các mục khác chỉ hiện biểu tượng (nhãn ở tooltip)
  /// để 7 mục vẫn đủ chỗ mà chữ không bị thu nhỏ.
  Widget _buildNavItem({
    required _Tab tab,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final (outlined, filled, label) = _navInfo(tab);
    final icon = selected ? filled : outlined;
    final badge = switch (tab) {
      _Tab.alerts => _unreadAlerts,
      _Tab.health => _openHealthAlerts,
      _ => 0,
    };
    final color = selected ? Colors.white : AppColors.getTextSecondary(isDark);

    return Expanded(
      flex: selected ? 12 : 5,
      child: Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: label,
          child: Material(
            color: selected ? AppColors.getNavOn(isDark) : Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: badge > 0,
                    label: Text('$badge'),
                    backgroundColor: AppColors.getDanger(isDark),
                    textColor: AppColors.getOnDanger(isDark),
                    child: Icon(icon, color: color, size: 24),
                  ),
                  if (selected) ...[
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
