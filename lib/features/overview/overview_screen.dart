import 'package:flutter/material.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/entry.dart';
import '../../core/money.dart';
import '../../widgets/visuals.dart';
import '../entries/entry_editor.dart';
import '../entries/quick_entry.dart';
import '../sync/sync_page.dart';
import '../entries/entry_tile.dart';
import '../../core/model/crm.dart';
import '../closing/closing_screen.dart';
import '../budget/budget_screen.dart';
import '../../core/budget/budget_report.dart';
import '../todo/todo_screen.dart';

/// Startseite: Gewinn des Jahres, Konten, Monate, letzte Buchungen.
class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, required this.onShowEntries});
  final VoidCallback onShowEntries;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  int? _year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final years = s.years;
    final year = _year != null && years.contains(_year) ? _year! : years.first;
    final name = s.business.displayName;

    final hasBudget = s.budgetOf(year).lines.isNotEmpty;
    final hero = _HeroCard(year: year);
    final todo = const TodoCard();
    final months = _MonthsCard(year: year);
    final accounts = _AccountsCard();
    final categories = _CategoriesCard(year: year);
    final recent = _RecentCard(onShowAll: widget.onShowEntries);
    final budget = hasBudget ? _BudgetCard(year: year) : null;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(tr('Übersicht', 'Overview')),
            if (name.isNotEmpty) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: fontBody, fontSize: 14, fontWeight: FontWeight.w400, color: context.conti.muted),
                ),
              ),
            ],
          ],
        ),
        actions: [
          const SyncStatusButton(),
          if (years.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: year,
                  borderRadius: BorderRadius.circular(14),
                  items: [
                    for (final y in years)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (y) => setState(() => _year = y),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: GradientFab(
        label: tr('Buchung', 'Entry'),
        icon: Icons.add,
        onPressed: () => newEntry(context),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final pad = EdgeInsets.fromLTRB(16, 8, 16, 110);
          List<Widget> spaced(List<Widget?> xs) => [
            for (final (i, x) in xs.nonNulls.indexed) ...[if (i > 0) const SizedBox(height: 14), x],
          ];
          if (!wide) {
            // Handy: zuerst die Jahreszahl und was zu tun ist.
            return ListView(
              padding: pad,
              children: spaced([hero, todo, budget, months, accounts, categories, recent]),
            );
          }
          // Oben die Jahreszahl über die ganze Breite, darunter zwei Spalten.
          return SingleChildScrollView(
            padding: pad,
            child: Column(
              children: [
                hero,
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: Column(children: spaced([months, budget, categories]))),
                    const SizedBox(width: 14),
                    Expanded(flex: 2, child: Column(children: spaced([todo, accounts, recent]))),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Kopf der Startseite: das Einkommen des Jahres (gleich gerechnet wie im
/// Jahresabschluss), daneben Rücklage, Hochrechnung und was Kunden schulden.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final today = Day.today();
    final current = year == today.year;
    final closed = s.isYearClosed(year);
    final r = s.reportOf(year);
    final income = s.incomeOf(year);
    final expenses = s.expensesOf(year);
    final value = r.businessIncome;
    final percent = s.business.taxReservePercent;
    final reserve = value <= 0 ? 0 : (value * percent / 100).round();
    final budget = s.budgetReportOf(year);
    final owed = s.orders.where((o) => o.status == OrderStatus.invoiced).fold(0, (a, o) => a + o.total);

    Widget figure(List<Color> colors, String label, String number, {String? note, VoidCallback? onTap}) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GradientStrip(colors: colors),
            const SizedBox(height: 8),
            Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
            Text(
              number,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w300, fontFeatures: [FontFeature.tabularFigures()]),
            ),
            if (note != null) Text(note, style: TextStyle(color: c.muted, fontSize: 12)),
          ],
        ),
      ),
    );

    final figures = <Widget>[
      if (!closed)
        figure(
          c.sky,
          tr('Zurücklegen $percent %', 'Set aside $percent%'),
          Money.format(reserve),
          note: tr('für Steuern und AHV', 'for taxes and AHV'),
          onTap: () => _editPercent(context, s),
        ),
      // Hochrechnung fürs ganze Jahr bei gleichem Tempo (erst nach einem Monat).
      if (current && budget.elapsed >= 1 / 12)
        figure(
          c.pink,
          tr('Hochrechnung', 'Forecast'),
          Money.format((value / budget.elapsed / 1000).round() * 1000), // auf 10 Franken gerundet
          note: budget.rows.isEmpty
              ? tr('bei gleichem Tempo', 'at the same pace')
              : tr('Budget ${Money.format(budget.plannedProfit)}', 'Budget ${Money.format(budget.plannedProfit)}'),
          onTap: () => openBudgetScreen(context, year: year),
        ),
      if (owed > 0)
        figure(
          c.sun,
          tr('Kunden schulden', 'Clients owe'),
          Money.format(owed),
          note: tr('offene Rechnungen', 'open invoices'),
          onTap: () => openTodoScreen(context),
        ),
    ];

    // Jahreskurve: Einkommen Monat für Monat aufsummiert; der letzte Punkt ist
    // die Zahl oben (mit offenen Rechnungen, Abschreibungen, Privatanteilen).
    final months = current ? today.month : 12;
    final curve = <int>[];
    var sum = 0;
    for (var m = 1; m <= months; m++) {
      sum += s.incomeOf(year, month: m) - s.expensesOf(year, month: m);
      curve.add(sum);
    }
    if (curve.isNotEmpty) curve[curve.length - 1] = value;
    final planned = budget.rows.isEmpty ? null : budget.plannedProfit;
    Widget legendLine(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [mark, const SizedBox(width: 6), Text(text, style: TextStyle(color: c.muted, fontSize: 12))],
    );
    Widget chart(double height) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        YearCurve(values: curve, budget: planned, height: height),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(Day.monthShort(1), style: TextStyle(color: c.muted, fontSize: 12)),
            const Spacer(),
            legendLine(GradientStrip(colors: c.pink, width: 14), tr('Einkommen', 'Income')),
            if (planned != null) ...[
              const SizedBox(width: 14),
              legendLine(Text('- - -', style: TextStyle(color: c.muted, fontSize: 10, height: 1)), tr('Budget ${Money.format(planned)}', 'Budget ${Money.format(planned)}')),
            ],
            const Spacer(),
            Text(Day.monthShort(12), style: TextStyle(color: c.muted, fontSize: 12)),
          ],
        ),
      ],
    );

    final ink = Theme.of(context).colorScheme.onSurface;
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: ink,
      backgroundColor: c.cardHigh,
      side: BorderSide(color: c.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    final buttons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          style: buttonStyle,
          onPressed: () => openClosingScreen(context, year: year),
          icon: Icon(closed ? Icons.lock_outline : Icons.fact_check_outlined, size: 18),
          label: Text(closed ? tr('Abgeschlossen', 'Closed') : tr('Jahresabschluss', 'Annual accounts')),
        ),
        OutlinedButton.icon(
          style: buttonStyle,
          onPressed: () => openBudgetScreen(context, year: year),
          icon: const Icon(Icons.track_changes_outlined, size: 18),
          label: Text(budget.rows.isEmpty ? tr('Budget anlegen', 'Create budget') : tr('Budget', 'Budget')),
        ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.line),
        // Rosa Schimmer links oben, violett rechts (Pink-Violett = Gewinn).
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.55, 1],
          colors: [
            Color.alphaBlend(c.pink.first.withValues(alpha: 0.14), c.card),
            c.card,
            Color.alphaBlend(c.pink.last.withValues(alpha: 0.10), c.card),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 760;
          final main = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                current
                    ? tr('Einkommen $year bis heute', 'Income $year so far')
                    : tr('Einkommen $year', 'Income $year'),
                style: TextStyle(color: c.muted),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: SumUnderline(child: BigNumber(Money.format(value), size: wide ? 56 : 44)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 18,
                runSpacing: 4,
                children: [
                  legendLine(GradientDot(colors: c.mint), tr('Einnahmen ${Money.format(income)}', 'Income ${Money.format(income)}')),
                  legendLine(GradientDot(colors: c.sun), tr('Ausgaben ${Money.format(expenses)}', 'Expenses ${Money.format(expenses)}')),
                ],
              ),
              if (value != income - expenses) ...[
                const SizedBox(height: 4),
                Text(
                  tr(
                    'mit offenen Rechnungen, Abschreibungen und Privatanteilen, wie im Abschluss',
                    'including open invoices, depreciation and private shares, as in the annual accounts',
                  ),
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ],
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: main),
                    const SizedBox(width: 32),
                    if (curve.length > 1) SizedBox(width: (box.maxWidth * 0.45).clamp(280.0, 560.0), child: chart(150)),
                  ],
                )
              else ...[
                main,
                if (curve.length > 1) ...[const SizedBox(height: 16), chart(110)],
              ],
              const SizedBox(height: 18),
              Divider(color: c.line, height: 1),
              const SizedBox(height: 14),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: Wrap(spacing: 28, runSpacing: 12, children: figures)),
                    const SizedBox(width: 16),
                    buttons,
                  ],
                )
              else ...[
                if (figures.isNotEmpty) Wrap(spacing: 18, runSpacing: 12, children: figures),
                const SizedBox(height: 14),
                buttons,
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Wie viel Prozent für Steuern und AHV zurücklegen.
Future<void> _editPercent(BuildContext context, ContiState s) async {
    var v = s.business.taxReservePercent.toDouble();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr('Wie viel zurücklegen?', 'How much to set aside?')),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Selbständige zahlen Einkommenssteuern und AHV selbst. Viele legen 20 bis 30 % vom Gewinn zur Seite. Die genaue Höhe hängt von Kanton, Gemeinde und Familie ab.',
                    'As a self-employed person you pay income tax and AHV yourself. Many set aside 20 to 30% of the profit. The exact amount depends on canton, municipality and family.',
                  ),
                ),
                const SizedBox(height: 12),
                Text('${v.round()} %', style: Theme.of(context).textTheme.headlineSmall),
                Slider(value: v, min: 5, max: 50, divisions: 45, onChanged: (x) => setState(() => v = x)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Abbrechen', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Sichern', 'Save'))),
          ],
        ),
      ),
    );
    if (ok == true) await s.saveBusiness(s.business.copy()..taxReservePercent = v.round());
  }


