import 'package:flutter/material.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/deadlines.dart';
import '../../core/money.dart';
import '../../core/todo.dart';
import '../../widgets/context_menu.dart';
import '../../widgets/visuals.dart';
import '../closing/closing_screen.dart';
import '../entries/entry_editor.dart';
import '../entries/entry_tile.dart';
import '../invoices/invoice_actions.dart';
import '../orders/order_editor.dart';
import '../tasks/tasks.dart';

/// Farbe des Punkts: rot = jetzt, Ampel = bald, grau = später, türkis = warten.
Color todoColor(BuildContext context, TodoItem x) {
  final c = context.conti;
  return switch (x.level) {
    TodoLevel.now => c.minus,
    TodoLevel.soon =>
      x.task != null ? (Urgency.of(x.task!, ContiScope.of(context).business.deadlineRules).color ?? c.sun.first) : c.sun.first,
    TodoLevel.later => c.muted,
    TodoLevel.waiting => c.sky.first,
  };
}

/// Eine Zeile in „Zu erledigen“: Punkt, Titel, Zeile darunter und der passende Knopf.
class TodoRow extends StatelessWidget {
  const TodoRow({super.key, required this.item});
  final TodoItem item;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final x = item;
    final o = x.order;
    final who = o == null ? null : s.client(o.clientId)?.displayName;
    final (title, sub) = switch (x.kind) {
      TodoKind.invoice => (
        tr('Rechnung ${o!.invoiceNumber}', 'Invoice ${o.invoiceNumber}'),
        [
          ?who,
          if (x.level == TodoLevel.now)
            tr('${x.days} ${x.days == 1 ? 'Tag' : 'Tage'} überfällig', '${x.days} ${x.days == 1 ? 'day' : 'days'} overdue')
          else if (o.overdue(Day.today()) && o.reminders.isNotEmpty)
            tr('erinnert am ${Day.short((o.reminders.toList()..sort()).last)}', 'reminded on ${Day.short((o.reminders.toList()..sort()).last)}')
          else if (o.dueDate != null)
            tr('zahlbar bis ${Day.short(o.dueDate!)}', 'payable by ${Day.short(o.dueDate!)}'),
        ].join(' · '),
      ),
      TodoKind.subscription => (
        tr('Abo aufgebraucht', 'Lesson pack used up'),
        [?who, tr('${o!.lessonsUsed} von ${o.lessonsTotal}', '${o.lessonsUsed} of ${o.lessonsTotal}')].join(' · '),
      ),
      TodoKind.task => (
        x.task!.title,
        [
          s.client(x.task!.clientId)?.displayName ?? tr('Aufgabe', 'Task'),
          if (x.task!.due != null) Urgency.of(x.task!, s.business.deadlineRules).label,
        ].join(' · '),
      ),
      TodoKind.receipts => (
        x.count == 1 ? tr('1 Ausgabe ohne Beleg', '1 expense without receipt') : tr('${x.count} Ausgaben ohne Beleg', '${x.count} expenses without receipt'),
        tr('${x.year} · zusammen ${Money.format(x.amount)}', '${x.year} · together ${Money.format(x.amount)}'),
      ),
      TodoKind.closing => (
        tr('Jahresabschluss ${x.year}', 'Annual accounts ${x.year}'),
        tr('noch nicht abgeschlossen', 'not closed yet'),
      ),
    };
    final action = _action(context, x);
    return ContextMenuArea(
      onMenu: (at) => _menu(context, x, at),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(context, x),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(shape: BoxShape.circle, color: todoColor(context, x)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: x.level == TodoLevel.now ? c.minus : c.muted, fontSize: 13),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (action != null)
                action
              else if (x.kind == TodoKind.invoice)
                Text(Money.format(x.amount), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
        ),
      ),
    );
  }

  /// Der Knopf rechts (null = nur der Betrag).
  Widget? _action(BuildContext context, TodoItem x) {
    final s = ContiScope.read(context);
    final (String label, Future<void> Function() run)? a = switch (x.kind) {
      TodoKind.invoice when x.level == TodoLevel.now => (tr('Erinnern', 'Remind'), () => reminderFlow(context, x.order!)),
      TodoKind.invoice => null,
      TodoKind.subscription => (tr('Nächstes Abo', 'Next pack'), () => _nextSubscription(context, x)),
      TodoKind.task => (tr('Erledigt', 'Done'), () => toggleTask(s, x.task!)),
      TodoKind.receipts => (tr('Ansehen', 'View'), () => _open(context, x)),
      TodoKind.closing => (tr('Öffnen', 'Open'), () => _open(context, x)),
    };
    if (a == null) return null;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: const StadiumBorder(),
      ),
      onPressed: a.$2,
      child: Text(a.$1),
    );
  }

  static Future<void> _nextSubscription(BuildContext context, TodoItem x) async {
    final s = ContiScope.read(context);
    final next = await createNextSubscription(s, x.order!);
    if (context.mounted) await openOrderEditor(context, order: next);
  }

  /// Antippen der Zeile: das Ding selbst öffnen.
  static Future<void> _open(BuildContext context, TodoItem x) async {
    switch (x.kind) {
      case TodoKind.invoice || TodoKind.subscription:
        await openOrderEditor(context, order: x.order);
      case TodoKind.task:
        await editTask(context, task: x.task);
      case TodoKind.receipts:
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MissingReceiptsScreen(year: x.year!)));
      case TodoKind.closing:
        openClosingScreen(context, year: x.year);
    }
  }

  static Future<void> _menu(BuildContext context, TodoItem x, Offset? at) async {
    if (x.kind == TodoKind.task) return showTaskMenu(context, x.task!, at: at);
    final s = ContiScope.read(context);
    final choice = await showContextMenu<String>(
      context,
      at: at,
      actions: [
        MenuAction('open', Icons.open_in_new, tr('Öffnen', 'Open')),
        if (x.kind == TodoKind.invoice) ...[
          MenuAction('remind', Icons.mark_email_unread_outlined, tr('Zahlungserinnerung', 'Payment reminder')),
          MenuAction('paid', Icons.payments_outlined, tr('Zahlung erfassen', 'Record payment')),
        ],
        if (x.kind == TodoKind.subscription) MenuAction('next', Icons.autorenew, tr('Nächstes Abo anlegen', 'Create next pack')),
      ],
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'open':
        await _open(context, x);
      case 'remind':
        await reminderFlow(context, s.order(x.order!.id) ?? x.order!);
      case 'paid':
        await recordPaymentFlow(context, s.order(x.order!.id) ?? x.order!);
      case 'next':
        await _nextSubscription(context, x);
    }
  }
}

