import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/medication_reminders.dart';
import '../services/push_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass.dart';
import '../widgets/push_status_card.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _serverCtrl;
  bool _isSyncingProfile = false;

  @override
  void initState() {
    super.initState();
    final api = ApiService();
    final cleanRoot = api.baseUrl.replaceFirst(RegExp(r'/api/v1$'), '');
    _serverCtrl = TextEditingController(text: cleanRoot);
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: isError ? AppColors.accent : AppColors.secondary,
      ),
    );
  }

  Future<void> _applyServerConfig() async {
    final input = _serverCtrl.text.trim();
    if (input.isEmpty) {
      _showSnack('Vui lòng nhập địa chỉ máy chủ!', isError: true);
      return;
    }
    final api = ApiService();
    final ws = WebSocketService();
    api.updateBaseUrl(input);
    ws.disconnect(temporary: true);
    if (api.isAuthenticated) {
      ws.connect(api.wsUrl);
    }
    _showSnack('Đã cập nhật máy chủ: ${api.baseUrl}');
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final apiService = Provider.of<ApiService>(context);
    final wsService = Provider.of<WebSocketService>(context);

    final isDark = themeProvider.isDarkMode;
    final cyan = AppColors.getPrimary(isDark);
    final profile = apiService.userProfile;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          // 1. THÔNG TIN TÀI KHOẢN & HỘ GIA ĐÌNH
          GlassCard(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: AppColors.getGlass(isDark),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.getBorder(isDark)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.getPrimaryTint(isDark, 0.18),
                      child: Text(
                        (profile?.name.isNotEmpty == true
                                ? profile!.name[0]
                                : 'U')
                            .toUpperCase(),
                        style: TextStyle(
                          color: cyan,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile?.name ?? 'Người dùng SmartHome',
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            profile?.email ?? 'Chưa đồng bộ email',
                            style: TextStyle(
                              color: AppColors.getTextSecondary(isDark),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.getPrimaryTint(isDark, 0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        apiService.currentUserRole,
                        style: TextStyle(
                          color: cyan,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Mã Hộ gia đình (Tenant): ${apiService.householdOwnerId.isEmpty ? "N/A" : apiService.householdOwnerId}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.getTextSecondary(isDark),
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (apiService.householdOwnerId.isNotEmpty)
                      IconButton(
                        icon: Icon(Icons.copy, size: 16, color: cyan),
                        tooltip: 'Sao chép ID hộ gia đình',
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: apiService.householdOwnerId),
                          );
                          _showSnack('Đã sao chép Mã hộ gia đình');
                        },
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _isSyncingProfile
                        ? null
                        : () async {
                            setState(() => _isSyncingProfile = true);
                            try {
                              await apiService.fetchCurrentUser();
                              _showSnack('Đã đồng bộ hồ sơ từ /auth/me');
                            } catch (e) {
                              _showSnack(
                                e.toString().replaceFirst('Exception: ', ''),
                                isError: true,
                              );
                            } finally {
                              if (mounted) {
                                setState(() => _isSyncingProfile = false);
                              }
                            }
                          },
                    icon: Icon(Icons.sync, size: 16, color: cyan),
                    label: Text(
                      _isSyncingProfile ? 'Đang đồng bộ...' : 'Đồng bộ hồ sơ',
                      style: TextStyle(
                        color: cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (apiService.isAdmin) ...[
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/users'),
              icon: const Icon(Icons.people_outline),
              label: const Text('Quản lý thành viên'),
            ),
            const SizedBox(height: 16),
          ],

          if (apiService.currentUserRole.toLowerCase() != 'guest') ...[
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/activity'),
              icon: const Icon(Icons.history),
              label: const Text('Lịch sử hoạt động'),
            ),
            const SizedBox(height: 16),
          ],

          // 2. GIAO DIỆN HIỂN THỊ
          GlassBlur(
            borderRadius: BorderRadius.circular(22),
            child: Material(
              color: AppColors.getPanel(isDark),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: AppColors.getBorder(isDark)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(
                    isDark ? Icons.dark_mode : Icons.light_mode,
                    color: AppColors.getTextSecondary(isDark),
                  ),
                  title: Text(
                    'Chế độ Giao diện Tối (Dark)',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Đồng bộ giao diện sáng / tối toàn ứng dụng',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(isDark),
                      fontSize: 12,
                    ),
                  ),
                  value: isDark,
                  onChanged: (_) => themeProvider.toggleTheme(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Có nhận được SOS khi app đã tắt hay không
          const PushStatusCard(),

          // 3. KẾT NỐI MÁY CHỦ RUST BACKEND & WEBSOCKET
          GlassCard(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: AppColors.getGlass(isDark),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.getBorder(isDark)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Phiên đăng nhập',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // Row(
                    //   children: [
                    //     Icon(
                    //       Icons.circle,
                    //       size: 8,
                    //       color: wsService.isConnected
                    //           ? green
                    //           : AppColors.getDanger(isDark),
                    //     ),
                    //     const SizedBox(width: 5),
                    //     Text(
                    //       wsService.isConnected ? 'WS CONNECTED' : 'WS OFFLINE',
                    //       style: TextStyle(
                    //         color: wsService.isConnected
                    //             ? green
                    //             : AppColors.getDanger(isDark),
                    //         fontSize: 12,
                    //         fontWeight: FontWeight.w600,
                    //       ),
                    //     ),
                    //   ],
                    // ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _serverCtrl,
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Chưa có phiên đăng nhập',
                    // hintText: 'http://127.0.0.1:3000',
                    prefixIcon: Icon(Icons.dns_outlined, color: cyan, size: 19),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    // ActionChip(
                    //   label: const Text(
                    //     'Android Emulator (127.0.0.1)',
                    //     style: TextStyle(fontSize: 12),
                    //   ),
                    //   onPressed: () {
                    //     _serverCtrl.text = 'http://127.0.0.1:3000';
                    //     _applyServerConfig();
                    //   },
                    // ),
                    // ActionChip(
                    //   label: const Text(
                    //     'Localhost (127.0.0.1)',
                    //     style: TextStyle(fontSize: 12),
                    //   ),
                    //   onPressed: () {
                    //     _serverCtrl.text = 'http://127.0.0.1:3000';
                    //     _applyServerConfig();
                    //   },
                    // ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: cyan,
                      foregroundColor: AppColors.getOnPrimary(isDark),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _applyServerConfig,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text(
                      'Lưu địa chỉ máy chủ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 4. ĐĂNG XUẤT
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.getDanger(isDark),
                side: BorderSide(
                  color: AppColors.getDanger(isDark),
                  width: 1.3,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
              onPressed: () {
                wsService.disconnect();
                MedicationReminders.instance.clear();
                apiService.signOut();
                PushService.instance.clear();
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/login',
                  (route) => false,
                );
              },
              icon: const Icon(Icons.logout),
              label: const Text(
                'Đăng xuất khỏi hệ thống',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
