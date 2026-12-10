import 'package:flutter/material.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/entry.dart';
import '../../core/money.dart';
import '../../widgets/visuals.dart';
import '../entries/entry_editor.dart';
import '../sync/sync_page.dart';
import '../entries/entry_tile.dart';
import '../orders/order_editor.dart';
import '../orders/order_widgets.dart';
import '../../core/model/crm.dart';
import '../tasks/tasks.dart';
import '../closing/closing_screen.dart';
import '../budget/budget_screen.dart';
import '../../core/budget/budget_report.dart';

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
    final income = s.incomeOf(year);
    final expenses = s.expensesOf(year);
    final profit = income - expenses;
    final name = s.business.displayName;

    final cards = <Widget>[
      _ProfitCard(
        year: year,
        income: income,
        expenses: expenses,
        profit: profit,
      ),
      _AccountsCard(),
      _MonthsCard(year: year),
      _CategoriesCard(year: year),
      _RecentCard(onShowAll: widget.onShowEntries),
      const _TasksCard(),
      const _InvoicesCard(),
      _ClosingCard(year: year),
      _BudgetCard(year: year),
    ];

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
        onPressed: () => openEntryEditor(context),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final pad = EdgeInsets.fromLTRB(16, 8, 16, 110);
          if (!wide) {
            return ListView.separated(
              padding: pad,
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              // Handy: Aufgaben gleich nach dem Gewinn.
              itemBuilder: (_, i) => cards[const [0, 8, 7, 6, 5, 1, 2, 3, 4][i]],
            );
          }
          // Zwei Spalten: links die Zahlen, rechts Konten und Letzte Buchungen.
          return SingleChildScrollView(
            padding: pad,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    children: [
                      cards[0],
                      const SizedBox(height: 14),
                      cards[8],
                      const SizedBox(height: 14),
                      cards[7],
                      const SizedBox(height: 14),
                      cards[2],
                      const SizedBox(height: 14),
                      cards[3],
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      cards[6],
                      cards[5],
                      const SizedBox(height: 14),
                      cards[1],
                      const SizedBox(height: 14),
                      cards[4],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProfitCard extends StatelessWidget {
  const _ProfitCard({
    required this.year,
    required this.income,
    required this.expenses,
    required this.profit,
  });
  final int year, income, expenses, profit;

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    final ratio = income <= 0 ? 0.0 : (profit / income).clamp(0.0, 1.0);
    final maxV = income > expenses ? income : expenses;
    return SectionCard(
      title: tr('Jahr $year', 'Year $year'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GradientRing(
                value: ratio,
                colors: c.pink,
                label: income <= 0 ? '–' : '${(ratio * 100).round()}%',
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BigNumber(Money.format(profit)),
                    const SizedBox(height: 6),
                    Text(
                      profit >= 0
                          ? tr('Gewinn in CHF', 'Profit in CHF')
                          : tr('Verlust in CHF', 'Loss in CHF'),
                      style: TextStyle(color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _BarRow(
            label: tr('Einnahmen', 'Income'),
            value: income,
            max: maxV,
            colors: c.mint,
          ),
          const SizedBox(height: 14),
          _BarRow(
            label: tr('Ausgaben', 'Expenses'),
            value: expenses,
            max: maxV,
            colors: c.sun,
          ),
        ],
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.max,
    required this.colors,
  });
  final String label;
  final int value, max;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: CapsLabel(label)),
            Text(
              Money.format(value),
              style: TextStyle(
                color: context.conti.muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        GradientBar(value: max <= 0 ? 0 : value / max, colors: colors),
      ],
    );
  }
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

/// Offene Aufgaben mit Ampel und aufgebrauchte Abos.
class _TasksCard extends StatelessWidget {
  const _TasksCard();

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final open = s.openTasks;
    final abos = s.usedUpSubscriptions;
    return SectionCard(
      title: tr('Aufgaben', 'Tasks'),
      trailing: TextButton(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TasksScreen())),
        child: Text(
          open.isEmpty
              ? tr('Öffnen', 'Open')
              : tr('Alle (${open.length})', 'All (${open.length})'),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final o in abos)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => openOrderEditor(context, order: o),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      colors: [
                        for (final x in c.sun) x.withValues(alpha: 0.16),
                      ],
                    ),
                    border: Border.all(
                      color: c.sun.last.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.autorenew, color: c.sun.last),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Abo aufgebraucht', 'Lesson pack used up'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${s.client(o.clientId)?.displayName ?? o.title} · ${o.lessonsUsed}/${o.lessonsTotal}',
                              style: TextStyle(color: c.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      SubscriptionDots(order: o, size: 8),
                    ],
                  ),
                ),
              ),
            ),
          if (open.isEmpty && abos.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                tr('Alles erledigt.', 'All done.'),
                style: TextStyle(color: c.muted),
              ),
            ),
          for (final t in open.take(5)) TaskTile(task: t),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => editTask(context),
              icon: const Icon(Icons.add),
              label: Text(tr('Aufgabe', 'Task')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Verrechnete, noch nicht bezahlte Rechnungen (überfällige zuerst).
/// Ohne offene Rechnungen erscheint die Karte nicht.
class _InvoicesCard extends StatelessWidget {
  const _InvoicesCard();

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final today = Day.today();
    final open =
        s.orders.where((o) => o.status == OrderStatus.invoiced).toList()
          ..sort((a, b) => (a.dueDate ?? today).compareTo(b.dueDate ?? today));
    if (open.isEmpty) return const SizedBox.shrink();
    final sum = open.fold(0, (a, o) => a + o.total);
    final overdue = open.where((o) => o.overdue(today)).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SectionCard(
        title: tr('Offene Rechnungen', 'Open invoices'),
        trailing: Text(
          'CHF ${Money.format(sum)}',
          style: TextStyle(
            color: overdue > 0 ? c.minus : c.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Column(
          children: [
            for (final o in open.take(6))
              ListTile(
                dense: true,
                leading: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: o.overdue(today) ? c.sun : c.sky,
                    ),
                  ),
                ),
                title: Text(
                  '${o.invoiceNumber} · ${s.client(o.clientId)?.displayName ?? o.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  o.dueDate == null
                      ? ''
                      : o.overdue(today)
                      ? tr(
                          'seit ${Day.short(o.dueDate!)} überfällig',
                          'overdue since ${Day.short(o.dueDate!)}',
                        )
                      : tr(
                          'zahlbar bis ${Day.short(o.dueDate!)}',
                          'payable by ${Day.short(o.dueDate!)}',
                        ),
                  style: TextStyle(color: o.overdue(today) ? c.minus : c.muted),
                ),
                trailing: Text(
                  Money.format(o.total),
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                onTap: () => openOrderEditor(context, order: o),
              ),
          ],
        ),
      ),
    );
  }
}

