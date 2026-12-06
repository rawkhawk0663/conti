import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';

/// Quittungen scannen (nur Android): Der Dokumentenscanner von Google Play
/// erkennt den Rand, zieht das Blatt gerade, schneidet zu und kann mehrere
/// Seiten aufnehmen. Er läuft ganz auf dem Handy. Das Ergebnis ist ein PDF.
class ReceiptScanner {
  ReceiptScanner._();

  static bool get available => Platform.isAndroid;

  /// Scannt und gibt das PDF zurück (null = abgebrochen).
  /// Wirft [ScannerUnavailable], wenn der Scanner auf dem Gerät fehlt.
  static Future<List<int>?> scanPdf() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.pdf},
        pageLimit: 10,
        mode: ScannerMode.full,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final path = result.pdf?.uri;
      if (path == null || path.isEmpty) return null;
      final file = File(path.startsWith('file://') ? Uri.parse(path).toFilePath() : path);
      final bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}
      return bytes;
    } on PlatformException catch (e) {
      // Abbrechen meldet der Scanner als Fehler.
      if ('${e.message}'.toLowerCase().contains('cancel')) return null;
      throw ScannerUnavailable('${e.message}');
    } finally {
      try {
        await scanner.close();
      } catch (_) {}
    }
  }
}

class ScannerUnavailable implements Exception {
  ScannerUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'Scanner nicht verfügbar: $reason';
}
