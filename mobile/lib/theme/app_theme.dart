import 'package:flutter/material.dart';

import 'app_colors.dart';

/// ThemeData sáng / tối: nút, ô nhập, hộp thoại, công tắc lấy kiểu từ đây.
ThemeData buildAppTheme(bool isDark) {
  final primary = AppColors.getPrimary(isDark);
  final onPrimary = AppColors.getOnPrimary(isDark);
  final surface = AppColors.getSurface(isDark);
  final text = AppColors.getTextPrimary(isDark);
  final muted = AppColors.getTextSecondary(isDark);
  final line = AppColors.getBorder(isDark);
  final control = AppColors.getControl(isDark);
  final danger = AppColors.getDanger(isDark);

  const buttonText = TextStyle(
    fontFamily: 'BeVietnamPro',
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );
  const buttonShape = StadiumBorder();
  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    brightness: isDark ? Brightness.dark : Brightness.light,
    fontFamily: 'BeVietnamPro',
    // Bỏ giãn chữ mặc định của Material 3: dấu tiếng Việt dễ đọc hơn khi chữ khít
    typography: Typography.material2021(
      englishLike: Typography.englishLike2021.apply(letterSpacingFactor: 0),
      dense: Typography.dense2021.apply(letterSpacingFactor: 0),
      tall: Typography.tall2021.apply(letterSpacingFactor: 0),
    ),
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: AppColors.secondary,
          brightness: isDark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          secondary: primary,
          onSecondary: onPrimary,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: muted,
          outline: control,
          outlineVariant: line,
          error: danger,
          onError: AppColors.getOnDanger(isDark),
        ),
    scaffoldBackgroundColor: isDark
        ? const Color(0xFF060A12)
        : AppColors.lightBackground,
    dividerTheme: DividerThemeData(color: line, thickness: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: surface,
      hourMinuteColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? primary
            : AppColors.getSurfaceLight(isDark),
      ),
      hourMinuteTextColor: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected) ? onPrimary : text,
      ),
      dialBackgroundColor: AppColors.getSurfaceLight(isDark),
      entryModeIconColor: text,
    ),
    snackBarTheme: const SnackBarThemeData(
      contentTextStyle: TextStyle(
        fontFamily: 'BeVietnamPro',
        color: Colors.white,
        fontSize: 14,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      labelStyle: TextStyle(color: muted, fontSize: 14),
      // Nhãn nổi bị Flutter thu còn 75%, nên 16 sẽ hiện thành 12
      floatingLabelStyle: TextStyle(color: muted, fontSize: 16),
      hintStyle: TextStyle(color: muted, fontSize: 14),
      border: fieldBorder(control),
      enabledBorder: fieldBorder(control),
      focusedBorder: fieldBorder(primary, 2),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 0,
        minimumSize: const Size(0, 44),
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        foregroundColor: text,
        selectedForegroundColor: onPrimary,
        selectedBackgroundColor: primary,
        side: BorderSide(color: control),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: primary,
        side: BorderSide(color: control),
        minimumSize: const Size(0, 44),
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primary,
        textStyle: buttonText,
        shape: buttonShape,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: onPrimary,
      elevation: 2,
      extendedSizeConstraints: const BoxConstraints.tightFor(height: 48),
      shape: const StadiumBorder(),
    ),
    // Công tắc bật dùng màu "đang bật", giống ô thiết bị
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.getOnLive(isDark)
            : control,
      ),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (!states.contains(WidgetState.selected)) {
          return AppColors.getSurfaceLight(isDark);
        }
        final live = AppColors.getLive(isDark);
        return states.contains(WidgetState.disabled)
            ? live.withValues(alpha: 0.4)
            : live;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.getLiveLine(isDark)
            : control,
      ),
    ),
  );
}