class _AccountsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final accounts = s.activeAccounts;
    return SectionCard(
      title: tr('Konten', 'Accounts'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BigNumber(Money.format(s.totalBalance), size: 30),
          const SizedBox(height: 4),
          Text(
            tr('Total heute', 'Total today'),
            style: TextStyle(color: context.conti.muted),
          ),
          const SizedBox(height: 14),
          for (final a in accounts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text(a.name)),
                  AmountText(s.balance(a.id), colored: false, sign: false),
                ],
              ),
            ),
          if (accounts.isEmpty)
            Text(tr('Noch keine Konten.', 'No accounts yet.')),
        ],
      ),
    );
  }
}

class _MonthsCard extends StatelessWidget {
  const _MonthsCard({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final today = Day.today();
    Widget legend(List<Color> colors, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GradientDot(colors: colors, size: 9),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(color: c.muted, fontSize: 13)),
      ],
    );
    return SectionCard(
      title: tr('Monate', 'Months'),
      trailing: Wrap(
        spacing: 14,
        children: [
          legend(c.mint, tr('Einnahmen', 'Income')),
          legend(c.sun, tr('Ausgaben', 'Expenses')),
        ],
      ),
      child: MonthBars(
        income: [for (var m = 1; m <= 12; m++) s.incomeOf(year, month: m)],
        expenses: [for (var m = 1; m <= 12; m++) s.expensesOf(year, month: m)],
        labels: [for (var m = 1; m <= 12; m++) Day.monthShort(m)],
        highlight: year == today.year ? today.month - 1 : null,
        height: 190,
      ),
    );
  }
}

