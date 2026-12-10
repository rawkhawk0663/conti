import 'dart:io';

import 'package:conti/app/l10n.dart';
import 'package:conti/core/budget/budget_report.dart';
import 'package:conti/core/conti_state.dart';
import 'package:conti/core/model/budget.dart';
import 'package:conti/core/model/category.dart';
import 'package:conti/core/model/entry.dart';
import 'package:flutter_test/flutter_test.dart';

Entry _e(String id, DateTime d, EntryKind k, int amount, String cat) =>
    Entry(id: id, date: d, kind: k, amount: amount, accountId: 'bank', categoryId: cat);

void main() {
  final cats = [...DefaultCategories.build(english: false), ...DefaultCategories.buildPrivate(english: false)];

  test('Anteil des Jahres', () {
    expect(BudgetReport.elapsedOf(2026, DateTime(2025, 12, 31)), 0);
    expect(BudgetReport.elapsedOf(2026, DateTime(2027, 1, 1)), 1);
    expect(BudgetReport.elapsedOf(2026, DateTime(2026, 7, 2)), closeTo(0.5, 0.01));
  });

  test('Stand, Ampel und Hochrechnung', () {
    final budget = Budget(
      year: 2026,
      lines: [
        BudgetLine(id: 'u', categoryId: 'cat-in-teaching', amount: 2400000),
        BudgetLine(id: 'm', categoryId: 'cat-ex-material', amount: 60000),
        BudgetLine(id: 's', categoryId: 'cat-ex-expenses', amount: 5000, monthly: true),
        BudgetLine(id: 'p', categoryId: 'cat-ex-phone', amount: 60000),
      ],
    );
    final entries = [
      _e('a', DateTime(2026, 2, 1), EntryKind.income, 1100000, 'cat-in-teaching'),
      _e('b', DateTime(2026, 3, 1), EntryKind.expense, 50000, 'cat-ex-material'),
      // Unterkategorie zählt zur Oberkategorie, im laufenden Monat.
      _e('c', DateTime(2026, 7, 1), EntryKind.expense, 2000, 'cat-ex-travel'),
      _e('d', DateTime(2026, 7, 1), EntryKind.expense, 1000, 'cat-ex-meals'),
      // Privatbezug zählt nicht.
      _e('x', DateTime(2026, 3, 1), EntryKind.expense, 99900, DefaultCategories.privateOutId),
      _e('y', DateTime(2025, 3, 1), EntryKind.expense, 99900, 'cat-ex-material'),
      _e('p1', DateTime(2026, 6, 1), EntryKind.expense, 75000, 'cat-ex-phone'),
    ];
    final r = BudgetReport.compute(budget: budget, entries: entries, categories: cats, today: DateTime(2026, 7, 2));
    BudgetRow row(String id) => r.rows.firstWhere((x) => x.line.id == id);

    // Unterricht: 11'000 von erwarteten ~12'000 → auf Kurs (≥ 90 %).
    expect(row('u').income, isTrue);
    expect(row('u').actual, 1100000);
    expect(row('u').state, BudgetState.good);
    expect(row('u').forecast, closeTo(2200000, 30000));
    // Material: 500 von 600, erwartet ~300 → zu schnell.
    expect(row('m').state, BudgetState.off);
    expect(row('m').remaining, 10000);
    // Spesen pro Monat: 50 × 12 = 600 im Jahr, diesen Monat 30.
    expect(row('s').yearly, 60000);
    expect(row('s').actual, 3000);
    expect(row('s').monthActual, 3000);
    expect(row('s').state, BudgetState.good);
    // Telefon über dem Jahresrahmen.
    expect(row('p').state, BudgetState.off);
    expect(row('p').remaining, -15000);

    expect(r.rows.first.income, isTrue);
    expect(r.plannedIncome, 2400000);
    expect(r.plannedExpenses, 60000 + 60000 + 60000);
    expect(r.plannedProfit, 2400000 - 180000);
  });

  test('Budget wird gespeichert und neu geladen', () async {
    final dir = await Directory.systemTemp.createTemp('conti-budget-');
    final s = ContiState(dir.path);
    await s.load();
    L10n.language.value = AppLanguage.de;
    await s.finishSetup();
    await s.saveBudget(Budget(year: 2026, lines: [BudgetLine(id: 'u', categoryId: 'cat-in-teaching', amount: 100000, monthly: true)]));
    final t = ContiState(dir.path);
    await t.load();
    expect(t.budgetOf(2026).lines.single.monthly, isTrue);
    expect(t.budgetOf(2026).lines.single.yearly, 1200000);
    expect(t.budgetOf(2025).lines, isEmpty);
    await dir.delete(recursive: true);
  });
}
