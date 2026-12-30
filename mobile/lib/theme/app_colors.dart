import 'package:flutter/material.dart';

/// Bảng màu theo vai trò, dùng chung giá trị với giao diện web.
/// Màu "live" chỉ dùng cho trạng thái ĐANG BẬT: hổ phách ở giao diện sáng,
/// trắng và xanh tím nhạt ở giao diện xanh.
class AppColors {
  // Tối
  static const Color darkBackground = Color(0x1FFFFFFF);
  static const Color darkSurface = Color(0xFF2C4F82);
  static const Color darkSurfaceLight = Color(0xFF244371);
  static const Color darkBorder = Color(0x4DDCEBFF);
  static const Color darkTextPrimary = Color(0xFFFFFFFF);
  static const Color darkTextSecondary = Color(0xFFE9F1FB);

  // Sáng
  static const Color lightBackground = Color(0xFFEDF1EF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceLight = Color(0xFFF4F7F5);
  static const Color lightBorder = Color(0xFFD3DCD9);
  static const Color lightTextPrimary = Color(0xFF172625);
  static const Color lightTextSecondary = Color(0xFF526462);

  // Nền thông báo (SnackBar): đậm, chữ trắng, dùng được ở cả hai giao diện
  static const Color secondary = Color(0xFF0E5E5A);
  static const Color accent = Color(0xFFB3372F);

  static Color getBackground(bool isDark) =>
      isDark ? darkBackground : lightBackground;
  static Color getSurface(bool isDark) => isDark ? darkSurface : lightSurface;
  static Color getSurfaceLight(bool isDark) =>
      isDark ? darkSurfaceLight : lightSurfaceLight;
  static Color getBorder(bool isDark) => isDark ? darkBorder : lightBorder;
  static Color getTextPrimary(bool isDark) =>
      isDark ? darkTextPrimary : lightTextPrimary;
  static Color getTextSecondary(bool isDark) =>
      isDark ? darkTextSecondary : lightTextSecondary;

  /// Viền ô nhập, nút phụ, công tắc đang tắt.
  static Color getControl(bool isDark) =>
      isDark ? const Color(0xFF9AB6DA) : const Color(0xFF7C8F8B);

  /// Thao tác chính và mục đang chọn.
  static Color getPrimary(bool isDark) =>
      isDark ? const Color(0xFFE2EEFF) : const Color(0xFF0E5E5A);
  static Color getOnPrimary(bool isDark) =>
      isDark ? const Color(0xFF1B3A66) : Colors.white;
  static Color getPrimarySoft(bool isDark) =>
      isDark ? const Color(0xFF3F6AA5) : const Color(0xFFDCEBE8);

  /// Nền nhạt sau chữ màu chính. Giao diện tối dùng màu đặc để chữ luôn đủ
  /// tương phản, kể cả khi nằm trực tiếp trên nền chuyển màu.
  static Color getPrimaryTint(bool isDark, double lightOpacity) =>
      getTint(isDark, getPrimary(isDark), lightOpacity);

  /// Như [getPrimaryTint] nhưng cho màu chữ [color] bất kỳ.
  static Color getTint(bool isDark, Color color, double lightOpacity) {
    if (!isDark) return color.withOpacity(lightOpacity);
    return color == getDanger(isDark)
        ? const Color(0xFF7A3040)
        : getPrimarySoft(isDark);
  }

  /// Lỗi, cảnh báo, xóa.
  static Color getDanger(bool isDark) =>
      isDark ? const Color(0xFFFFCDC8) : const Color(0xFFB3372F);
  static Color getOnDanger(bool isDark) =>
      isDark ? const Color(0xFF4A1210) : Colors.white;

  /// Cột và đường trong biểu đồ.
  static Color getChart(bool isDark) =>
      isDark ? const Color(0xFF62CFC0) : const Color(0xFF008B7C);

  /// Đường thứ hai trong biểu đồ có hai đường.
  static Color getChart2(bool isDark) =>
      isDark ? const Color(0xFFA3B1FF) : const Color(0xFF5B6FD0);

  /// Thiết bị đang bật.
  static Color getOnLive(bool isDark) =>
      isDark ? const Color(0xFF1D3F86) : const Color(0xFF172625);
  static Color getLive(bool isDark) =>
      isDark ? const Color(0xFFC6D2FF) : const Color(0xFFF0B03A);
  static Color getLiveLine(bool isDark) =>
      isDark ? const Color(0xBFD6E0FF) : const Color(0xFFD99A22);
  static Color getLiveInk(bool isDark) =>
      isDark ? const Color(0xFFE6ECFF) : const Color(0xFF6B4700);

  /// Mặt kính một màu, cho ô tìm kiếm, nút lọc và thanh điều hướng.
  static Color getPanel(bool isDark) =>
      isDark ? const Color(0x5782AFEB) : lightSurface;

  /// Mục đang chọn trên thanh điều hướng.
  static Color getNavOn(bool isDark) =>
      isDark ? const Color(0x6178BEFF) : const Color(0xFF0E5E5A);

  /// Vòng tròn biểu tượng.
  static Color getOrb(bool isDark) =>
      isDark ? const Color(0x24FFFFFF) : lightBackground;
  static Color getOrbInk(bool isDark) =>
      isDark ? Colors.white : const Color(0xFF0E5E5A);
  static Color getOrbOn(bool isDark) => isDark ? Colors.white : getLive(isDark);

  /// Mặt thẻ: kính mờ trên nền xanh, trắng ở giao diện sáng.
  static LinearGradient getGlass(bool isDark, {bool on = false}) {
    final colors = isDark
        ? (on
              ? const [Color(0x8F82AFFF), Color(0x85467DF0)]
              : const [Color(0x57AACDFF), Color(0x47649BEB)])
        : (on
              ? const [Color(0xFFFDF0D2), Color(0xFFFDF0D2)]
              : const [lightSurface, lightSurface]);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0, 0.6],
      colors: colors,
    );
  }

  /// Thẻ bo tròn lớn; [on] là thiết bị đang bật.
  static BoxDecoration getCard(bool isDark, {bool on = false}) => BoxDecoration(
    gradient: getGlass(isDark, on: on),
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: on ? getLiveLine(isDark) : getBorder(isDark)),
  );

  /// Nền trang: giao diện tối dùng ảnh (phủ lớp tối để chữ rõ), giao diện
  /// sáng một màu.
  static BoxDecoration getPage(bool isDark) => isDark
      ? const BoxDecoration(
          color: Color(0xFF060A12),
          image: DecorationImage(
            image: AssetImage('assets/images/dark-bg.jpg'),
            fit: BoxFit.cover,
            colorFilter: ColorFilter.mode(Color(0x73060E1E), BlendMode.srcATop),
          ),
        )
      : const BoxDecoration(color: lightBackground);
}
