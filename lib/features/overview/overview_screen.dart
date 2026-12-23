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
        title: Text(name.isEmpty ? 'Conti' : name),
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

    Widget figure(String label, String number, {String? note, VoidCallback? onTap, Color? color}) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(color: c.muted, fontSize: 13)),
            Text(
              number,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w300, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            if (note != null) Text(note, style: TextStyle(color: c.muted, fontSize: 12)),
          ],
        ),
      ),
    );

    final figures = <Widget>[
      if (!closed)
        figure(
          tr('Zurücklegen ($percent %)', 'Set aside ($percent%)'),
          Money.format(reserve),
          note: tr('für Steuern und AHV', 'for taxes and AHV'),
          onTap: () => _editPercent(context, s),
        ),
      // Hochrechnung fürs ganze Jahr bei gleichem Tempo (erst nach einem Monat).
      if (current && budget.elapsed >= 1 / 12)
        figure(
          tr('Hochrechnung', 'Forecast'),
          Money.format((value / budget.elapsed / 1000).round() * 1000), // auf 10 Franken gerundet
          note: budget.rows.isEmpty
              ? tr('bei gleichem Tempo', 'at the same pace')
              : tr('Budget ${Money.format(budget.plannedProfit)}', 'Budget ${Money.format(budget.plannedProfit)}'),
          onTap: () => openBudgetScreen(context, year: year),
        ),
      if (owed > 0)
        figure(
          tr('Kunden schulden', 'Clients owe'),
          Money.format(owed),
          note: tr('offene Rechnungen', 'open invoices'),
          onTap: () => openTodoScreen(context),
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.line),
        color: c.card,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(c.pink.first.withValues(alpha: 0.13), c.card),
            Color.alphaBlend(c.pink.last.withValues(alpha: 0.06), c.card),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
      child: LayoutBuilder(
        builder: (context, box) {
          final main = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                current
                    ? tr('Einkommen $year bis heute', 'Income $year so far')
                    : tr('Einkommen $year', 'Income $year'),
                style: TextStyle(color: c.muted),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: BigNumber(Money.format(value), size: box.maxWidth >= 600 ? 52 : 42),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Einnahmen ${Money.format(income)} · Ausgaben ${Money.format(expenses)}', 'Income ${Money.format(income)} · Expenses ${Money.format(expenses)}'),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              if (value != income - expenses)
                Text(
                  tr(
                    'Mit offenen Rechnungen, Abschreibungen und Privatanteilen, wie im Abschluss.',
                    'Including open invoices, depreciation and private shares, as in the annual accounts.',
                  ),
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
            ],
          );
          final links = Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => openClosingScreen(context, year: year),
                icon: Icon(closed ? Icons.lock_outline : Icons.fact_check_outlined, size: 18),
                label: Text(closed ? tr('Abgeschlossen', 'Closed') : tr('Jahresabschluss', 'Annual accounts')),
              ),
              TextButton.icon(
                onPressed: () => openBudgetScreen(context, year: year),
                icon: const Icon(Icons.track_changes_outlined, size: 18),
                label: Text(budget.rows.isEmpty ? tr('Budget anlegen', 'Create budget') : tr('Budget', 'Budget')),
              ),
            ],
          );
          final wide = box.maxWidth >= 760;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: main),
                    const SizedBox(width: 20),
                    for (final f in figures) Padding(padding: const EdgeInsets.only(left: 14), child: f),
                  ],
                )
              else ...[
                main,
                if (figures.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(spacing: 14, runSpacing: 8, children: figures),
                ],
              ],
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-8, 0), child: links)),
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
    Widget legend(List<Color> colors, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            shape: BoxShape.circle,
          ),
        ),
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