/// Neue Buchung mit voreingestellter Art (für Schnellknöpfe).
Future<void> newEntryOf(BuildContext context, EntryKind kind) =>
    openEntryEditor(context, kind: kind);

/// Jahresabschluss: was für Steuern zurückzulegen ist, und der Weg zum Abschluss.
class _ClosingCard extends StatelessWidget {
  const _ClosingCard({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final today = Day.today();
    final prev = today.year - 1;
    // In der ersten Jahreshälfte ans Vorjahr erinnern, solange es offen ist.
    final remindPrev = year == today.year && today.month <= 6 && s.years.contains(prev) && !s.isYearClosed(prev);
    final r = s.reportOf(year);
    final percent = s.business.taxReservePercent;
    final reserve = r.businessIncome <= 0 ? 0 : (r.businessIncome * percent / 100).round();
    final closed = s.isYearClosed(year);
    return SectionCard(
      title: tr('Steuern und Abschluss', 'Taxes and accounts'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (remindPrev) ...[
            Row(
              children: [
                Icon(Icons.event_note_outlined, color: c.sky[1]),
                const SizedBox(width: 10),
                Expanded(child: Text(tr('Der Abschluss $prev ist noch offen.', 'The accounts for $prev are still open.'))),
                TextButton(onPressed: () => openClosingScreen(context, year: prev), child: Text(tr('Öffnen', 'Open'))),
              ],
            ),
            const Divider(height: 20),
          ],
          if (!closed) ...[
            CapsLabel(tr('Für Steuern und AHV zurücklegen', 'Set aside for taxes and AHV')),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: BigNumber(Money.format(reserve), size: 30)),
                TextButton(onPressed: () => _editPercent(context, s), child: Text('$percent %')),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Ungefähr $percent % vom Einkommen ${year == today.year ? 'bis heute' : year} (${Money.format(r.businessIncome)}). Eine Faustregel, keine Steuerrechnung.',
                'About $percent% of the income ${year == today.year ? 'so far' : 'in $year'} (${Money.format(r.businessIncome)}). A rule of thumb, not a tax calculation.',
              ),
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Icon(closed ? Icons.lock : Icons.fact_check_outlined, color: closed ? c.plus : c.muted, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  closed ? tr('Jahr $year abgeschlossen', 'Year $year closed') : tr('Jahresabschluss $year', 'Annual accounts $year'),
                ),
              ),
              TextButton(onPressed: () => openClosingScreen(context, year: year), child: Text(tr('Öffnen', 'Open'))),
            ],
          ),
        ],
      ),
    );
  }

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
}

/// Budget: geplanter Gewinn, Hochrechnung und die Zeilen, die Aufmerksamkeit brauchen.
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
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CapsLabel(tr('Geplanter Gewinn', 'Planned profit')),
                    Text(Money.format(r.plannedProfit), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w300)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CapsLabel(tr('Hochrechnung', 'Forecast')),
                    Text(Money.format(r.forecastProfit), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w300)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final row in rows.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 8),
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
