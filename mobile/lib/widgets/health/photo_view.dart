import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Ảnh thu nhỏ của tờ giấy; chạm vào để xem cả trang và phóng to.
class PhotoThumbnail extends StatelessWidget {
  final Uint8List bytes;
  final double height;

  const PhotoThumbnail({super.key, required this.bytes, required this.height});

  void _open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Giấy khám', style: TextStyle(fontSize: 16)),
        ),
        body: InteractiveViewer(
          maxScale: 8,
          child: Center(child: Image.memory(bytes, errorBuilder: _broken)),
        ),
      ),
    ),
  );

  static Widget _broken(BuildContext _, Object _, StackTrace? _) =>
      const Center(child: Text('Không hiện được ảnh này'));

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Phóng to ảnh giấy khám',
    child: InkWell(
      onTap: () => _open(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.memory(
          bytes,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          errorBuilder: _broken,
        ),
      ),
    ),
  );
}
