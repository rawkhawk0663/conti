import 'package:flutter/material.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/budget/budget_report.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/budget.dart';
import '../../core/model/category.dart';
import '../../core/model/synced.dart';
import '../../core/money.dart';
import '../../widgets/context_menu.dart';
import '../../widgets/visuals.dart';

void openBudgetScreen(BuildContext context, {int? year}) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BudgetScreen(year: year)));
}

/// Farben und Text zum Stand einer Budgetzeile.
(List<Color>, Color, String) budgetLook(BuildContext context, BudgetRow r) {
  final c = context.conti;
  final bar = r.income ? c.mint : c.sun;
  return switch (r.state) {
    BudgetState.good => (bar, c.plus, r.income ? tr('auf Kurs', 'on track') : tr('im Rahmen', 'within budget')),
    BudgetState.tight => (bar, c.sun[0], r.income ? tr('etwas dahinter', 'slightly behind') : tr('knapp', 'tight')),
    BudgetState.off => (
      r.income ? bar : [c.minus, c.minus],
      c.minus,
      r.income ? tr('deutlich dahinter', 'well behind') : (r.actual > r.yearly ? tr('überschritten', 'over budget') : tr('zu schnell', 'too fast')),
    ),
    BudgetState.open => (bar, c.muted, tr('noch nicht begonnen', 'not started')),
  };
}

