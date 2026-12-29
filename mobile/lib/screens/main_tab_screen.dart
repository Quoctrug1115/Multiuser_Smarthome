import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import 'ai_alerts_screen.dart';
import 'automation_screen.dart';
import 'energy_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'space_device_management_screen.dart';
import 'user_management_screen.dart';
import '../widgets/glass.dart';

class MainTabScreen extends StatefulWidget {
  const MainTabScreen({super.key});

  @override
  State<MainTabScreen> createState() => _MainTabScreenState();
}

class _MainTabScreenState extends State<MainTabScreen> {
  int _currentIndex = 0;
  int _unreadAlerts = 0;
  StreamSubscription? _alertSub;
  StreamSubscription? _suggestionSub;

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
      if (_currentIndex != 4) {
        setState(() => _unreadAlerts++);
      }
    });
    _suggestionSub = ws.aiSuggestionStream.listen((_) {
      if (!mounted) return;
      if (_currentIndex != 4) {
        setState(() => _unreadAlerts++);
      }
    });
  }

  @override
  void dispose() {
    _alertSub?.cancel();
    _suggestionSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final apiService = Provider.of<ApiService>(context);
    final isDark = themeProvider.isDarkMode;
    final isAdmin = apiService.isAdmin;

    final List<Widget> screens = [
      const HomeScreen(),
      const SpaceDeviceManagementScreen(),
      const EnergyScreen(),
      const AutomationScreen(),
      AiAlertsScreen(
        onViewed: () {
          if (mounted && _unreadAlerts > 0) {
            setState(() => _unreadAlerts = 0);
          }
        },
      ),
      if (isAdmin) const UserManagementScreen(),
      const SettingsScreen(),
    ];

    // Thứ tự phải khớp với `screens`; mục 4 là Cảnh báo (có huy hiệu đếm)
    final navItems = [
      (Icons.dashboard_outlined, Icons.dashboard, 'Tổng quan'),
      (Icons.home_work_outlined, Icons.home_work, 'Quản lý'),
      (Icons.bolt_outlined, Icons.bolt, 'Điện năng'),
      (Icons.auto_awesome_outlined, Icons.auto_awesome, 'Tự động'),
      (Icons.warning_amber_outlined, Icons.warning_amber_rounded, 'Cảnh báo'),
      if (isAdmin) (Icons.people_outline, Icons.people, 'Thành viên'),
      (Icons.settings_outlined, Icons.settings, 'Cài đặt'),
    ];

    final safeIndex = _currentIndex >= screens.length ? 0 : _currentIndex;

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
      body: IndexedStack(index: safeIndex, children: screens),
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
                  for (var i = 0; i < navItems.length; i++)
                    _buildNavItem(
                      icon: i == safeIndex ? navItems[i].$2 : navItems[i].$1,
                      label: navItems[i].$3,
                      selected: i == safeIndex,
                      badge: i == 4 ? _unreadAlerts : 0,
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _currentIndex = i;
                          if (i == 4) _unreadAlerts = 0;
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

  /// Mục đang chọn hiện nhãn; các mục khác chỉ hiện biểu tượng (nhãn ở tooltip)
  /// để 7 mục vẫn đủ chỗ mà chữ không bị thu nhỏ.
  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required bool selected,
    required int badge,
    required bool isDark,
    required VoidCallback onTap,
  }) {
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
