import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/users/user_excel_sheet.dart';
import '../widgets/glass.dart';

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final ApiService _api = ApiService();
  JsonList _users = [];
  bool _isLoading = true;
  String _selectedRoleFilter = 'TẤT CẢ';

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() => _isLoading = true);
    try {
      final list = await _api.getUsers();
      if (!mounted) return;
      setState(() {
        _users = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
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

  String _normalizeRole(dynamic raw) {
    final r = (raw ?? 'Member').toString().trim().toLowerCase();
    switch (r) {
      case 'owner':
        return 'Owner';
      case 'admin':
        return 'Admin';
      case 'guest':
        return 'Guest';
      default:
        return 'Member';
    }
  }

  Color _roleColor(String role, bool isDark) {
    switch (role.toLowerCase()) {
      case 'owner':
        return AppColors.getTextSecondary(isDark);
      case 'admin':
        return AppColors.getPrimary(isDark);
      case 'guest':
        return AppColors.getPrimary(isDark);
      default:
        return AppColors.getPrimary(isDark);
    }
  }

  JsonList get _filteredUsers {
    if (_selectedRoleFilter == 'TẤT CẢ') return _users;
    return _users.where((u) {
      final role = _normalizeRole(u['role'] ?? u['role_name']);
      return role.toLowerCase() == _selectedRoleFilter.toLowerCase();
    }).toList();
  }

  Future<bool> _confirmDelete(String name, bool isDark) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xóa tài khoản $name?'),
        content: const Text(
          'Sổ sức khỏe của người này (nếu có) cũng bị xóa vĩnh viễn. Nếu cần '
          'giữ, hãy để họ tải dữ liệu về trên bản web trước.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.getDanger(isDark),
              foregroundColor: AppColors.getOnDanger(isDark),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    return agreed ?? false;
  }

  void _showCreateAccountDialog(bool isDark) {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String selectedRole = 'Member';
    int durationHours = 24;

    final cyan = AppColors.getPrimary(isDark);
    final isCurrentOwner = _api.currentUserRole.toLowerCase() == 'owner';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isGuest = selectedRole == 'Guest';
          return AlertDialog(
            backgroundColor: AppColors.getSurface(isDark),
            title: Text(
              isGuest ? 'Cấp quyền khách tạm thời' : 'Thêm thành viên mới',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedRole,
                    dropdownColor: AppColors.getSurface(isDark),
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 14,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Vai trò (RBAC)',
                    ),
                    items: [
                      if (isCurrentOwner)
                        const DropdownMenuItem(
                          value: 'Owner',
                          child: Text('Owner (Chủ hộ toàn quyền)'),
                        ),
                      const DropdownMenuItem(
                        value: 'Admin',
                        child: Text('Admin (Quản trị viên)'),
                      ),
                      const DropdownMenuItem(
                        value: 'Member',
                        child: Text('Member (Thành viên gia đình)'),
                      ),
                      const DropdownMenuItem(
                        value: 'Guest',
                        child: Text('Guest (Khách truy cập có thời hạn)'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedRole = val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(labelText: 'Họ và tên'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(labelText: 'Mật khẩu'),
                  ),
                  if (isGuest) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: durationHours,
                      dropdownColor: AppColors.getSurface(isDark),
                      style: TextStyle(
                        color: AppColors.getTextPrimary(isDark),
                        fontSize: 14,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Thời hạn hiệu lực (Guest)',
                      ),
                      items: const [
                        DropdownMenuItem(value: 2, child: Text('2 giờ')),
                        DropdownMenuItem(value: 6, child: Text('6 giờ')),
                        DropdownMenuItem(value: 12, child: Text('12 giờ')),
                        DropdownMenuItem(
                          value: 24,
                          child: Text('24 giờ (1 ngày)'),
                        ),
                        DropdownMenuItem(
                          value: 72,
                          child: Text('72 giờ (3 ngày)'),
                        ),
                        DropdownMenuItem(
                          value: 168,
                          child: Text('168 giờ (7 ngày)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => durationHours = val);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: cyan,
                  foregroundColor: AppColors.getOnPrimary(isDark),
                ),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final email = emailCtrl.text.trim();
                  final pass = passCtrl.text.trim();
                  if (name.isEmpty || email.isEmpty || pass.isEmpty) {
                    _showSnack(
                      'Vui lòng nhập đầy đủ họ tên, email và mật khẩu!',
                      isError: true,
                    );
                    return;
                  }
                  Navigator.pop(ctx);
                  try {
                    if (isGuest) {
                      await _api.createGuest(
                        fullName: name,
                        email: email,
                        password: pass,
                        durationHours: durationHours,
                      );
                      _showSnack('Đã cấp tài khoản Khách ($durationHours giờ)');
                    } else {
                      await _api.createUser(
                        fullName: name,
                        email: email,
                        password: pass,
                        role: selectedRole,
                      );
                      _showSnack('Đã thêm thành viên $selectedRole');
                    }
                    await _loadUsers();
                  } catch (e) {
                    _showSnack(
                      e.toString().replaceFirst('Exception: ', ''),
                      isError: true,
                    );
                  }
                },
                child: const Text(
                  'Tạo tài khoản',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditUserDialog(JsonMap user, bool isDark) {
    final id = (user['id'] ?? '').toString();
    final nameCtrl = TextEditingController(
      text: (user['full_name'] ?? user['name'] ?? '').toString(),
    );
    final passCtrl = TextEditingController();
    String selectedRole = _normalizeRole(user['role'] ?? user['role_name']);
    bool isActive = user['is_active'] != false;

    final cyan = AppColors.getPrimary(isDark);
    final isCurrentOwner = _api.currentUserRole.toLowerCase() == 'owner';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.getSurface(isDark),
            title: Text(
              'Chỉnh sửa phân quyền',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(labelText: 'Họ và tên'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedRole,
                    dropdownColor: AppColors.getSurface(isDark),
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 14,
                    ),
                    decoration: const InputDecoration(labelText: 'Vai trò'),
                    items: [
                      if (isCurrentOwner || selectedRole == 'Owner')
                        const DropdownMenuItem(
                          value: 'Owner',
                          child: Text('Owner'),
                        ),
                      const DropdownMenuItem(
                        value: 'Admin',
                        child: Text('Admin'),
                      ),
                      const DropdownMenuItem(
                        value: 'Member',
                        child: Text('Member'),
                      ),
                      const DropdownMenuItem(
                        value: 'Guest',
                        child: Text('Guest'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedRole = val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(
                      labelText: 'Mật khẩu mới (để trống nếu giữ nguyên)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Trạng thái kích hoạt',
                      style: TextStyle(
                        color: AppColors.getTextPrimary(isDark),
                        fontSize: 14,
                      ),
                    ),
                    value: isActive,
                    onChanged: (val) => setDialogState(() => isActive = val),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: cyan,
                  foregroundColor: AppColors.getOnPrimary(isDark),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await _api.updateUser(
                      id,
                      fullName: nameCtrl.text.trim(),
                      role: selectedRole,
                      isActive: isActive,
                      password: passCtrl.text.trim().isEmpty
                          ? null
                          : passCtrl.text.trim(),
                    );
                    _showSnack('Đã cập nhật thông tin thành viên');
                    await _loadUsers();
                  } catch (e) {
                    _showSnack(
                      e.toString().replaceFirst('Exception: ', ''),
                      isError: true,
                    );
                  }
                },
                child: const Text(
                  'Lưu',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final cyan = AppColors.getPrimary(isDark);
    final green = AppColors.getPrimary(isDark);
    final amber = AppColors.getTextSecondary(isDark);

    final currentUserId = (_api.currentUser?['id'] ?? '').toString();
    final isCurrentOwner = _api.currentUserRole.toLowerCase() == 'owner';
    final list = _filteredUsers;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.getTextPrimary(isDark),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ).copyWith(color: AppColors.getTextPrimary(isDark)),
        title: const Text('Thành viên'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_add_user',
        backgroundColor: cyan,
        foregroundColor: AppColors.getOnPrimary(isDark),
        onPressed: () => _showCreateAccountDialog(isDark),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text(
          'Thêm tài khoản',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      ),
      body: RefreshIndicator(
        color: cyan,
        onRefresh: _loadUsers,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 95),
          children: [
            // Thanh công cụ Owner: Nhập / Xuất Excel tài khoản
            if (isCurrentOwner) ...[
              GlassCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  gradient: AppColors.getGlass(isDark),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.getBorder(isDark)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.admin_panel_settings, color: amber, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Quyền chủ nhà (${_users.length} tài khoản)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.getTextPrimary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => showUserExcelSheet(
                        context: context,
                        isDark: isDark,
                        api: _api,
                        existingUsers: _users,
                        onSnack: _showSnack,
                        onRefresh: _loadUsers,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.getPrimaryTint(isDark, 0.16),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.getBorder(isDark),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.table_view, size: 14, color: green),
                            const SizedBox(width: 4),
                            Text(
                              'Nhập / xuất Excel',
                              style: TextStyle(
                                color: green,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Bộ lọc theo 4 vai trò RBAC
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['TẤT CẢ', 'Owner', 'Admin', 'Member', 'Guest'].map((
                  role,
                ) {
                  final selected = _selectedRoleFilter == role;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _selectedRoleFilter = role),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.getPrimaryTint(isDark, 0.2)
                              : AppColors.getPanel(isDark),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected
                                ? cyan
                                : AppColors.getBorder(isDark),
                          ),
                        ),
                        child: Text(
                          role == 'TẤT CẢ' ? 'Tất cả' : role,
                          style: TextStyle(
                            color: selected
                                ? cyan
                                : AppColors.getTextSecondary(isDark),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),

            if (_isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: cyan)),
              )
            else if (list.isEmpty)
              GlassCard(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: AppColors.getGlass(isDark),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.getBorder(isDark)),
                ),
                child: Text(
                  'Không có tài khoản nào thuộc nhóm vai trò này.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.getTextSecondary(isDark),
                    fontSize: 13,
                  ),
                ),
              )
            else
              ...list.map((u) {
                final id = (u['id'] ?? '').toString();
                final name = (u['full_name'] ?? u['name'] ?? 'Thành viên')
                    .toString();
                final email = (u['email'] ?? '').toString();
                final role = _normalizeRole(u['role'] ?? u['role_name']);
                final isActive = u['is_active'] != false;
                final expiresAt =
                    (u['expires_at'] ?? u['guest_expires_at'] ?? '').toString();
                final rColor = _roleColor(role, isDark);
                final isSelf = id.isNotEmpty && id == currentUserId;

                return GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: AppColors.getGlass(isDark),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isActive
                          ? rColor.withOpacity(0.35)
                          : AppColors.getDanger(isDark).withOpacity(0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.getTint(
                          isDark,
                          rColor,
                          0.18,
                        ),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'U',
                          style: TextStyle(
                            color: rColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    isSelf ? '$name (Bạn)' : name,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.getTextPrimary(isDark),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.getTint(
                                      isDark,
                                      rColor,
                                      0.16,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    role,
                                    style: TextStyle(
                                      color: rColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              email,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.getTextSecondary(isDark),
                                fontSize: 12,
                              ),
                            ),
                            if (!isActive)
                              Text(
                                'Đã vô hiệu hóa',
                                style: TextStyle(
                                  color: AppColors.getDanger(isDark),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            else if (role == 'Guest' && expiresAt.isNotEmpty)
                              Text(
                                'Hết hạn: $expiresAt',
                                style: TextStyle(color: rColor, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                      if (!isSelf) ...[
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 19),
                          color: AppColors.getTextSecondary(isDark),
                          onPressed: () => _showEditUserDialog(u, isDark),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline,
                            size: 19,
                            color: AppColors.getDanger(isDark),
                          ),
                          onPressed: () async {
                            if (!await _confirmDelete(name, isDark)) return;
                            try {
                              await _api.deleteUser(id);
                              _showSnack('Đã xóa tài khoản $name');
                              await _loadUsers();
                            } catch (e) {
                              _showSnack(
                                e.toString().replaceFirst('Exception: ', ''),
                                isError: true,
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
