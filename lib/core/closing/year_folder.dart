import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../app/l10n.dart';
import '../conti_state.dart';
import '../dates.dart';
import '../invoice/invoicing.dart';
import '../model/crm.dart';
import '../model/entry.dart';
import '../money.dart';
import 'closing_csv.dart';

/// Ein Beleg in der Jahresmappe: Nummer, Buchung und Dateiname.
class FolderReceipt {
  FolderReceipt(this.number, this.entry, this.attachment, this.fileName);

  /// Laufende Belegnummer im Jahr (B001, B002 …), nach Datum.
  final String number;
  final Entry entry;
  final Attachment attachment;
  final String fileName;
}

/// Jahresmappe: alles für den Jahresabschluss in einem ZIP, übersichtlich
/// benannt. Die Dateien im Datenordner bleiben unverändert (sie heissen dort
/// nach ihrer ID, damit zwei Geräte nie denselben Namen vergeben); die Mappe
/// enthält lesbar benannte Kopien.
///
/// ```
/// Jahresabschluss 2026/
///   1 Jahresabschluss 2026.pdf
///   2 Buchungen 2026.csv          (Spalte „Beleg“ = Nummer in 3 Belege)
///   3 Belege/B001 2026-01-08 Ausgabe 36.80 Saiten Musikhaus.pdf
///   4 Rechnungen/RE-2026-0001 Kulturhaus Beispiel.pdf
///   Lies mich.txt
/// ```
class YearFolder {
  YearFolder._();

  /// Für Datei- und Ordnernamen: verbotene Zeichen weg, nicht zu lang.
  static String safeName(String s, {int max = 60}) {
    var x = s.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (x.length > max) x = x.substring(0, max).trim();
    return x;
  }

  /// Belege des Jahres mit Nummer und Dateiname (nach Datum, dann Erfassung).
  static List<FolderReceipt> receipts(ContiState s, int year) {
    final list = s.entries.where((e) => e.year == year && e.attachments.isNotEmpty).toList()
      ..sort((a, b) {
        final d = a.date.compareTo(b.date);
        return d != 0 ? d : a.createdAt.compareTo(b.createdAt);
      });
    final out = <FolderReceipt>[];
    var n = 0;
    for (final e in list) {
      n++;
      final kind = switch (e.kind) {
        EntryKind.income => tr('Einnahme', 'Income'),
        EntryKind.expense => tr('Ausgabe', 'Expense'),
        EntryKind.transfer => tr('Umbuchung', 'Transfer'),
      };
      final text = e.text.isEmpty ? s.categoryLabel(e.categoryId) : e.text;
      final base = 'B${n.toString().padLeft(3, '0')}';
      for (var i = 0; i < e.attachments.length; i++) {
        final a = e.attachments[i];
        final suffix = e.attachments.length > 1 ? '-${String.fromCharCode(97 + i)}' : '';
        final ext = p.extension(a.file).toLowerCase();
        final name = safeName('$base$suffix ${Day.toKey(e.date)} $kind ${Money.forInput(e.amount)} $text', max: 90);
        out.add(FolderReceipt('$base$suffix', e, a, '$name$ext'));
      }
    }
    return out;
  }

  /// Belegnummern pro Buchung (für die Tabelle).
  static Map<String, String> receiptNumbers(ContiState s, int year) {
    final m = <String, List<String>>{};
    for (final r in receipts(s, year)) {
      m.putIfAbsent(r.entry.id, () => []).add(r.number);
    }
    return {for (final e in m.entries) e.key: e.value.join(', ')};
  }

