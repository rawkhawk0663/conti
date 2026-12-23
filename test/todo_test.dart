import 'dart:io';

import 'package:conti/app/l10n.dart';
import 'package:conti/core/category_hints.dart';
import 'package:conti/core/conti_state.dart';
import 'package:conti/core/model/account.dart';
import 'package:conti/core/model/category.dart';
import 'package:conti/core/model/crm.dart';
import 'package:conti/core/model/entry.dart';
import 'package:conti/core/todo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late ContiState s;
  final today = DateTime(2026, 5, 20);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('conti-todo-');
    s = ContiState(dir.path);
    await s.load();
    L10n.language.value = AppLanguage.de;
    await s.mergeIn(categories: DefaultCategories.build(english: false));
    await s.saveAccount(Account(id: 'bank', name: 'Testbank', openingDate: DateTime(2025, 1, 1)));
    await s.finishSetup();
  });
  tearDown(() => dir.delete(recursive: true));

  Entry expense(String id, DateTime d, int amount, String cat, {bool receipt = false}) => Entry(
    id: id,
    date: d,
    kind: EntryKind.expense,
    amount: amount,
    text: id,
    accountId: 'bank',
    categoryId: cat,
    attachments: receipt ? [Attachment(id: 'r$id', file: 'belege/x/$id.pdf', name: '$id.pdf')] : [],
  );

  test('Fehlende Belege: ab CHF 20, ohne Privatbezüge, nur offene Jahre', () async {
    await s.saveEntry(expense('saiten', DateTime(2026, 5, 2), 3680, 'cat-ex-material'));
    await s.saveEntry(expense('kaffee', DateTime(2026, 5, 3), 450, 'cat-ex-meals'));
    await s.saveEntry(expense('laptop', DateTime(2026, 4, 1), 129000, 'cat-ex-it', receipt: true));
    await s.saveEntry(expense('privat', DateTime(2026, 4, 2), 50000, 'cat-private-out'));
    await s.saveEntry(expense('alt', DateTime(2025, 11, 2), 8000, 'cat-ex-material'));
    expect(Todos.missingReceipts(s, 2026).map((e) => e.id), ['saiten']);

    final items = Todos.compute(s, today: today);
    final receipts = items.where((x) => x.kind == TodoKind.receipts).toList();
    expect(receipts.map((x) => (x.year, x.count, x.level)), [(2025, 1, TodoLevel.now), (2026, 1, TodoLevel.soon)]);
    // Abschluss 2025 ist im Mai noch offen.
    expect(items.any((x) => x.kind == TodoKind.closing && x.year == 2025), isTrue);

    await s.closeYear(2025);
    final after = Todos.compute(s, today: today);
    expect(after.where((x) => x.kind == TodoKind.receipts).map((x) => x.year), [2026]);
    expect(after.any((x) => x.kind == TodoKind.closing), isFalse);
  });

  test('Rechnungen: überfällig zuerst, nach einer Erinnerung warten', () async {
    Order invoice(String id, DateTime due) => Order(
      id: id,
      number: 'A-$id',
      title: id,
      status: OrderStatus.invoiced,
      invoiceNumber: 'RE-$id',
      invoicedAt: due.subtract(const Duration(days: 30)),
      dueDate: due,
      items: [OrderItem(id: 'i$id', name: 'x', unitPrice: 40000)],
    );
    await s.saveOrder(invoice('alt', DateTime(2026, 4, 1)));
    await s.saveOrder(invoice('neu', DateTime(2026, 5, 10)));
    await s.saveOrder(invoice('offen', DateTime(2026, 6, 10)));
    var items = Todos.compute(s, today: today).where((x) => x.kind == TodoKind.invoice).toList();
    expect(items.map((x) => (x.order!.id, x.level)), [
      ('alt', TodoLevel.now),
      ('neu', TodoLevel.now),
      ('offen', TodoLevel.waiting),
    ]);
    expect(items.first.days, 49);

    await s.saveOrder(s.order('alt')!.copy()..reminders = [DateTime(2026, 5, 15)]);
    items = Todos.compute(s, today: today).where((x) => x.kind == TodoKind.invoice).toList();
    expect(items.firstWhere((x) => x.order!.id == 'alt').level, TodoLevel.waiting);
    // Zehn Tage nach der Erinnerung ist die Rechnung wieder dran.
    items = Todos.compute(s, today: DateTime(2026, 5, 26)).where((x) => x.kind == TodoKind.invoice).toList();
    expect(items.firstWhere((x) => x.order!.id == 'alt').level, TodoLevel.now);
  });

  test('Aufgaben nach Ampel, aufgebrauchte Abos', () async {
    await s.saveTask(Task(id: 'spaet', title: 'Später', due: DateTime(2026, 9, 1)));
    await s.saveTask(Task(id: 'weg', title: 'Überfällig', due: DateTime(2026, 5, 18)));
    await s.saveTask(Task(id: 'bald', title: 'Bald', due: DateTime(2026, 5, 22)));
    await s.saveOrder(Order(id: 'abo', number: 'A-1', title: 'Abo', lessonsTotal: 1, sessions: [Session(id: 'x', date: DateTime(2026, 5, 1))]));
    final items = Todos.compute(s, today: today);
    expect(items.first.task?.id, 'weg');
    expect(items.firstWhere((x) => x.task?.id == 'bald').level, TodoLevel.soon);
    expect(items.firstWhere((x) => x.task?.id == 'spaet').level, TodoLevel.later);
    expect(items.firstWhere((x) => x.kind == TodoKind.subscription).order!.id, 'abo');
  });

  test('Kategorie-Vorschlag aus dem Text und häufige Kategorien', () async {
    final list = [
      expense('Saiten Musikhaus', DateTime(2026, 1, 5), 3680, 'cat-ex-material'),
      expense('Zugbillett Bern', DateTime(2026, 2, 5), 4880, 'cat-ex-travel'),
      expense('Saiten online', DateTime(2026, 3, 5), 2200, 'cat-ex-equipment'),
      expense('Zugbillett Luzern', DateTime(2026, 3, 6), 2400, 'cat-ex-travel'),
    ];
    // Die jüngste passende Buchung gewinnt.
    expect(CategoryHints.suggest(list, 'saiten', kind: EntryKind.expense), 'cat-ex-equipment');
    expect(CategoryHints.suggest(list, 'Zug nach Bern', kind: EntryKind.expense), 'cat-ex-travel');
    expect(CategoryHints.suggest(list, 'Zu', kind: EntryKind.expense), isNull);
    expect(CategoryHints.suggest(list, 'saiten', kind: EntryKind.income), isNull);
    expect(CategoryHints.frequent(list, kind: EntryKind.expense).first, 'cat-ex-travel');
  });
}
