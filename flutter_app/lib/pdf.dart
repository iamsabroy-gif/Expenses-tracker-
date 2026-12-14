// Port of PdfTextExtractor.kt.
import 'dart:isolate';
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

class PasswordRequiredException implements Exception {}

class IncorrectPasswordException implements Exception {}

bool isPdfEncrypted(Uint8List bytes) {
  try {
    PdfDocument(inputBytes: bytes).dispose();
    return false;
  } on ArgumentError catch (e) {
    return _isPasswordError(e);
  } catch (_) {
    return false;
  }
}

bool _isPasswordError(ArgumentError e) => '${e.message}'.toLowerCase().contains('password');

/// Runs off the UI thread; large statements can take a while.
Future<String> extractTextFromPdf(Uint8List bytes, String? password) => Isolate.run(() {
      final PdfDocument doc;
      try {
        doc = PdfDocument(inputBytes: bytes, password: password);
      } on ArgumentError catch (e) {
        if (!_isPasswordError(e)) rethrow;
        throw (password ?? '').isEmpty ? PasswordRequiredException() : IncorrectPasswordException();
      }
      try {
        return PdfTextExtractor(doc).extractText();
      } finally {
        doc.dispose();
      }
    });