class _CategoriesCard extends StatelessWidget {
  const _CategoriesCard({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final exp = s.totalsByTopCategory(year, income: false).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final inc = s.totalsByTopCategory(year, income: true).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (exp.isEmpty && inc.isEmpty) return const SizedBox.shrink();
    Widget block(
      String title,
      List<MapEntry<String, int>> rows,
      List<Color> colors,
    ) {
      final max = rows.isEmpty ? 1 : rows.first.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CapsLabel(title),
          const SizedBox(height: 10),
          for (final r in rows.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.categoryLabel(r.key),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        Money.format(r.value),
                        style: TextStyle(
                          color: c.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  GradientBar(value: r.value / max, colors: colors, height: 6),
                ],
              ),
            ),
        ],
      );
    }

    return SectionCard(
      title: tr('Nach Kategorie', 'By category'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inc.isNotEmpty) block(tr('Einnahmen', 'Income'), inc, c.mint),
          if (inc.isNotEmpty && exp.isNotEmpty) const SizedBox(height: 10),
          if (exp.isNotEmpty) block(tr('Ausgaben', 'Expenses'), exp, c.sun),
        ],
      ),
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.onShowAll});
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final recent = s.entries
      ..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
      });
    return SectionCard(
      title: tr('Letzte Buchungen', 'Latest entries'),
      trailing: TextButton(
        onPressed: onShowAll,
        child: Text(tr('Alle', 'All')),
      ),
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: recent.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(
                  'Noch keine Buchungen. Tippe unten rechts auf „Buchung“.',
                  'No entries yet. Tap “Entry” at the bottom right.',
                ),
                style: TextStyle(color: context.conti.muted),
              ),
            )
          : Column(
              children: [
                for (final e in recent.take(6))
                  EntryTile(
                    entry: e,
                    onTap: () => openEntryEditor(context, entry: e),
                  ),
              ],
            ),
    );
  }
}