/// Budget: Ziele für Einnahmen und Rahmen für Ausgaben pro Kategorie, mit
/// dem bisherigen Stand und einer Hochrechnung aufs Jahr.
class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key, this.year});
  final int? year;

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  int? _year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final thisYear = Day.today().year;
    final years = {...s.years, thisYear, thisYear + 1}.toList()..sort((a, b) => b.compareTo(a));
    final year = _year ?? widget.year ?? thisYear;
    final r = s.budgetReportOf(year);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Budget', 'Budget')),
        actions: [
          DropdownButton<int>(
            value: year,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(14),
            items: [for (final y in years) DropdownMenuItem(value: y, child: Text('$y'))],
            onChanged: (y) => setState(() => _year = y),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: GradientFab(label: tr('Zeile', 'Line'), icon: Icons.add, onPressed: () => _edit(context, year, null)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
            children: [
              if (r.rows.isEmpty)
                SectionCard(
                  title: tr('Budget $year', 'Budget $year'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Leg fest, wie viel du mit Unterricht, Gigs und anderem einnehmen willst und wie viel du höchstens für Material, Miete und anderes ausgeben möchtest. Conti zeigt dann laufend, ob du im Plan bist.',
                          'Set how much you want to earn from lessons, gigs and more, and the most you want to spend on materials, rent and so on. Conti then shows whether you are on track.',
                        ),
                        style: TextStyle(color: c.muted),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          GradientButton(label: tr('Aus dem Vorjahr übernehmen', 'Take over from last year'), icon: Icons.content_copy, onPressed: () => _fromLastYear(context, year)),
                          OutlinedButton.icon(onPressed: () => _edit(context, year, null), icon: const Icon(Icons.add), label: Text(tr('Zeile hinzufügen', 'Add line'))),
                        ],
                      ),
                    ],
                  ),
                )
              else ...[
                _summary(context, r),
                const SizedBox(height: 14),
                if (r.incomeRows.isNotEmpty) ...[
                  _section(context, tr('Einnahmen: Ziele', 'Income: targets'), r.incomeRows.toList(), r),
                  const SizedBox(height: 14),
                ],
                if (r.expenseRows.isNotEmpty) _section(context, tr('Ausgaben: Rahmen', 'Expenses: limits'), r.expenseRows.toList(), r),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _fromLastYear(context, year),
                    icon: const Icon(Icons.content_copy, size: 18),
                    label: Text(tr('Aus dem Vorjahr übernehmen', 'Take over from last year')),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary(BuildContext context, BudgetReport r) {
    final c = context.conti;
    Widget bar(String label, int actual, int planned, List<Color> colors) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: CapsLabel(label)),
              Text('${Money.format(actual)} / ${Money.format(planned)}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
          const SizedBox(height: 6),
          _MarkedBar(value: planned <= 0 ? 0 : actual / planned, marker: r.elapsed, colors: colors),
        ],
      ),
    );
    final pct = (r.elapsed * 100).round();
    return SectionCard(
      title: tr('Budget ${r.year}', 'Budget ${r.year}'),
      trailing: Text(tr('$pct % des Jahres', '$pct% of the year'), style: TextStyle(color: c.muted)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CapsLabel(tr('Geplanter Gewinn', 'Planned profit')),
                    const SizedBox(height: 4),
                    BigNumber(Money.format(r.plannedProfit), size: 28),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CapsLabel(tr('Hochrechnung', 'Forecast')),
                    const SizedBox(height: 4),
                    BigNumber(Money.format(r.forecastProfit), size: 28),
                  ],
                ),
              ),
            ],
          ),
          if (r.plannedIncome > 0) bar(tr('Einnahmen', 'Income'), r.actualIncome, r.plannedIncome, c.mint),
          if (r.plannedExpenses > 0) bar(tr('Ausgaben', 'Expenses'), r.actualExpenses, r.plannedExpenses, c.sun),
          const SizedBox(height: 10),
          Text(
            tr(
              'Der Strich im Balken zeigt, wo du heute stehen solltest. Die Hochrechnung nimmt an, dass es weiterläuft wie bisher.',
              'The line in the bar shows where you should be today. The forecast assumes things continue as so far.',
            ),
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<BudgetRow> rows, BudgetReport r) {
    final c = context.conti;
    return SectionCard(
      title: title,
      child: Column(
        children: [
          for (final row in rows)
            ContextMenuArea(
              onMenu: (at) => _menu(context, r.year, row, at),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _edit(context, r.year, row.line),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: _RowView(row: row, report: r),
                ),
              ),
            ),
          if (rows.isEmpty) Text(tr('Keine Zeilen.', 'No lines.'), style: TextStyle(color: c.muted)),
        ],
      ),
    );
  }

  Future<void> _menu(BuildContext context, int year, BudgetRow row, Offset? at) async {
    final s = ContiScope.read(context);
    final choice = await showContextMenu<String>(
      context,
      at: at,
      actions: [
        MenuAction('edit', Icons.edit_outlined, tr('Bearbeiten', 'Edit')),
        MenuAction('delete', Icons.delete_outline, tr('Löschen', 'Delete'), danger: true),
      ],
    );
    if (!context.mounted) return;
    if (choice == 'edit') await _edit(context, year, row.line);
    if (choice == 'delete') {
      final before = s.budgetOf(year).copy();
      final b = before.copy()..lines.removeWhere((l) => l.id == row.line.id);
      await s.saveBudget(b);
      if (context.mounted) showUndo(context, tr('Zeile gelöscht', 'Line deleted'), () => s.saveBudget(before.copy()), undoLabel: tr('Rückgängig', 'Undo'));
    }
  }

  /// Budget aus dem Vorjahr: dessen Budget, sonst die Zahlen des Vorjahres
  /// (pro Oberkategorie, aufgerundet auf CHF 50).
  Future<void> _fromLastYear(BuildContext context, int year) async {
    final s = ContiScope.read(context);
    final prev = s.budgetOf(year - 1);
    final lines = <BudgetLine>[];
    if (prev.lines.isNotEmpty) {
      for (final l in prev.lines) {
        lines.add(BudgetLine(id: newId(), categoryId: l.categoryId, amount: l.amount, monthly: l.monthly));
      }
    } else {
      for (final income in [true, false]) {
        s.totalsByTopCategory(year - 1, income: income).forEach((catId, amount) {
          if (catId.isEmpty || amount <= 0 || s.category(catId) == null) return;
          lines.add(BudgetLine(id: newId(), categoryId: catId, amount: ((amount + 4999) ~/ 5000) * 5000));
        });
      }
    }
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Im Jahr ${year - 1} gibt es weder ein Budget noch Buchungen.', 'There is neither a budget nor entries in ${year - 1}.'))),
      );
      return;
    }
    final current = s.budgetOf(year);
    if (current.lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Budget ersetzen?', 'Replace budget?')),
          content: Text(tr('Die bisherigen Zeilen für $year werden durch die aus ${year - 1} ersetzt.', 'The current lines for $year are replaced by those from ${year - 1}.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Abbrechen', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Ersetzen', 'Replace'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    await s.saveBudget(current.copy()..lines = lines);
  }

  Future<void> _edit(BuildContext context, int year, BudgetLine? existing) async {
    final s = ContiScope.read(context);
    final line = existing == null ? BudgetLine(id: newId(), categoryId: '') : BudgetLine.fromJson(existing.toJson());
    var income = s.category(line.categoryId)?.income ?? false;
    final amount = TextEditingController(text: line.amount > 0 ? Money.forInput(line.amount) : '');
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final cats = s.categoryTree(income: income).where((e) => !s.groupOf(e.$1.id, income: income).isPrivate).toList();
          final used = s.budgetOf(year).lines.where((l) => l.id != line.id).map((l) => l.categoryId).toSet();
          return AlertDialog(
            title: Text(existing == null ? tr('Neue Budgetzeile', 'New budget line') : tr('Budgetzeile', 'Budget line')),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: true, label: Text(tr('Einnahme (Ziel)', 'Income (target)'))),
                      ButtonSegment(value: false, label: Text(tr('Ausgabe (Rahmen)', 'Expense (limit)'))),
                    ],
                    selected: {income},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => setState(() {
                      income = v.first;
                      line.categoryId = '';
                    }),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: cats.any((e) => e.$1.id == line.categoryId) ? line.categoryId : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('Kategorie', 'Category'),
                      helperText: tr('Eine Oberkategorie zählt mit ihren Unterkategorien.', 'A main category includes its subcategories.'),
                    ),
                    items: [
                      for (final (Category cat, int depth) in cats)
                        DropdownMenuItem(
                          value: cat.id,
                          enabled: !used.contains(cat.id),
                          child: Padding(
                            padding: EdgeInsets.only(left: depth * 14.0),
                            child: Text(cat.name + (used.contains(cat.id) ? tr(' (schon im Budget)', ' (already in budget)') : ''), overflow: TextOverflow.ellipsis),
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => line.categoryId = v ?? ''),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: amount,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: tr('Betrag CHF', 'Amount CHF')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(value: false, label: Text(tr('pro Jahr', 'per year'))),
                          ButtonSegment(value: true, label: Text(tr('pro Monat', 'per month'))),
                        ],
                        selected: {line.monthly},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) => setState(() => line.monthly = v.first),
                      ),
                    ],
                  ),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                ],
              ),
            ),
            actions: [
              if (existing != null) TextButton(onPressed: () => Navigator.pop(context, 'delete'), child: Text(tr('Löschen', 'Delete'))),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Abbrechen', 'Cancel'))),
              FilledButton(
                onPressed: () {
                  final a = Money.parse(amount.text);
                  if (line.categoryId.isEmpty || a == null || a <= 0) {
                    setState(() => error = tr('Bitte Kategorie und Betrag wählen.', 'Please choose a category and an amount.'));
                    return;
                  }
                  line.amount = a;
                  Navigator.pop(context, 'save');
                },
                child: Text(tr('Sichern', 'Save')),
              ),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    final b = s.budgetOf(year).copy();
    b.lines.removeWhere((l) => l.id == line.id);
    if (result == 'save') b.lines.add(line);
    await s.saveBudget(b);
  }
}

