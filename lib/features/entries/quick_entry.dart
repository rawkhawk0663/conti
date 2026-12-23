import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/error_log.dart';
import '../../app/l10n.dart';
import '../../app/scanner.dart';
import '../../app/theme.dart';
import '../../core/category_hints.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/entry.dart';
import '../../core/model/synced.dart';
import '../../core/money.dart';
import '../../widgets/visuals.dart';
import 'entry_editor.dart';

/// „Buchung“-Knopf: am Handy das kleine Blatt zum schnellen Erfassen,
/// am Computer (und bei Umbuchungen) das ganze Formular.
Future<void> newEntry(BuildContext context, {EntryKind? kind}) {
  final phone = (Platform.isAndroid || Platform.isIOS) && MediaQuery.sizeOf(context).shortestSide < 600;
  if (!phone || kind == EntryKind.transfer) return openEntryEditor(context, kind: kind);
  return showQuickEntry(context, kind: kind ?? EntryKind.expense);
}

/// Blatt von unten: Betrag mit Zahlentasten, Text, Kategorie als Knöpfe
/// (mit Vorschlag aus dem Text), Konto, Beleg. „Alle Angaben“ öffnet das Formular.
Future<void> showQuickEntry(BuildContext context, {EntryKind kind = EntryKind.expense}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => QuickEntrySheet(kind: kind),
);

class QuickEntrySheet extends StatefulWidget {
  const QuickEntrySheet({super.key, required this.kind});
  final EntryKind kind;

  @override
  State<QuickEntrySheet> createState() => _QuickEntrySheetState();
}

class _QuickEntrySheetState extends State<QuickEntrySheet> {
  late EntryKind _kind = widget.kind;
  String _amount = '';
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  DateTime _date = Day.today();
  String? _categoryId;

  /// Kategorie selbst gewählt: dann schlägt Conti nichts mehr vor.
  bool _picked = false;
  bool _suggested = false;
  String _accountId = '';
  final List<Attachment> _attachments = [];

  /// Belege gehören jetzt zu einer Buchung (gesichert oder ans Formular übergeben).
  bool _handedOver = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = ContiScope.read(context);
    final last = s.device.lastAccountId;
    _accountId = (s.activeAccounts.where((a) => a.id == last).firstOrNull ?? s.activeAccounts.firstOrNull)?.id ?? '';
    _textFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    if (!_handedOver) {
      // Abgebrochen: schon kopierte Belege wieder wegräumen.
      final s = ContiScope.read(context);
      for (final a in _attachments) {
        File(s.dataPath(a.file)).delete().catchError((_) => File(''));
      }
    }
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _key(String k) {
    setState(() {
      _error = null;
      if (k == '⌫') {
        if (_amount.isNotEmpty) _amount = _amount.substring(0, _amount.length - 1);
        return;
      }
      final dot = _amount.indexOf('.');
      if (k == '.') {
        if (dot < 0) _amount = _amount.isEmpty ? '0.' : '$_amount.';
        return;
      }
      if (dot >= 0 && _amount.length - dot > 2) return; // höchstens zwei Stellen nach dem Punkt
      if (dot < 0 && _amount.replaceAll('0', '').isEmpty && k == '0') return; // keine führenden Nullen
      if (dot < 0 && _amount.length >= 7) return;
      _amount = _amount == '0' ? k : '$_amount$k';
    });
  }

  void _onText(String t) {
    if (_picked) return;
    final s = ContiScope.read(context);
    final id = CategoryHints.suggest(s.entries, t, kind: _kind);
    setState(() {
      _categoryId = id != null && s.category(id) != null ? id : null;
      _suggested = _categoryId != null;
    });
  }

  Entry _draft() => Entry(
    id: newId(),
    date: _date,
    kind: _kind,
    amount: Money.parse(_amount) ?? 0,
    text: _text.text.trim(),
    accountId: _accountId,
    categoryId: _categoryId,
    attachments: [..._attachments],
  );