/// Karte auf der Startseite: die dringendsten Einträge.
class TodoCard extends StatelessWidget {
  const TodoCard({super.key, this.max = 5});
  final int max;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    // „Warten auf Zahlung“ ist nichts zu tun: steht nur auf der ganzen Seite.
    final all = Todos.compute(s).where((x) => x.level != TodoLevel.waiting).toList();
    final urgent = all.where((x) => x.level == TodoLevel.now).length;
    return SectionCard(
      title: tr('Zu erledigen', 'To do'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (all.isNotEmpty)
            // Zähler im Gelb-Pink-Verlauf (fällig), dunkle Schrift für guten Kontrast.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: urgent > 0 ? c.sun : [c.muted, c.muted]),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${all.length}',
                style: const TextStyle(color: Color(0xFF2A1600), fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
          TextButton(onPressed: () => openTodoScreen(context), child: Text(tr('Alle', 'All'))),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(tr('Alles erledigt.', 'All done.'), style: TextStyle(color: c.muted)),
            ),
          for (final x in all.take(max)) TodoRow(item: x),
          if (all.length > max)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Text(
                tr('und ${all.length - max} weitere', 'and ${all.length - max} more'),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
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

Future<void> openTodoScreen(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TodoScreen()));

/// Alles, was zu tun ist, nach Dringlichkeit gruppiert.
class TodoScreen extends StatelessWidget {
  const TodoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final all = Todos.compute(s);
    final groups = [
      (TodoLevel.now, tr('Jetzt', 'Now')),
      (TodoLevel.soon, tr('Bald', 'Soon')),
      (TodoLevel.later, tr('Später', 'Later')),
      (TodoLevel.waiting, tr('Warten auf Zahlung', 'Waiting for payment')),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Zu erledigen', 'To do'))),
      floatingActionButton: GradientFab(label: tr('Aufgabe', 'Task'), icon: Icons.add, onPressed: () => editTask(context)),
      body: all.isEmpty
          ? EmptyState(
              icon: Icons.task_alt,
              title: tr('Alles erledigt', 'All done'),
              text: tr(
                'Hier erscheinen überfällige Rechnungen, aufgebrauchte Abos, Aufgaben und Ausgaben ohne Beleg.',
                'Overdue invoices, used-up lesson packs, tasks and expenses without a receipt show up here.',
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  children: [
                    for (final (level, label) in groups)
                      if (all.any((x) => x.level == level)) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                          child: Text(label, style: TextStyle(color: c.muted, fontWeight: FontWeight.w600)),
                        ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(children: [for (final x in all.where((x) => x.level == level)) TodoRow(item: x)]),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// Geschäftliche Ausgaben ohne Beleg eines Jahres. Antippen öffnet die Buchung,
/// dort „Scannen“, „Foto“ oder „Datei“.
class MissingReceiptsScreen extends StatelessWidget {
  const MissingReceiptsScreen({super.key, required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final list = Todos.missingReceipts(s, year);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ohne Beleg $year', 'No receipt $year'))),
      body: list.isEmpty
          ? EmptyState(
              icon: Icons.task_alt,
              title: tr('Alle Belege da', 'All receipts there'),
              text: tr('Jede Ausgabe ab CHF 20 in $year hat einen Beleg.', 'Every expense from CHF 20 in $year has a receipt.'),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
                      child: Text(
                        tr(
                          'Belege musst du 10 Jahre aufbewahren. Tippe auf eine Buchung und hänge den Beleg an. Ausgaben unter CHF 20 und Privatbezüge zählen hier nicht.',
                          'You must keep receipts for 10 years. Tap an entry and attach the receipt. Expenses under CHF 20 and private withdrawals do not count here.',
                        ),
                        style: TextStyle(color: c.muted),
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [for (final e in list) EntryTile(entry: e, onTap: () => openEntryEditor(context, entry: e))],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