/// Eine Budgetzeile: Name, Stand, Balken mit Strich für „heute“.
class _RowView extends StatelessWidget {
  const _RowView({required this.row, required this.report});
  final BudgetRow row;
  final BudgetReport report;

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    final (colors, stateColor, stateText) = budgetLook(context, row);
    final name = row.category?.name ?? tr('Gelöschte Kategorie', 'Deleted category');
    final remaining = row.remaining;
    final detail = [
      row.income
          ? (remaining > 0 ? tr('noch ${Money.format(remaining)}', '${Money.format(remaining)} to go') : tr('Ziel erreicht', 'target reached'))
          : (remaining >= 0 ? tr('noch ${Money.format(remaining)} frei', '${Money.format(remaining)} left') : tr('${Money.format(-remaining)} darüber', '${Money.format(-remaining)} over')),
      if (report.elapsed > 0 && report.elapsed < 1) tr('Hochrechnung ${Money.format(row.forecast)}', 'forecast ${Money.format(row.forecast)}'),
      if (row.line.monthly) tr('diesen Monat ${Money.format(row.monthActual)} von ${Money.format(row.line.amount)}', 'this month ${Money.format(row.monthActual)} of ${Money.format(row.line.amount)}'),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(
              '${Money.format(row.actual)} / ${Money.format(row.yearly)}',
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _MarkedBar(value: row.ratio, marker: report.elapsed, colors: colors),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(detail, style: TextStyle(color: c.muted, fontSize: 12.5))),
            const SizedBox(width: 8),
            Text(stateText, style: TextStyle(color: stateColor, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ],
    );
  }
}

/// Balken mit einem Strich an der Stelle [marker] (0..1): so weit sollte es heute sein.
class _MarkedBar extends StatelessWidget {
  const _MarkedBar({required this.value, required this.marker, required this.colors});
  final double value;
  final double marker;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: 14,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(left: 0, right: 0, top: 3, child: GradientBar(value: value, colors: colors)),
            if (marker > 0 && marker < 1)
              Positioned(
                left: (box.maxWidth * marker - 1).clamp(0, box.maxWidth - 2),
                top: 0,
                child: Container(width: 2, height: 14, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
              ),
            if (value > 1)
              Positioned(right: 0, top: 0, child: Icon(Icons.priority_high, size: 14, color: c.minus)),
          ],
        ),
      ),
    );
  }
}