  Future<void> _save() async {
    final s = ContiScope.read(context);
    final amount = Money.parse(_amount);
    if (amount == null || amount <= 0) {
      setState(() => _error = tr('Bitte einen Betrag eintippen.', 'Please type an amount.'));
      return;
    }
    if (s.accounts.isNotEmpty && s.account(_accountId) == null) {
      setState(() => _error = tr('Bitte ein Konto wählen.', 'Please choose an account.'));
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await s.saveEntry(_draft());
      _handedOver = true;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          persist: false,
          content: Text(
            _kind == EntryKind.income
                ? tr('Einnahme ${Money.format(amount)} gesichert', 'Income ${Money.format(amount)} saved')
                : tr('Ausgabe ${Money.format(amount)} gesichert', 'Expense ${Money.format(amount)} saved'),
          ),
        ),
      );
    } on YearClosedException catch (e) {
      setState(() {
        _saving = false;
        _error = e.message;
      });
    } catch (e, st) {
      ErrorLog.record(e, st, where: 'Schnell erfassen');
      setState(() {
        _saving = false;
        _error = tr('Speichern ging nicht: $e', 'Saving failed: $e');
      });
    }
  }

  /// Weiter im ganzen Formular, mit allem, was schon eingetippt ist.
  void _more() {
    final draft = _draft();
    final added = [..._attachments];
    final rootContext = Navigator.of(context).context;
    _handedOver = true;
    Navigator.of(context).pop();
    openEntryEditor(rootContext, entry: draft, isNew: true, added: added);
  }

  Future<void> _receipt() async {
    final a = ReceiptScanner.available
        ? await scanReceipt(context, year: _date.year)
        : await takeReceiptPhoto(context, year: _date.year);
    if (a != null && mounted) setState(() => _attachments.add(a));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(Day.today().year + 5, 12, 31),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _otherCategory() async {
    final s = ContiScope.read(context);
    final cats = s.categoryTree(income: _kind == EntryKind.income);
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (cat, depth) in cats)
                ListTile(
                  contentPadding: EdgeInsets.only(left: 20 + depth * 20.0, right: 20),
                  title: Text(cat.name),
                  selected: cat.id == _categoryId,
                  onTap: () => Navigator.pop(context, cat.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (id != null) {
      setState(() {
        _categoryId = id;
        _picked = true;
        _suggested = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final kindColors = _kind == EntryKind.income ? c.mint : c.sun;
    final since = DateTime(Day.today().year - 1, Day.today().month, 1);
    final frequent = CategoryHints.frequent(s.entries, kind: _kind, since: since)
        .where((id) => s.category(id) != null)
        .toList();
    final chips = [?_categoryId, ...frequent.where((id) => id != _categoryId)].take(6).toList();
    final typing = _textFocus.hasFocus;
    final today = Day.today();
    final dateLabel = _date == today ? tr('heute', 'today') : Day.short(_date);

    Widget chip(String label, bool on, VoidCallback onTap) => ChoiceChip(
      label: Text(label),
      selected: on,
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GradientSegments<EntryKind>(
                  expand: false,
                  items: [(EntryKind.expense, tr('Ausgabe', 'Expense')), (EntryKind.income, tr('Einnahme', 'Income'))],
                  selected: _kind,
                  colorsOf: (k) => k == EntryKind.income ? c.mint : c.sun,
                  onSelected: _setKind,
                ),
                TextButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event, size: 18), label: Text(dateLabel)),
              ],
            ),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => _textFocus.unfocus(),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('CHF', style: TextStyle(color: c.muted)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _amount.isEmpty ? '0.00' : _amount,
                      style: TextStyle(
                        fontSize: 42,
                        fontWeight: FontWeight.w300,
                        color: _amount.isEmpty ? c.muted : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            GradientBar(value: 1, colors: kindColors, height: 3),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              focusNode: _textFocus,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: tr('Text', 'Description'),
                hintText: _kind == EntryKind.income
                    ? tr('z. B. Konzert Musikschule', 'e.g. Concert music school')
                    : tr('z. B. Saiten, Musikhaus', 'e.g. Strings, music shop'),
                isDense: true,
              ),
              onChanged: _onText,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final id in chips)
                  chip(
                    id == _categoryId && _suggested ? '${s.category(id)!.name} ✓' : s.category(id)!.name,
                    id == _categoryId,
                    () => setState(() {
                      _categoryId = id == _categoryId ? null : id;
                      _picked = true;
                      _suggested = false;
                    }),
                  ),
                ActionChip(label: Text(tr('Andere …', 'Other …')), onPressed: _otherCategory),
              ],
            ),
            if (s.activeAccounts.length > 1) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(tr('Konto', 'Account'), style: TextStyle(color: c.muted)),
                  for (final a in s.activeAccounts) chip(a.name, a.id == _accountId, () => setState(() => _accountId = a.id)),
                ],
              ),
            ],
            if (!typing) ...[
              const SizedBox(height: 10),
              _Keypad(onKey: _key),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _more,
                      child: Text(tr('Alle Angaben', 'All details'), overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: ReceiptScanner.available ? tr('Beleg scannen', 'Scan receipt') : tr('Beleg fotografieren', 'Photograph receipt'),
                  onPressed: _receipt,
                  icon: Badge(
                    isLabelVisible: _attachments.isNotEmpty,
                    label: Text('${_attachments.length}'),
                    child: Icon(ReceiptScanner.available ? Icons.document_scanner_outlined : Icons.photo_camera_outlined, color: c.sky.last),
                  ),
                ),
                const SizedBox(width: 6),
                GradientButton(label: tr('Sichern', 'Save'), icon: Icons.check, onPressed: _saving ? null : _save),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _setKind(EntryKind k) {
    if (k == _kind) return;
    setState(() {
      _kind = k;
      _categoryId = null;
      _picked = false;
      _suggested = false;
    });
    _onText(_text.text);
  }
}

/// Zahlentasten für den Betrag (das Handy-Tastenfeld würde das Blatt verdecken).
class _Keypad extends StatelessWidget {
  const _Keypad({required this.onKey});
  final void Function(String) onKey;

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', '⌫'];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 2.6,
      children: [
        for (final k in keys)
          Material(
            color: c.cardHigh,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onKey(k),
              child: Center(
                child: k == '⌫'
                    ? const Icon(Icons.backspace_outlined, size: 20)
                    : Text(k, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w400)),
              ),
            ),
          ),
      ],
    );
  }
}
