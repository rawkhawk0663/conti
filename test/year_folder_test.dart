import 'dart:io';

import 'package:archive/archive.dart';
import 'package:conti/app/l10n.dart';
import 'package:conti/core/closing/closing_pdf.dart';
import 'package:conti/core/closing/year_folder.dart';
import 'package:conti/core/conti_state.dart';
import 'package:conti/core/invoice/invoice_pdf.dart';
import 'package:conti/core/invoice/invoicing.dart';
import 'package:conti/core/model/account.dart';
import 'package:conti/core/model/business.dart';
import 'package:conti/core/model/category.dart';
import 'package:conti/core/model/closing.dart';
import 'package:conti/core/model/crm.dart';
import 'package:conti/core/model/entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Erfundene Quittung als kleines PDF (für das Beispiel).
Future<List<int>> _receipt(String shop, String item, int rappen, DateTime d) async {
  final f = await PdfFonts.load();
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: f.sans, bold: f.sansBold));
  final chf = '${rappen ~/ 100}.${(rappen % 100).toString().padLeft(2, '0')}';
  doc.addPage(
    pw.Page(
      pageFormat: const PdfPageFormat(80 * PdfPageFormat.mm, 120 * PdfPageFormat.mm, marginAll: 6 * PdfPageFormat.mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(shop, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.Text('Beispielstrasse 1, 6000 Luzern', style: const pw.TextStyle(fontSize: 8)),
          pw.SizedBox(height: 10),
          pw.Text('Quittung  ${d.day}.${d.month}.${d.year}', style: const pw.TextStyle(fontSize: 9)),
          pw.Divider(),
          pw.Row(children: [pw.Expanded(child: pw.Text(item, style: const pw.TextStyle(fontSize: 10))), pw.Text(chf)]),
          pw.Divider(),
          pw.Row(children: [pw.Expanded(child: pw.Text('Total CHF', style: pw.TextStyle(fontWeight: pw.FontWeight.bold))), pw.Text(chf)]),
          pw.SizedBox(height: 10),
          pw.Text('Erfundenes Beispiel', style: const pw.TextStyle(fontSize: 7)),
        ],
      ),
    ),
  );
  return doc.save();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Jahresmappe mit Beispieljahr', () async {
    final dir = await Directory.systemTemp.createTemp('conti-mappe-');
    final s = ContiState(dir.path);
    await s.load();
    L10n.language.value = AppLanguage.de;
    await s.mergeIn(categories: DefaultCategories.build(english: false));
    await s.finishSetup();
    const y = 2026;
    await s.saveBusiness(
      Business(
        ownerName: 'Max Beispiel',
        companyName: 'Beispiel Musik',
        street: 'Musterweg',
        houseNumber: '3',
        zip: '6000',
        city: 'Luzern',
        canton: 'LU',
        mainOccupation: false,
        iban: 'CH93 0076 2011 6238 5295 7',
        email: 'max@example.com',
        invoice: InvoiceSettings(invoicePrefix: 'RE-'),
      ),
    );
    await s.saveAccount(Account(id: 'bank', name: 'Beispielbank', opening: 820000, openingDate: DateTime(y, 1, 1)));
    await s.saveAccount(Account(id: 'cash', name: 'Bargeld', type: AccountType.cash, opening: 20000, openingDate: DateTime(y, 1, 1)));
    await s.saveClient(Client(id: 'k1', company: 'Kulturhaus Beispiel', street: 'Seeweg', houseNumber: '5', zip: '6003', city: 'Luzern', email: 'info@example.com'));
    await s.saveClient(Client(id: 'k2', firstName: 'Lea', lastName: 'Probst', street: 'Bergstrasse', houseNumber: '8', zip: '6005', city: 'Luzern'));
    await s.saveClient(Client(id: 'k3', company: 'Jazzclub Beispiel', street: 'Altstadt', houseNumber: '2', zip: '6004', city: 'Luzern'));

    var n = 0;
    Future<void> entry(DateTime d, EntryKind k, int amount, String text, String cat,
        {String acc = 'bank', String? shop, Map<String, dynamic>? asset}) async {
      n++;
      final atts = <Attachment>[];
      if (shop != null) {
        atts.add(await s.addAttachmentBytes(bytes: await _receipt(shop, text, amount, d), name: 'IMG_${4000 + n}.pdf', year: d.year));
      }
      await s.saveEntry(Entry(id: 'e$n', date: d, kind: k, amount: amount, text: text, accountId: acc, categoryId: cat, attachments: atts, asset: asset));
    }

    // Einnahmen ohne Rechnung (Unterricht bar oder per TWINT, kleine Gagen).
    for (var m = 1; m <= 11; m++) {
      await entry(DateTime(y, m, 28), EntryKind.income, 185000, 'Unterricht ${['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov'][m - 1]}', 'cat-in-teaching');
    }
    await entry(DateTime(y, 6, 21), EntryKind.income, 35000, 'Gage Fête de la Musique', 'cat-in-gigs', acc: 'cash');
    // Ausgaben mit Quittungen.
    await entry(DateTime(y, 1, 8), EntryKind.expense, 3680, 'Saiten', 'cat-ex-material', shop: 'Musikhaus Beispiel', acc: 'cash');
    await entry(DateTime(y, 2, 2), EntryKind.expense, 12900, 'Notenbücher', 'cat-ex-material', shop: 'Notenladen Beispiel');
    await entry(DateTime(y, 3, 14), EntryKind.expense, 89000, 'Verstärker 50 Watt', 'cat-ex-equipment',
        shop: 'Musikhaus Beispiel', asset: AssetInfo(name: 'Verstärker', type: AssetType.machine).toJson());
    await entry(DateTime(y, 4, 1), EntryKind.expense, 60000, 'Raummiete Übungsraum Q2', 'cat-ex-rent', shop: 'Raumvermietung Beispiel');
    await entry(DateTime(y, 5, 12), EntryKind.expense, 2460, 'Zug nach Bern (Gig)', 'cat-ex-travel', shop: 'Bahn Beispiel', acc: 'cash');
    await entry(DateTime(y, 7, 3), EntryKind.expense, 8900, 'Notensatz-Software Jahresabo', 'cat-ex-it', shop: 'Software Beispiel');
    await entry(DateTime(y, 9, 15), EntryKind.expense, 45000, 'Workshop Jazz-Harmonik', 'cat-ex-training', shop: 'Musikschule Beispiel');
    for (var m = 1; m <= 11; m++) {
      await entry(DateTime(y, m, 16), EntryKind.expense, 4500, 'Handy-Abo', 'cat-ex-phone');
    }
    // Privatbezug.
    await entry(DateTime(y, 8, 31), EntryKind.expense, 1200000, 'Bezug fürs Private', DefaultCategories.privateOutId);

    // Aufträge mit Rechnungen: bezahlt, mit Erinnerung, am Jahresende offen.
    Future<Order> invoiced(String id, String client, String title, int price, DateTime d) async {
      await s.saveOrder(Order(id: id, number: 'A-$y-00${id.substring(1)}', title: title, kind: 'kind-gig', clientId: client,
          items: [OrderItem(id: 'i', name: title, unitPrice: price)]));
      return Invoicing.issue(s, s.order(id)!, number: Invoicing.nextNumber(s, d), date: d, due: d.add(const Duration(days: 30)));
    }

    final o1 = await invoiced('o1', 'k1', 'Konzert Frühlingsfest', 60000, DateTime(y, 4, 20));
    await Invoicing.recordPayment(s, o1, date: DateTime(y, 5, 10), accountId: 'bank', amount: 60000, categoryId: 'cat-in-gigs');
    final o2 = await invoiced('o2', 'k2', '5er-Abo Gitarre', 40000, DateTime(y, 9, 1));
    await Invoicing.reminder(s, o2, date: DateTime(y, 10, 15), due: DateTime(y, 10, 25));
    await Invoicing.recordPayment(s, s.order('o2')!, date: DateTime(y, 10, 20), accountId: 'bank', amount: 40000, categoryId: 'cat-in-teaching');
    await invoiced('o3', 'k3', 'Jazzabend Dezember', 45000, DateTime(y, 12, 5));

    // Abschluss: Privatanteil Handy, Übungsraum zuhause, Kontostände geprüft.
    final c = s.closingOf(y).copy()
      ..adjustments.addAll([
        Adjustment(id: 'a1', label: 'Handy privat', categoryId: 'cat-ex-phone', percent: 40),
        Adjustment(id: 'a2', kind: AdjustmentKind.unbookedExpense, label: 'Übungszimmer zuhause (1/5 der Miete)', amount: 360000, group: ClosingGroup.rent),
      ])
      ..checkedAccounts.addAll(['bank', 'cash']);
    await s.saveClosing(c);
    await s.closeYear(y);

    final r = s.reportOf(y);
    expect(r.difference, 0);
    final pdf = await buildClosingPdf(r: r, business: s.business, closing: s.closingOf(y), fonts: await PdfFonts.load());
    final zip = await YearFolder.buildZip(s, y, closingPdf: pdf);
    final names = ZipDecoder().decodeBytes(zip).files.map((f) => f.name).toList()..sort();
    final root = 'Jahresabschluss 2026 Beispiel Musik';
    expect(names, contains('$root/1 Jahresabschluss 2026.pdf'));
    expect(names, contains('$root/2 Buchungen 2026.csv'));
    expect(names, contains('$root/3 Belege/B001 2026-01-08 Ausgabe 36.80 Saiten.pdf'));
    expect(names, contains('$root/3 Belege/B003 2026-03-14 Ausgabe 890.00 Verstärker 50 Watt.pdf'));
    expect(names, contains('$root/4 Rechnungen/RE-2026-0001 Kulturhaus Beispiel.pdf'));
    expect(names, contains('$root/4 Rechnungen/RE-2026-0002 Zahlungserinnerung 1 Lea Probst.pdf'));
    expect(names.where((x) => x.contains('/3 Belege/')).length, 9); // 7 Quittungen + 2 bezahlte Rechnungen
    expect(names, contains('$root/Lies mich.txt'));

    // Beispiel für den Besitzer ablegen, falls gewünscht.
    final out = Platform.environment['CONTI_EXAMPLE_DIR'];
    if (out != null) {
      await File('$out/$root.zip').writeAsBytes(zip);
      await File('$out/Jahresabschluss 2026 Beispiel.pdf').writeAsBytes(pdf);
    }
    await dir.delete(recursive: true);
  });
}
