import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/invoice/invoicing.dart';

/// Wie die E-Mail übergeben wurde.
enum MailOutcome {
  /// Mailprogramm mit Anhang geöffnet (Android).
  withAttachment,

  /// Mailprogramm ohne Anhang geöffnet, das PDF liegt im Explorer bereit (Computer).
  attachByHand,

  /// Kein Mailprogramm gefunden: Text ist in der Zwischenablage, das PDF liegt bereit.
  noMailApp,
}

/// E-Mail im Standard-Mailprogramm vorbereiten. Conti verschickt nichts
/// selbst, man prüft den Entwurf und sendet ihn im Mailprogramm.
///
/// - Android: Entwurf mit Empfänger, Betreff, Text und PDF-Anhang
///   (`MainActivity.kt`, Kanal `conti/mail`).
/// - Windows/Linux: Ein Anhang lässt sich einem Mailprogramm von aussen nicht
///   zuverlässig mitgeben. Darum öffnet sich der Entwurf über einen
///   `mailto:`-Link, das PDF liegt im Explorer markiert bereit, und der Text
///   steht zusätzlich in der Zwischenablage.
class Mailer {
  Mailer._();

  static const _channel = MethodChannel('conti/mail');

  /// PDF unter einem lesbaren Namen in einen Zwischenordner kopieren
  /// (das Original im Datenordner bleibt unberührt).
  static Future<File?> _copy(MailDraft d) async {
    final f = d.file;
    if (f == null) return null;
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'mail'));
    await dir.create(recursive: true);
    final name = d.fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
    return f.copy(p.join(dir.path, name));
  }

  /// `mailto:`-Adresse mit Betreff und Text (Leerzeichen als %20, nicht als +).
  static Uri mailtoUri(MailDraft d) {
    String enc(String s) => Uri.encodeComponent(s.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
    return Uri.parse('mailto:${Uri.encodeComponent(d.to).replaceAll('%40', '@')}?subject=${enc(d.subject)}&body=${enc(d.body)}');
  }

  /// Bereitet die E-Mail vor. [onAttachment] bekommt die Kopie des PDFs
  /// (für das Kärtchen zum Hineinziehen am Computer).
  static Future<MailOutcome> compose(MailDraft d, {void Function(File file)? onAttachment}) async {
    final file = await _copy(d);
    if (file != null) onAttachment?.call(file);
    if (Platform.isAndroid) {
      final ok = await _channel.invokeMethod<bool>('compose', {
        'to': d.to,
        'subject': d.subject,
        'body': d.body,
        'path': file?.path,
      });
      return ok == true ? MailOutcome.withAttachment : MailOutcome.noMailApp;
    }
    // Computer: Text auch in die Zwischenablage, falls das Mailprogramm ihn nicht übernimmt.
    await Clipboard.setData(ClipboardData(text: d.body));
    var opened = false;
    try {
      opened = await launchUrl(mailtoUri(d));
    } catch (_) {
      opened = false;
    }
    // Unter Windows zieht man das PDF aus dem Kärtchen in Conti; sonst im Dateimanager zeigen.
    if (file != null && !Platform.isWindows) await reveal(file.path);
    return opened ? MailOutcome.attachByHand : MailOutcome.noMailApp;
  }

  static const _drag = MethodChannel('conti/drag');

  /// Kann man Dateien aus Conti in andere Programme ziehen? (Windows)
  static bool get canDragOut => Platform.isWindows;

  /// Ziehen einer Datei starten (solange die Maustaste gedrückt ist).
  static Future<bool> dragOut(String path) async {
    try {
      return await _drag.invokeMethod<bool>('dragFile', path) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Datei im Explorer (bzw. Dateimanager) zeigen.
  static Future<void> reveal(String path) async {
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,', path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', ['-R', path]);
      } else {
        await Process.start('xdg-open', [p.dirname(path)]);
      }
    } catch (_) {}
  }
}