  /// Gestellte Rechnungen und Zahlungserinnerungen des Jahres: (Pfad, Name in der Mappe).
  static List<(String, String)> invoices(ContiState s, int year) {
    final out = <(String, String)>[];
    final orders = s.orders.where((o) => o.invoicedAt?.year == year && o.invoiceNumber.isNotEmpty).toList()
      ..sort((a, b) => a.invoiceNumber.compareTo(b.invoiceNumber));
    for (final Order o in orders) {
      final client = s.client(o.clientId)?.displayName ?? '';
      if (o.invoiceFile.isNotEmpty) {
        out.add((s.dataPath(o.invoiceFile), '${safeName('${o.invoiceNumber} $client', max: 80)}.pdf'));
      }
      for (var i = 1; i <= o.reminders.length; i++) {
        out.add((
          s.dataPath(Invoicing.reminderFile(o, i)),
          '${safeName('${o.invoiceNumber} ${tr('Zahlungserinnerung', 'Payment reminder')} $i $client', max: 80)}.pdf',
        ));
      }
    }
    return out;
  }

  /// Die ganze Mappe als ZIP. [closingPdf]: das Abschluss-PDF.
  static Future<List<int>> buildZip(ContiState s, int year, {required List<int> closingPdf}) async {
    final root = safeName('${tr('Jahresabschluss', 'Annual accounts')} $year ${s.business.displayName}', max: 80);
    final archive = Archive();
    void add(String name, List<int> bytes) => archive.addFile(ArchiveFile.bytes('$root/$name', bytes));

    add('1 ${tr('Jahresabschluss', 'Annual accounts')} $year.pdf', closingPdf);
    add('2 ${tr('Buchungen', 'Entries')} $year.csv', ClosingCsv.bytes(ClosingCsv.entries(s, year, receiptNumbers: receiptNumbers(s, year))));

    final missing = <String>[];
    for (final r in receipts(s, year)) {
      final f = File(s.dataPath(r.attachment.file));
      if (await f.exists()) {
        add('3 ${tr('Belege', 'Receipts')}/${r.fileName}', await f.readAsBytes());
      } else {
        missing.add('${r.number} ${r.attachment.name}');
      }
    }
    for (final (path, name) in invoices(s, year)) {
      final f = File(path);
      if (await f.exists()) add('4 ${tr('Rechnungen', 'Invoices')}/$name', await f.readAsBytes());
    }

    final readme = StringBuffer()
      ..writeln(tr('Jahresabschluss $year', 'Annual accounts $year'))
      ..writeln(s.business.displayName)
      ..writeln()
      ..writeln(tr('1  Jahresabschluss: Einnahmen und Ausgaben, Vermögen, Privatbezüge und -einlagen, Abschreibungen.',
          '1  Annual accounts: income and expenses, assets, private withdrawals and deposits, depreciation.'))
      ..writeln(tr('2  Buchungen: alle Buchungen des Jahres als Tabelle (Excel). Die Spalte „Beleg in der Mappe“ nennt die Nummer in Ordner 3.',
          '2  Entries: all entries of the year as a table (Excel). The column “Receipt in folder” gives the number in folder 3.'))
      ..writeln(tr('3  Belege: Quittungen und Rechnungen zu den Buchungen, nummeriert nach Datum (B001, B002 …).',
          '3  Receipts: receipts and invoices for the entries, numbered by date (B001, B002 …).'))
      ..writeln(tr('4  Rechnungen: gestellte Rechnungen und Zahlungserinnerungen.', '4  Invoices: issued invoices and payment reminders.'));
    if (missing.isNotEmpty) {
      readme
        ..writeln()
        ..writeln(tr('Diese Belege fehlen auf diesem Gerät:', 'These receipts are missing on this device:'));
      for (final m in missing) {
        readme.writeln('  $m');
      }
    }
    readme
      ..writeln()
      ..writeln(tr('Erstellt mit Conti am ${Day.short(Day.today())}.', 'Created with Conti on ${Day.short(Day.today())}.'));
    add(tr('Lies mich.txt', 'Read me.txt'), ClosingCsv.bytes(readme.toString().replaceAll('\n', '\r\n')));

    return ZipEncoder().encode(archive);
  }
}
