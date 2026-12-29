import 'dart:ui';

import 'package:flutter/material.dart';

/// Làm nhòe ảnh nền phía sau một thẻ kính. Giao diện sáng dùng thẻ trắng đặc
/// nên bỏ qua để đỡ tốn máy.
class GlassBlur extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;

  const GlassBlur({super.key, required this.borderRadius, required this.child});

  /// Nhòe rồi phủ tối nhẹ, để chữ vẫn rõ khi thẻ nằm trên chỗ chói của ảnh.
  static final _filter = ImageFilter.compose(
    outer: const ColorFilter.mode(Color(0x59060E1E), BlendMode.srcATop),
    inner: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
  );

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).brightness == Brightness.light) return child;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter.grouped(filter: _filter, child: child),
    );
  }
}

/// Thẻ kính mờ: dùng như [Container], thêm lớp nhòe phía sau.
class GlassCard extends StatelessWidget {
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final BoxDecoration decoration;
  final Widget child;

  const GlassCard({
    super.key,
    this.margin,
    this.padding,
    this.width,
    required this.decoration,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: GlassBlur(
        borderRadius: decoration.borderRadius! as BorderRadius,
        child: Container(
          width: width,
          padding: padding,
          decoration: decoration,
          child: child,
        ),
      ),
    );
  }
}
