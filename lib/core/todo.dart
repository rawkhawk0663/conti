import 'conti_state.dart';
import 'dates.dart';
import 'deadlines.dart';
import 'model/crm.dart';
import 'model/entry.dart';

/// Was für ein Eintrag in „Zu erledigen“.
enum TodoKind { invoice, subscription, task, receipts, closing }

/// Wie dringend: jetzt (rot), bald (Ampel), später, warten (auf Zahlung).
enum TodoLevel { now, soon, later, waiting }

/// Ein Eintrag in „Zu erledigen“.
class TodoItem {
  TodoItem(this.kind, this.level, {this.order, this.task, this.year, this.count = 0, this.amount = 0, this.days});

  final TodoKind kind;
  final TodoLevel level;
  final Order? order;
  final Task? task;

  /// Jahr (fehlende Belege, Abschluss).
  final int? year;

  /// Anzahl (fehlende Belege).
  final int count;

  /// Betrag in Rappen (Rechnung, fehlende Belege).
  final int amount;

  /// Tage überfällig (Rechnung) bzw. bis zur Frist (Aufgabe).
  final int? days;
}

/// Sammelt alles, was zu tun ist, an einem Ort (Startseite und Seite „Zu erledigen“).
class Todos {
  /// Ausgaben ab diesem Betrag brauchen einen Beleg (in Rappen).
  static const receiptLimit = 2000;

  /// Nach einer Zahlungserinnerung so viele Tage warten, bevor sie wieder erscheint.
  static const reminderWait = 10;

  /// Geschäftliche Ausgaben ab [receiptLimit] ohne Beleg im Jahr [year], neueste zuerst.
  /// Privatbezüge und Buchungen, die nicht in Auswertungen zählen, brauchen keinen.
  static List<Entry> missingReceipts(ContiState s, int year) =>
      s.entries
          .where((e) => e.year == year && lacksReceipt(s, e))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  /// Geschäftliche Ausgabe ab [receiptLimit] ohne Beleg.
  static bool lacksReceipt(ContiState s, Entry e) =>
      e.kind == EntryKind.expense && e.attachments.isEmpty && s.businessAmount(e) >= receiptLimit;

  /// Jahre, deren fehlende Belege zählen: dieses und das letzte, solange sie offen sind.
  static List<int> receiptYears(ContiState s, {DateTime? today}) {
    final now = today ?? Day.today();
    return [for (final y in [now.year, now.year - 1]) if (!s.isYearClosed(y)) y];
  }

  static List<TodoItem> compute(ContiState s, {DateTime? today}) {
    final now = today ?? Day.today();
    final day = DateTime(now.year, now.month, now.day);
    final items = <TodoItem>[];

    // Rechnungen: überfällig = jetzt, sonst warten auf die Zahlung.
    for (final o in s.orders.where((o) => o.status == OrderStatus.invoiced)) {
      final overdue = o.overdue(day);
      final lastReminder = o.reminders.isEmpty ? null : (o.reminders.toList()..sort()).last;
      final reminded = lastReminder != null && !day.isAfter(lastReminder.add(const Duration(days: reminderWait)));
      items.add(
        TodoItem(
          TodoKind.invoice,
          overdue && !reminded ? TodoLevel.now : TodoLevel.waiting,
          order: o,
          amount: o.total,
          days: o.dueDate == null ? null : day.difference(o.dueDate!).inDays,
        ),
      );
    }

    for (final o in s.usedUpSubscriptions) {
      items.add(TodoItem(TodoKind.subscription, TodoLevel.soon, order: o));
    }

    for (final t in s.openTasks) {
      final u = Urgency.of(t, s.business.deadlineRules, today: day);
      final level = u.overdue
          ? TodoLevel.now
          : u.color != null
          ? TodoLevel.soon
          : TodoLevel.later;
      items.add(TodoItem(TodoKind.task, level, task: t, days: u.daysLeft));
    }

    for (final y in receiptYears(s, today: day)) {
      final missing = missingReceipts(s, y);
      if (missing.isEmpty) continue;
      items.add(
        TodoItem(
          TodoKind.receipts,
          y < now.year ? TodoLevel.now : TodoLevel.soon,
          year: y,
          count: missing.length,
          amount: missing.fold(0, (a, e) => a + e.amount),
        ),
      );
    }

    // In der ersten Jahreshälfte ans Vorjahr erinnern, solange es offen ist.
    final prev = now.year - 1;
    if (now.month <= 6 && s.years.contains(prev) && !s.isYearClosed(prev)) {
      items.add(TodoItem(TodoKind.closing, now.month >= 4 ? TodoLevel.now : TodoLevel.soon, year: prev));
    }

    // Stabil sortieren: nach Dringlichkeit, innerhalb gleich wie oben gesammelt
    // (überfällige Rechnungen nach Alter, Aufgaben nach Frist).
    int rank(TodoItem x) => x.level.index;
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final r = rank(a.$2).compareTo(rank(b.$2));
        if (r != 0) return r;
        if (a.$2.kind == TodoKind.invoice && b.$2.kind == TodoKind.invoice) {
          return (b.$2.days ?? 0).compareTo(a.$2.days ?? 0);
        }
        return a.$1.compareTo(b.$1);
      });
    return [for (final x in indexed) x.$2];
  }
}
