import '../model/budget.dart';
import '../model/category.dart';
import '../model/entry.dart';

/// Wie eine Budgetzeile steht.
enum BudgetState {
  /// Ausgaben im Rahmen bzw. Einnahmen auf Kurs.
  good,

  /// Knapp: Ausgaben etwas über dem Stand, den man heute erwarten würde,
  /// bzw. Einnahmen etwas dahinter.
  tight,

  /// Ausgaben über dem Rahmen bzw. Einnahmen deutlich hinter dem Ziel.
  off,

  /// Noch nichts zu sagen (Jahr hat noch nicht begonnen).
  open,
}

/// Eine Budgetzeile mit den bisherigen Zahlen.
class BudgetRow {
  BudgetRow({
    required this.line,
    required this.category,
    required this.income,
    required this.actual,
    required this.expectedNow,
    required this.forecast,
    required this.monthActual,
    required this.state,
  });

  final BudgetLine line;
  final Category? category;
  final bool income;

  /// Bisher im Jahr (Rappen).
  final int actual;

  /// So viel sollte es heute ungefähr sein (Anteil des Jahres).
  final int expectedNow;

  /// Hochrechnung aufs ganze Jahr.
  final int forecast;

  /// Im laufenden Monat (für Monatsbudgets).
  final int monthActual;
  final BudgetState state;

  int get yearly => line.yearly;

  /// Anteil vom Jahresbudget (0..∞).
  double get ratio => yearly <= 0 ? 0 : actual / yearly;

  /// Noch übrig (Ausgaben) bzw. noch zu erreichen (Einnahmen). Negativ = darüber.
  int get remaining => yearly - actual;
}

/// Das Budget eines Jahres mit den Zahlen aus den Buchungen.
class BudgetReport {
  BudgetReport._(this.year, this.elapsed, this.rows);

  final int year;

  /// Wie viel vom Jahr vorbei ist (0..1).
  final double elapsed;
  final List<BudgetRow> rows;

  Iterable<BudgetRow> get incomeRows => rows.where((r) => r.income);
  Iterable<BudgetRow> get expenseRows => rows.where((r) => !r.income);

  int _sum(Iterable<int> xs) => xs.fold(0, (a, b) => a + b);

  int get plannedIncome => _sum(incomeRows.map((r) => r.yearly));
  int get plannedExpenses => _sum(expenseRows.map((r) => r.yearly));
  int get plannedProfit => plannedIncome - plannedExpenses;
  int get actualIncome => _sum(incomeRows.map((r) => r.actual));
  int get actualExpenses => _sum(expenseRows.map((r) => r.actual));
  int get forecastProfit => _sum(incomeRows.map((r) => r.forecast)) - _sum(expenseRows.map((r) => r.forecast));

  /// Wie viel vom Jahr [year] am Tag [today] vorbei ist.
  static double elapsedOf(int year, DateTime today) {
    if (today.year < year) return 0;
    if (today.year > year) return 1;
    final start = DateTime(year, 1, 1);
    final days = DateTime(year + 1, 1, 1).difference(start).inDays;
    return ((today.difference(start).inDays + 1) / days).clamp(0.0, 1.0);
  }

  /// Rechnet das Budget [budget] mit den Buchungen. Privatbezüge und
  /// -einlagen sowie Buchungen, die nicht in Auswertungen zählen, fehlen.
  static BudgetReport compute({
    required Budget budget,
    required List<Entry> entries,
    required List<Category> categories,
    required DateTime today,
  }) {
    final year = budget.year;
    final cats = {for (final c in categories) c.id: c};
    final elapsed = elapsedOf(year, today);

    // Beträge pro Kategorie im Jahr und im laufenden Monat.
    final byCat = <String, int>{};
    final byCatMonth = <String, int>{};
    for (final e in entries) {
      if (e.year != year || e.kind == EntryKind.transfer || e.excludeFromReports) continue;
      final income = e.kind == EntryKind.income;
      e.amountsByCategory.forEach((id, amount) {
        if (ClosingGroups.resolve(cats, id, income: income).isPrivate) return;
        byCat[id] = (byCat[id] ?? 0) + amount;
        if (e.date.year == today.year && e.date.month == today.month) byCatMonth[id] = (byCatMonth[id] ?? 0) + amount;
      });
    }
    int sumFor(String catId, Map<String, int> m) {
      var sum = m[catId] ?? 0;
      for (final c in categories) {
        if (c.parentId == catId) sum += m[c.id] ?? 0;
      }
      return sum;
    }

    final rows = <BudgetRow>[];
    for (final l in budget.lines) {
      final c = cats[l.categoryId];
      final income = c?.income ?? false;
      final actual = sumFor(l.categoryId, byCat);
      final expected = (l.yearly * elapsed).round();
      final forecast = elapsed <= 0
          ? l.yearly
          : elapsed >= 1
          ? actual
          // Erst ab einem Monat hochrechnen, vorher wäre es Zufall.
          : elapsed < 1 / 12
          ? (actual > l.yearly ? actual : l.yearly)
          : (actual / elapsed).round();
      final BudgetState state;
      if (elapsed <= 0) {
        state = BudgetState.open;
      } else if (income) {
        final r = expected <= 0 ? 1.0 : actual / expected;
        state = r >= 0.9 ? BudgetState.good : (r >= 0.75 ? BudgetState.tight : BudgetState.off);
      } else {
        if (actual > l.yearly) {
          state = BudgetState.off;
        } else {
          final r = expected <= 0 ? 0.0 : actual / expected;
          state = r <= 1.0 ? BudgetState.good : (r <= 1.15 ? BudgetState.tight : BudgetState.off);
        }
      }
      rows.add(
        BudgetRow(
          line: l,
          category: c,
          income: income,
          actual: actual,
          expectedNow: expected,
          forecast: forecast,
          monthActual: sumFor(l.categoryId, byCatMonth),
          state: state,
        ),
      );
    }
    rows.sort((a, b) {
      if (a.income != b.income) return a.income ? -1 : 1;
      return (a.category?.order ?? 999).compareTo(b.category?.order ?? 999);
    });
    return BudgetReport._(year, elapsed, rows);
  }
}
