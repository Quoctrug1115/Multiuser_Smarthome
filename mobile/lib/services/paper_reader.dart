import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../utils/exam_paper.dart';

/// Đọc chữ trên ảnh ngay trong điện thoại, không gửi ảnh đi đâu.
class PaperReader {
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<List<PaperLine>> read(String path) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(InputImage.fromFilePath(path));
      return [
        for (final block in text.blocks)
          for (final line in block.lines)
            PaperLine(
              line.text,
              line.boundingBox.left,
              line.boundingBox.top,
              line.boundingBox.right,
              line.boundingBox.bottom,
            ),
      ];
    } finally {
      await recognizer.close();
    }
  }
}
