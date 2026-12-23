import 'package:flutter/material.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/entry.dart';
import '../../core/model/synced.dart';
import '../../core/todo.dart';
import '../../widgets/context_menu.dart';
import '../../widgets/visuals.dart';
import 'entry_editor.dart';

/// Eine Zeile in der Buchungsliste.
class EntryTile extends StatelessWidget {
  const EntryTile({super.key, required this.entry, required this.onTap});

  final Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final e = entry;
    final (colors, icon) = entryLook(context, e.kind);
    final String sub;
    if (e.kind == EntryKind.transfer) {
      sub =
          '${s.account(e.accountId)?.name ?? '?'} → ${s.account(e.toAccountId)?.name ?? '?'}';
    } else {
      final cat = e.splits.isNotEmpty
          ? tr('Aufgeteilt (${e.splits.length})', 'Split (${e.splits.length})')
          : s.categoryLabel(e.categoryId);
      final acc = s.account(e.accountId)?.name;
      sub = acc == null ? cat : '$cat · $acc';
    }
    return ContextMenuArea(
      onMenu: (at) => showEntryMenu(context, e, at: at),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              GradientTile(colors: colors, icon: icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.text.isEmpty
                          ? tr('Ohne Text', 'No description')
                          : e.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${Day.short(e.date)} · $sub',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (e.attachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(Icons.attach_file, size: 18, color: c.muted),
                ),
              const SizedBox(width: 8),
              e.kind == EntryKind.transfer
                  ? AmountText(e.amount, colored: false, sign: false)
                  : AmountText(e.signedAmount),
            ],
          ),
        ),
      ),
    );
  }
}

/// Farbe und Symbol einer Buchungsart: Einnahme Mint, Ausgabe Gelb-Pink, Umbuchung Türkis.
(List<Color>, IconData) entryLook(BuildContext context, EntryKind kind) {
  final c = context.conti;
  return switch (kind) {
    EntryKind.income => (c.mint, Icons.south_west),
    EntryKind.expense => (c.sun, Icons.north_east),
    EntryKind.transfer => (c.sky, Icons.swap_horiz),
  };
}

/// Spaltenbreiten der Buchungstabelle (breite Fenster).
const _dateW = 72.0, _receiptW = 92.0, _amountW = 130.0;

/// Kopfzeile der Buchungstabelle.
class EntryTableHeader extends StatelessWidget {
  const EntryTableHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: context.conti.muted, fontSize: 12);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      child: Row(
        children: [
          SizedBox(width: _dateW, child: Text(tr('Datum', 'Date'), style: style)),
          Expanded(flex: 5, child: Text(tr('Buchung', 'Entry'), style: style)),
          Expanded(flex: 2, child: Text(tr('Konto', 'Account'), style: style)),
          SizedBox(width: _receiptW, child: Text(tr('Beleg', 'Receipt'), style: style)),
          SizedBox(width: _amountW, child: Text(tr('Betrag', 'Amount'), style: style, textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}

/// Eine Zeile der Buchungstabelle: Datum, Kachel mit Text und Kategorie,
/// Konto, Beleg (Büroklammer oder „fehlt“), Betrag.
class EntryTableRow extends StatelessWidget {
  const EntryTableRow({super.key, required this.entry, required this.onTap, this.first = false});

  final Entry entry;
  final VoidCallback onTap;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final e = entry;
    final (colors, icon) = entryLook(context, e.kind);
    final d = e.date;
    final date = '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';
    final cat = switch (e.kind) {
      EntryKind.transfer => tr('Umbuchung', 'Transfer'),
      _ when e.splits.isNotEmpty => tr('Aufgeteilt (${e.splits.length})', 'Split (${e.splits.length})'),
      _ => s.categoryLabel(e.categoryId),
    };
    final account = e.kind == EntryKind.transfer
        ? '${s.account(e.accountId)?.name ?? '?'} → ${s.account(e.toAccountId)?.name ?? '?'}'
        : s.account(e.accountId)?.name ?? '';
    final Widget receipt;
    if (e.attachments.isNotEmpty) {
      receipt = Row(
        children: [
          Icon(Icons.attach_file, size: 17, color: c.sky.first),
          if (e.attachments.length > 1) Text('${e.attachments.length}', style: TextStyle(color: c.muted, fontSize: 12)),
        ],
      );
    } else if (Todos.lacksReceipt(s, e)) {
      receipt = Row(
        children: [
          GradientDot(colors: c.sun),
          const SizedBox(width: 6),
          Text(tr('fehlt', 'missing'), style: TextStyle(color: c.sun.last, fontSize: 12.5)),
        ],
      );
    } else {
      receipt = const SizedBox.shrink();
    }
    return ContextMenuArea(
      onMenu: (at) => showEntryMenu(context, e, at: at),
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: c.line))),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: _dateW,
                child: Text(date, style: TextStyle(color: c.muted, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    GradientTile(colors: colors, icon: icon, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.text.isEmpty ? tr('Ohne Text', 'No description') : e.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                          Text(cat, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted, fontSize: 12.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(account, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted)),
              ),
              SizedBox(width: _receiptW, child: receipt),
              SizedBox(
                width: _amountW,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: e.kind == EntryKind.transfer
                      ? AmountText(e.amount, colored: false, sign: false)
                      : AmountText(e.signedAmount),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Menü einer Buchung: Bearbeiten, als neue Buchung kopieren, löschen.
/// [at]: Stelle für das Menü (Rechtsklick), null = Blatt von unten.
Future<void> showEntryMenu(BuildContext context, Entry e, {Offset? at}) async {
  final s = ContiScope.read(context);
  final choice = await showContextMenu<String>(
    context,
    at: at,
    actions: [
      MenuAction('edit', Icons.edit_outlined, tr('Bearbeiten', 'Edit')),
      MenuAction(
        'copy',
        Icons.copy_outlined,
        tr('Als neue Buchung kopieren', 'Copy as new entry'),
      ),
      MenuAction(
        'delete',
        Icons.delete_outline,
        tr('Löschen', 'Delete'),
        danger: true,
      ),
    ],
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'edit':
      await openEntryEditor(context, entry: e);
    case 'copy':
      final c = Entry.fromJson({
        ...e.toJson(),
        'id': newId(),
        'attachments': <dynamic>[],
      })..date = Day.today();
      await openEntryEditor(context, entry: c, isNew: true);
    case 'delete':
      await deleteWithUndo(context, s, e);
  }
}

/// Löschen mit „Rückgängig“.
Future<void> deleteWithUndo(BuildContext context, ContiState s, Entry e) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await s.deleteEntry(e);
  } on YearClosedException catch (err) {
    messenger.showSnackBar(SnackBar(content: Text(err.message)));
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text(tr('Buchung gelöscht', 'Entry deleted')),
      persist: false,
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: tr('Rückgängig', 'Undo'),
        onPressed: () => s.restoreEntry(e),
      ),
    ),
  );
}
