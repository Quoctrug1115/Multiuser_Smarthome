import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isLoginMode = true;
  bool _isLoading = false;
  bool _obscurePassword = true;

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  Future<void> _submitForm() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showMessage('Vui lòng nhập đầy đủ Email và Mật khẩu!', isError: true);
      return;
    }

    if (!_isLoginMode) {
      if (_nameController.text.trim().isEmpty) {
        _showMessage('Vui lòng nhập Họ và Tên!', isError: true);
        return;
      }
      if (password != _confirmPasswordController.text.trim()) {
        _showMessage('Mật khẩu xác nhận không khớp!', isError: true);
        return;
      }
    }

    setState(() => _isLoading = true);
    final api = ApiService();

    try {
      if (_isLoginMode) {
        await api.login(email, password);
        WebSocketService().connect(api.wsUrl);
        if (!mounted) return;
        // Thông báo của phiên cũ không được theo sang trang chính
        ScaffoldMessenger.of(context).clearSnackBars();
        Navigator.pushReplacementNamed(context, '/main');
      } else {
        await api.register(_nameController.text.trim(), email, password);
        if (!mounted) return;
        _showMessage(
          'Đăng ký tài khoản Chủ nhà thành công! Vui lòng đăng nhập.',
        );
        setState(() {
          _isLoginMode = true;
          _passwordController.clear();
          _confirmPasswordController.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        _showMessage(
          e.toString().replaceFirst('Exception: ', ''),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.accent : AppColors.secondary,
      ),
    );
  }

  void _showForgotPasswordSheet(bool isDark) {
    final resetEmailCtrl = TextEditingController(
      text: _emailController.text.trim(),
    );
    final otpCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmNewPassCtrl = TextEditingController();

    int step = 1;
    bool submitting = false;
    bool obscureNewPass = true;
    String? infoBanner;
    String? errorBanner;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getSurface(isDark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;

            Future<void> handleSendOtp() async {
              final email = resetEmailCtrl.text.trim();
              if (email.isEmpty || !email.contains('@')) {
                setSheetState(() {
                  errorBanner = 'Vui lòng nhập email hợp lệ.';
                  infoBanner = null;
                });
                return;
              }

              setSheetState(() {
                submitting = true;
                errorBanner = null;
              });

              try {
                final res = await ApiService().forgotPassword(email);
                final msg = res['message']?.toString() ?? 'Mã OTP đã được tạo.';
                final devOtp = res['dev_otp']?.toString();

                setSheetState(() {
                  step = 2;
                  infoBanner = devOtp != null && devOtp.isNotEmpty
                      ? '$msg (Mã OTP kiểm thử: $devOtp)'
                      : '$msg Vui lòng nhập mã OTP 6 số.';
                });
              } catch (e) {
                setSheetState(() {
                  errorBanner = e.toString().replaceFirst('Exception: ', '');
                });
              } finally {
                setSheetState(() => submitting = false);
              }
            }

            Future<void> handleResetPassword() async {
              final email = resetEmailCtrl.text.trim();
              final otp = otpCtrl.text.trim();
              final newPass = newPassCtrl.text.trim();
              final confirmPass = confirmNewPassCtrl.text.trim();

              if (otp.length != 6) {
                setSheetState(() {
                  errorBanner = 'Mã OTP phải gồm đúng 6 chữ số.';
                });
                return;
              }
              if (newPass.length < 6) {
                setSheetState(() {
                  errorBanner = 'Mật khẩu mới phải có ít nhất 6 ký tự.';
                });
                return;
              }
              if (newPass != confirmPass) {
                setSheetState(() {
                  errorBanner = 'Mật khẩu xác nhận không khớp.';
                });
                return;
              }

              setSheetState(() {
                submitting = true;
                errorBanner = null;
              });

              try {
                final successMsg = await ApiService().resetPassword(
                  email: email,
                  otp: otp,
                  newPassword: newPass,
                );
                if (!mounted) return;
                Navigator.pop(ctx);
                _emailController.text = email;
                _passwordController.clear();
                _showMessage(successMsg);
              } catch (e) {
                setSheetState(() {
                  errorBanner = e.toString().replaceFirst('Exception: ', '');
                });
              } finally {
                setSheetState(() => submitting = false);
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Khôi phục mật khẩu',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close,
                            color: AppColors.getTextSecondary(isDark),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    Text(
                      step == 1
                          ? 'Bước 1/2: Nhập email tài khoản để nhận mã xác nhận OTP.'
                          : 'Bước 2/2: Nhập mã OTP 6 số và đặt mật khẩu mới.',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildTextField(
                      controller: resetEmailCtrl,
                      label: 'Email tài khoản',
                      icon: Icons.email_outlined,
                      isDark: isDark,
                    ),
                    if (step == 2) ...[
                      const SizedBox(height: 12),
                      _buildTextField(
                        controller: otpCtrl,
                        label: 'Mã OTP (6 chữ số)',
                        icon: Icons.pin_outlined,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 12),
                      _buildTextField(
                        controller: newPassCtrl,
                        label: 'Mật khẩu mới',
                        icon: Icons.lock_outline,
                        isDark: isDark,
                        obscureText: obscureNewPass,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureNewPass
                                ? Icons.visibility_off
                                : Icons.visibility,
                            color: AppColors.getTextSecondary(isDark),
                            size: 18,
                          ),
                          onPressed: () => setSheetState(
                            () => obscureNewPass = !obscureNewPass,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildTextField(
                        controller: confirmNewPassCtrl,
                        label: 'Xác nhận mật khẩu mới',
                        icon: Icons.lock_reset,
                        isDark: isDark,
                        obscureText: obscureNewPass,
                      ),
                    ],
                    if (infoBanner != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.getPrimaryTint(isDark, 0.15),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.getPrimary(isDark)
                                .withOpacity(0.4),
                          ),
                        ),
                        child: Text(
                          infoBanner!,
                          style: TextStyle(
                            color: AppColors.getPrimary(isDark),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                    if (errorBanner != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.getTint(
                            isDark,
                            AppColors.getDanger(isDark),
                            0.15,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.getDanger(isDark).withOpacity(0.4),
                          ),
                        ),
                        child: Text(
                          errorBanner!,
                          style: TextStyle(
                            color: AppColors.getDanger(isDark),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton(
                        onPressed: submitting
                            ? null
                            : (step == 1 ? handleSendOtp : handleResetPassword),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.getPrimary(isDark),
                          foregroundColor: AppColors.getOnPrimary(isDark),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: submitting
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: AppColors.getOnPrimary(isDark),
                                ),
                              )
                            : Text(
                                step == 1
                                    ? 'Gửi mã xác nhận (OTP)'
                                    : 'Đặt lại mật khẩu',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    if (step == 2)
                      Center(
                        child: TextButton(
                          onPressed: submitting
                              ? null
                              : () => setSheetState(() {
                                  step = 1;
                                  errorBanner = null;
                                }),
                          child: Text(
                            'Gửi lại mã hoặc đổi email',
                            style: TextStyle(
                              color: AppColors.getTextSecondary(isDark),
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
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
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 12.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: AppColors.getGlass(isDark),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.getBorder(isDark)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.getPrimarySoft(isDark),
                    ),
                    child: Icon(
                      Icons.hub,
                      size: 42,
                      color: AppColors.getPrimary(isDark),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Smart Home',
                    style: TextStyle(
                      color: isDark
                          ? AppColors.getPrimary(isDark)
                          : AppColors.getTextPrimary(isDark),
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isLoginMode
                        ? 'Xin chào'
                        : 'Đăng ký tài khoản Chủ nhà (Owner) mới',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(isDark),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.getBackground(isDark),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.getBorder(isDark)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildModeTab(
                            'Đăng nhập',
                            _isLoginMode,
                            isDark,
                            () => setState(() => _isLoginMode = true),
                          ),
                        ),
                        Expanded(
                          child: _buildModeTab(
                            'Đăng ký',
                            !_isLoginMode,
                            isDark,
                            () => setState(() => _isLoginMode = false),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (!_isLoginMode) ...[
                    _buildTextField(
                      controller: _nameController,
                      label: 'Họ và tên',
                      icon: Icons.badge_outlined,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 14),
                  ],
                  _buildTextField(
                    controller: _emailController,
                    label: 'Email đăng nhập',
                    icon: Icons.email_outlined,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 14),
                  _buildTextField(
                    controller: _passwordController,
                    label: 'Mật khẩu',
                    icon: Icons.lock_outline,
                    isDark: isDark,
                    obscureText: _obscurePassword,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off
                            : Icons.visibility,
                        color: AppColors.getTextSecondary(isDark),
                        size: 18,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  if (_isLoginMode)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _isLoading
                            ? null
                            : () => _showForgotPasswordSheet(isDark),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                        ),
                        child: Text(
                          'Quên mật khẩu?',
                          style: TextStyle(
                            color: AppColors.getPrimary(isDark),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (!_isLoginMode) ...[
                    const SizedBox(height: 14),
                    _buildTextField(
                      controller: _confirmPasswordController,
                      label: 'Xác nhận mật khẩu',
                      icon: Icons.lock_reset,
                      isDark: isDark,
                      obscureText: _obscurePassword,
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _submitForm,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.getPrimary(isDark),
                        foregroundColor: AppColors.getOnPrimary(isDark),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _isLoading
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.getOnPrimary(isDark),
                              ),
                            )
                          : Text(
                              _isLoginMode
                                  ? 'Truy cập hệ thống'
                                  : 'Tạo tài khoản',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeTab(
    String title,
    bool active,
    bool isDark,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? AppColors.getPrimary(isDark) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            color: active
                ? AppColors.getOnPrimary(isDark)
                : AppColors.getTextSecondary(isDark),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required bool isDark,
    bool obscureText = false,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      style: TextStyle(color: AppColors.getTextPrimary(isDark), fontSize: 15),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.getPrimary(isDark), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: AppColors.getBackground(isDark),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.getControl(isDark)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: AppColors.getPrimary(isDark),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}