/// Neue Buchung mit voreingestellter Art (für Schnellknöpfe).
Future<void> newEntryOf(BuildContext context, EntryKind kind) =>
    openEntryEditor(context, kind: kind);

/// Budget: die Zeilen, die Aufmerksamkeit brauchen (Gewinn und Hochrechnung stehen im Kopf).
class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final r = s.budgetReportOf(year);
    if (r.rows.isEmpty) {
      return SectionCard(
        title: tr('Budget $year', 'Budget $year'),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr('Noch kein Budget. Leg Ziele und Rahmen fest, dann siehst du hier, ob du im Plan bist.', 'No budget yet. Set targets and limits to see here whether you are on track.'),
                style: TextStyle(color: c.muted),
              ),
            ),
            TextButton(onPressed: () => openBudgetScreen(context, year: year), child: Text(tr('Anlegen', 'Create'))),
          ],
        ),
      );
    }
    // Zuerst, was nicht im Plan ist.
    final rank = {BudgetState.off: 0, BudgetState.tight: 1, BudgetState.good: 2, BudgetState.open: 3};
    final rows = [...r.rows]..sort((a, b) => rank[a.state]!.compareTo(rank[b.state]!));
    return SectionCard(
      title: tr('Budget $year', 'Budget $year'),
      trailing: TextButton(onPressed: () => openBudgetScreen(context, year: year), child: Text(tr('Öffnen', 'Open'))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.take(3).indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Builder(
                builder: (context) {
                  final (colors, stateColor, stateText) = budgetLook(context, row);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(row.category?.name ?? '–', overflow: TextOverflow.ellipsis)),
                          Text(stateText, style: TextStyle(color: stateColor, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      GradientBar(value: row.ratio, colors: colors, height: 6),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
