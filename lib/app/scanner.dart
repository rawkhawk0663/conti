import 'dart:io';

import 'package:flutter/services.dart';

/// Quittungen scannen (nur Android): Der Dokumentenscanner von Google Play
/// erkennt den Rand, zieht das Blatt gerade, schneidet zu und kann mehrere
/// Seiten aufnehmen. Er läuft auf dem Handy. Das Ergebnis ist ein PDF.
/// Gestartet wird er in `MainActivity.kt` (Kanal „conti/scanner“); dort wird
/// das Scanner-Modul bei Bedarf zuerst geladen.
class ReceiptScanner {
  ReceiptScanner._();

  static const _channel = MethodChannel('conti/scanner');

  static bool get available => Platform.isAndroid;

  /// Scannt und gibt das PDF zurück (null = abgebrochen).
  /// Wirft [ScannerUnavailable] mit dem Grund, wenn es nicht geht.
  static Future<List<int>?> scanPdf() async {
    try {
      final path = await _channel.invokeMethod<String>('scan');
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      final bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}
      return bytes;
    } on PlatformException catch (e) {
      // Ohne Meldung: erste Zeile der Fehlerspur zeigt, wo es klemmt.
      final detail = e.message ?? '${e.details ?? ''}'.split('\n').where((l) => l.trim().isNotEmpty).take(2).join(' / ');
      throw ScannerUnavailable('${e.code}: $detail');
    } on MissingPluginException {
      throw ScannerUnavailable('nicht eingebaut');
    }
  }
}

class ScannerUnavailable implements Exception {
  ScannerUnavailable(this.reason);
  final String reason;

  @override
  String toString() => 'Scanner nicht verfügbar: $reason';
}
