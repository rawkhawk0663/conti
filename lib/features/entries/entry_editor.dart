import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../../app/error_log.dart';
import '../../app/scanner.dart';
import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/conti_state.dart';
import '../../core/dates.dart';
import '../../core/model/category.dart';
import '../../core/model/closing.dart';
import '../../core/model/entry.dart';
import '../../core/model/synced.dart';
import '../../core/money.dart';
import '../../widgets/visuals.dart';

/// Buchung erfassen oder ändern (eigene Seite, auf dem Handy bildschirmfüllend).
/// [added]: Belege, die schon kopiert wurden, aber noch zu keiner gesicherten
/// Buchung gehören (werden beim Abbrechen wieder weggeräumt).
Future<void> openEntryEditor(BuildContext context, {Entry? entry, EntryKind? kind, bool isNew = false, List<Attachment> added = const []}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => EntryEditor(entry: entry, kind: kind, isNew: isNew || entry == null, added: added),
    ),
  );
}

/// Quittung scannen (Android): Rand erkennen, gerade ziehen, als PDF im
/// Belegordner ablegen. null = abgebrochen oder ging nicht (Hinweis erscheint).
Future<Attachment?> scanReceipt(BuildContext context, {required int year}) async {
  final s = ContiScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  // Lädt Google Play den Scanner zum ersten Mal, kann es etwas dauern.
  var waited = false;
  final timer = Timer(const Duration(seconds: 2), () {
    waited = true;
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('Einen Moment, der Scanner wird vorbereitet …', 'One moment, the scanner is being prepared …')),
        duration: const Duration(seconds: 30),
      ),
    );
  });
  try {
    final bytes = await ReceiptScanner.scanPdf();
    timer.cancel();
    if (waited) messenger.hideCurrentSnackBar();
    if (bytes == null) return null;
    return await s.addAttachmentBytes(bytes: bytes, name: 'Beleg ${Day.toKey(DateTime.now())}.pdf', year: year);
  } catch (e, st) {
    timer.cancel();
    if (waited) messenger.hideCurrentSnackBar();
    ErrorLog.record(e, st, where: 'Beleg scannen');
    final reason = e is ScannerUnavailable ? e.reason : '$e';
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(
          tr(
            'Scannen ging nicht. Nimm stattdessen „Foto“.\nGrund: $reason',
            'Scanning did not work. Use “Photo” instead.\nReason: $reason',
          ),
        ),
      ),
    );
    return null;
  }
}

/// Beleg mit der Kamera fotografieren. null = abgebrochen oder ging nicht.
Future<Attachment?> takeReceiptPhoto(BuildContext context, {required int year}) async {
  final s = ContiScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 2400);
    if (x == null) return null;
    final name = 'Beleg ${Day.toKey(DateTime.now())}${p.extension(x.name).isEmpty ? '.jpg' : p.extension(x.name)}';
    return await s.addAttachmentBytes(bytes: await x.readAsBytes(), name: name, year: year);
  } catch (e, st) {
    ErrorLog.record(e, st, where: 'Foto aufnehmen');
    messenger.showSnackBar(SnackBar(content: Text(tr('Die Kamera liess sich nicht öffnen.', 'The camera could not be opened.'))));
    return null;
  }
}

class EntryEditor extends StatefulWidget {
  const EntryEditor({super.key, this.entry, this.kind, required this.isNew, this.added = const []});

  final Entry? entry;
  final EntryKind? kind;
  final bool isNew;
  final List<Attachment> added;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _SplitRow {
  _SplitRow({this.categoryId, String amount = '', String text = ''})
    : amount = TextEditingController(text: amount),
      text = TextEditingController(text: text);
  String? categoryId;
  final TextEditingController amount;
  final TextEditingController text;
}

class _EntryEditorState extends State<EntryEditor> {
  late Entry _e;
  late int? _originalYear;
  final _amount = TextEditingController();
  final _text = TextEditingController();
  final _number = TextEditingController();
  final _notes = TextEditingController();
  final _assetName = TextEditingController();
  final _assetRate = TextEditingController();

  /// Anschaffung, die über mehrere Jahre abgeschrieben wird (null = normale Ausgabe).
  AssetInfo? _asset;
  final List<_SplitRow> _splits = [];
  bool _split = false;
  bool _saving = false;
  bool _showMore = false;

  /// In dieser Sitzung neu hinzugefügte Belege (werden beim Abbrechen wieder weggeräumt).
  final List<Attachment> _added = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _added.addAll(widget.added);
    final s = ContiScope.read(context);
    final src = widget.entry;
    if (src != null) {
      _e = src.copy();
      _originalYear = widget.isNew ? null : src.year;
    } else {
      final last = s.device.lastAccountId;
      final acc = s.activeAccounts.where((a) => a.id == last).firstOrNull ?? s.activeAccounts.firstOrNull;
      _e = Entry(id: newId(), date: Day.today(), kind: widget.kind ?? EntryKind.expense, amount: 0, accountId: acc?.id ?? '');
      _originalYear = null;
    }
    if (_e.amount > 0) _amount.text = Money.forInput(_e.amount);
    _text.text = _e.text;
    _number.text = _e.number;
    _notes.text = _e.notes;
    if (_e.splits.isNotEmpty) {
      _split = true;
      for (final x in _e.splits) {
        _splits.add(_SplitRow(categoryId: x.categoryId, amount: Money.forInput(x.amount), text: x.text));
      }
    }
    _showMore = _e.number.isNotEmpty || _e.notes.isNotEmpty || _e.clientId != null || _e.excludeFromReports;
    _asset = AssetInfo.fromJson(_e.asset);
    _assetName.text = _asset?.name ?? '';
    _assetRate.text = '${_asset?.rate ?? ''}';
  }

  /// Buchung in einem abgeschlossenen Jahr: nur ansehen.
  bool get _locked => _originalYear != null && ContiScope.read(context).isYearClosed(_originalYear!);

  @override
  void dispose() {
    for (final c in [_amount, _text, _number, _notes, _assetName, _assetRate]) {
      c.dispose();
    }
    for (final r in _splits) {
      r.amount.dispose();
      r.text.dispose();
    }
    super.dispose();
  }

  int get _splitSum => _splits.fold(0, (a, r) => a + (Money.parse(r.amount.text) ?? 0));

  Future<void> _save() async {
    final s = ContiScope.read(context);
    final amount = Money.parse(_amount.text);
    String? err;
    if (amount == null || amount <= 0) {
      err = tr('Bitte einen Betrag eingeben, z. B. 36.80.', 'Please enter an amount, e.g. 36.80.');
    } else if (s.accounts.isNotEmpty && s.account(_e.accountId) == null) {
      err = tr('Bitte ein Konto wählen.', 'Please choose an account.');
    } else if (_e.kind == EntryKind.transfer && (_e.toAccountId == null || _e.toAccountId == _e.accountId)) {
      err = tr('Bitte ein anderes Zielkonto wählen.', 'Please choose a different target account.');
    } else if (_split && _e.kind != EntryKind.transfer) {
      if (_splits.any((r) => r.categoryId == null || (Money.parse(r.amount.text) ?? 0) <= 0)) {
        err = tr('Jeder Teil braucht eine Kategorie und einen Betrag.', 'Each part needs a category and an amount.');
      } else if (_splitSum != amount) {
        err = tr(
          'Die Teile ergeben ${Money.format(_splitSum)}, der Betrag ist ${Money.format(amount)}.',
          'The parts add up to ${Money.format(_splitSum)}, the amount is ${Money.format(amount)}.',
        );
      }
    }
    final asset = _e.kind == EntryKind.expense && !_split ? _asset : null;
    if (err == null && asset != null && asset.method != DepMethod.immediate) {
      final rate = int.tryParse(_assetRate.text.trim());
      if (rate == null || rate < 1 || rate > 100) {
        err = tr('Bitte einen Satz zwischen 1 und 100 % eingeben.', 'Please enter a rate between 1 and 100%.');
      } else {
        asset.rate = rate;
      }
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    if (asset != null) asset.name = _assetName.text.trim().isEmpty ? _text.text.trim() : _assetName.text.trim();
    _e.asset = asset?.toJson();
    _e
      ..amount = amount!
      ..text = _text.text.trim()
      ..number = _number.text.trim()
      ..notes = _notes.text.trim();
    if (_e.kind == EntryKind.transfer) {
      _e
        ..categoryId = null
        ..splits = [];
    } else {
      _e.toAccountId = null;
      if (_split) {
        _e
          ..categoryId = null
          ..splits = [
            for (final r in _splits) EntrySplit(categoryId: r.categoryId!, amount: Money.parse(r.amount.text)!, text: r.text.text.trim()),
          ];
      } else {
        _e.splits = [];
      }
    }
    setState(() => _saving = true);
    try {
      await s.saveEntry(_e, previousYear: _originalYear);
      _added.clear();
      if (mounted) Navigator.pop(context);
    } on YearClosedException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    } catch (e, st) {
      ErrorLog.record(e, st, where: 'Buchung sichern');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = tr('Speichern ging nicht: $e', 'Saving failed: $e');
        });
      }
    }
  }

  /// Beim Verlassen ohne Speichern neu kopierte Belege wieder löschen.
  Future<void> _discardAdded() async {
    final s = ContiScope.read(context);
    for (final a in _added) {
      try {
        await File(s.dataPath(a.file)).delete();
      } catch (_) {}
    }
    _added.clear();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _e.date,
      firstDate: DateTime(2000),
      lastDate: DateTime(Day.today().year + 5, 12, 31),
    );
    if (d != null) setState(() => _e.date = d);
  }

  Future<void> _addFiles() async {
    final s = ContiScope.read(context);
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: tr('Belege', 'Receipts'),
          extensions: const ['pdf', 'jpg', 'jpeg', 'png', 'heic', 'webp'],
          mimeTypes: const ['application/pdf', 'image/*'],
          uniformTypeIdentifiers: const ['com.adobe.pdf', 'public.image'],
        ),
      ],
    );
    for (final f in files) {
      final a = await s.addAttachmentBytes(bytes: await f.readAsBytes(), name: f.name, year: _e.date.year);
      _added.add(a);
      setState(() => _e.attachments.add(a));
    }
  }

  Future<void> _scan() async {
    final a = await scanReceipt(context, year: _e.date.year);
    if (a == null) return;
    _added.add(a);
    if (mounted) setState(() => _e.attachments.add(a));
  }

  Future<void> _takePhoto() async {
    final a = await takeReceiptPhoto(context, year: _e.date.year);
    if (a == null) return;
    _added.add(a);
    if (mounted) setState(() => _e.attachments.add(a));
  }

  Future<void> _open(Attachment a) async {
    final s = ContiScope.read(context);
    final r = await OpenFilex.open(s.dataPath(a.file));
    if (r.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Öffnen ging nicht: ${r.message}', 'Could not open: ${r.message}'))));
    }
  }

  Future<void> _delete() async {
    final s = ContiScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Buchung löschen?', 'Delete entry?')),
        content: Text(
          tr(
            'Die Buchung verschwindet aus der Liste. Die Belege bleiben im Datenordner aufbewahrt.',
            'The entry disappears from the list. Its receipts stay in the data folder.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Abbrechen', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Löschen', 'Delete'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await s.deleteEntry(_e);
    } on YearClosedException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final transfer = _e.kind == EntryKind.transfer;
    final cats = s.categoryTree(income: _e.kind == EntryKind.income);
    final accounts = s.accounts.where((a) => !a.archived || a.id == _e.accountId || a.id == _e.toAccountId).toList();
    final isMobile = Platform.isAndroid || Platform.isIOS;
    final kindColors = switch (_e.kind) {
      EntryKind.income => c.mint,
      EntryKind.expense => c.sun,
      EntryKind.transfer => c.sky,
    };

    final addButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (ReceiptScanner.available)
          FilledButton.tonalIcon(
            onPressed: _scan,
            icon: const Icon(Icons.document_scanner_outlined),
            label: Text(tr('Scannen', 'Scan')),
          ),
        if (isMobile)
          OutlinedButton.icon(
            onPressed: _takePhoto,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(tr('Foto', 'Photo')),
          ),
        OutlinedButton.icon(
          onPressed: _addFiles,
          icon: const Icon(Icons.attach_file),
          label: Text(_e.attachments.isEmpty ? tr('Datei', 'File') : tr('Weitere Datei', 'Add file')),
        ),
      ],
    );

    final locked = _locked;
    // Breit (Computer): Formular links, Beleg rechts gross. Die Leiste links ist rund 80 Punkte breit.
    final wide = MediaQuery.sizeOf(context).width >= 1080;
    final form = ListView(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 20, 8, wide ? 12 : 20, 40),
      children: [
        if (locked) ...[_LockedNote(year: _originalYear!), const SizedBox(height: 16)],
        IgnorePointer(
          ignoring: locked,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GradientSegments<EntryKind>(
                items: [
                  (EntryKind.income, tr('Einnahme', 'Income')),
                  (EntryKind.expense, tr('Ausgabe', 'Expense')),
                  (EntryKind.transfer, tr('Umbuchung', 'Transfer')),
                ],
                selected: _e.kind,
                colorsOf: (k) => switch (k) {
                  EntryKind.income => c.mint,
                  EntryKind.expense => c.sun,
                  EntryKind.transfer => c.sky,
                },
                onSelected: (k) => setState(() {
                  // Kategorie passt nicht mehr zur neuen Art: weg damit.
                  if ((k == EntryKind.income) != (_e.kind == EntryKind.income)) {
                    _e.categoryId = null;
                    for (final r in _splits) {
                      r.categoryId = null;
                    }
                  }
                  _e.kind = k;
                }),
              ),
              const SizedBox(height: 20),
              // Betrag
              Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: c.line),
                  color: c.cardHigh,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CapsLabel(tr('Betrag', 'Amount')),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _amount,
                      autofocus: widget.entry == null,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w300, fontFeatures: [FontFeature.tabularFigures()]),
                      decoration: InputDecoration(
                        hintText: '0.00',
                        prefixText: 'CHF  ',
                        prefixStyle: TextStyle(fontSize: 18, color: c.muted, fontWeight: FontWeight.w400),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 6),
                    GradientBar(value: 1, colors: kindColors, height: 3),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _labeled(tr('Text', 'Description'), TextField(
                controller: _text,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: transfer
                      ? tr('z. B. Bargeld einbezahlt', 'e.g. Cash deposit')
                      : tr('z. B. Saiten, Musikhaus', 'e.g. Strings, music shop'),
                ),
              )),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _labeled(tr('Datum', 'Date'), InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: InputDecoration(suffixIcon: Icon(Icons.event, color: c.muted), isDense: true),
                        child: Text(Day.short(_e.date)),
                      ),
                    )),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _labeled(transfer ? tr('Von Konto', 'From account') : tr('Konto', 'Account'), DropdownButtonFormField<String>(
                      initialValue: accounts.any((a) => a.id == _e.accountId) ? _e.accountId : null,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      style: Theme.of(context).textTheme.bodyLarge,
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(
                            value: a.id,
                            child: Text(a.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setState(() => _e.accountId = v ?? ''),
                    )),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (transfer)
                _labeled(tr('Auf Konto', 'To account'), DropdownButtonFormField<String>(
                  initialValue: accounts.any((a) => a.id == _e.toAccountId) ? _e.toAccountId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  style: Theme.of(context).textTheme.bodyLarge,
                  items: [for (final a in accounts.where((a) => a.id != _e.accountId)) DropdownMenuItem(value: a.id, child: Text(a.name))],
                  onChanged: (v) => setState(() => _e.toAccountId = v),
                ))
              else if (!_split)
                _labeled(tr('Kategorie', 'Category'), DropdownButtonFormField<String?>(
                  initialValue: cats.any((x) => x.$1.id == _e.categoryId) ? _e.categoryId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  style: Theme.of(context).textTheme.bodyLarge,
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('Ohne Kategorie', 'No category'))),
                    for (final (cat, depth) in cats)
                      DropdownMenuItem(
                        value: cat.id,
                        child: Padding(
                          padding: EdgeInsets.only(left: depth * 18.0),
                          child: Text(cat.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _e.categoryId = v),
                )),
              if (!transfer) ...[
                if (_split) ..._splitEditor(cats),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: Icon(_split ? Icons.call_merge : Icons.call_split),
                    label: Text(
                      _split ? tr('Nicht aufteilen', 'Don’t split') : tr('Auf mehrere Kategorien aufteilen', 'Split across categories'),
                    ),
                    onPressed: () => setState(() {
                      _split = !_split;
                      if (_split && _splits.isEmpty) {
                        _splits.add(_SplitRow(categoryId: _e.categoryId, amount: _amount.text));
                        _splits.add(_SplitRow());
                      }
                    }),
                  ),
                ),
                if (_e.kind == EntryKind.expense && !_split) _assetEditor(),
              ],
            ],
          ),
        ),
        if (!wide) ...[
        const SizedBox(height: 8),
        // Belege
        SectionCard(
          title: tr('Belege', 'Receipts'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final a in _e.attachments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    a.isPdf ? Icons.picture_as_pdf_outlined : (a.isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined),
                  ),
                  title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(a.kind == 'invoice' ? tr('Rechnung', 'Invoice') : tr('Quittung', 'Receipt')),
                  onTap: () => _open(a),
                  trailing: locked
                      ? null
                      : IconButton(
                          tooltip: tr('Vom Beleg lösen', 'Remove'),
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _e.attachments.remove(a)),
                        ),
                ),
              if (_e.attachments.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    isMobile
                        ? tr(
                            'Noch kein Beleg. Scanne die Quittung, fotografiere sie oder wähle eine Datei.',
                            'No receipt yet. Scan the receipt, take a photo or choose a file.',
                          )
                        : tr('Noch kein Beleg. Wähle eine Datei (PDF oder Bild).', 'No receipt yet. Choose a file (PDF or image).'),
                    style: TextStyle(color: c.muted),
                  ),
                ),
              if (!locked) addButtons,
            ],
          ),
        ),
        ],
        const SizedBox(height: 8),
        if (locked)
          const SizedBox.shrink()
        else if (!_showMore)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.expand_more),
              label: Text(tr('Mehr: Kunde, Belegnummer, Notiz', 'More: client, number, note')),
              onPressed: () => setState(() => _showMore = true),
            ),
          )
        else ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue: s.clients.any((x) => x.id == _e.clientId) ? _e.clientId : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Kunde', 'Client')),
            items: [
              DropdownMenuItem(value: null, child: Text(tr('Kein Kunde', 'No client'))),
              for (final cl in s.clients)
                DropdownMenuItem(
                  value: cl.id,
                  child: Text(cl.displayName, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _e.clientId = v),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _number,
            decoration: InputDecoration(labelText: tr('Belegnummer', 'Receipt number')),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: tr('Notiz', 'Note')),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Nicht in Auswertungen zählen', 'Leave out of reports')),
            subtitle: Text(tr('z. B. für Privates, das nur zur Übersicht erfasst ist', 'e.g. private items kept for reference')),
            value: _e.excludeFromReports,
            onChanged: (v) => setState(() => _e.excludeFromReports = v),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 20),
        if (!locked && !wide)
          Align(
            alignment: Alignment.centerRight,
            child: GradientButton(label: tr('Sichern', 'Save'), icon: Icons.check, onPressed: _saving ? null : _save),
          ),
      ],
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _discardAdded();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.isNew ? tr('Neue Buchung', 'New entry') : tr('Buchung', 'Entry')),
          actions: [
            if (!widget.isNew && !locked)
              IconButton(tooltip: tr('Löschen', 'Delete'), icon: const Icon(Icons.delete_outline), onPressed: _delete),
            if (!locked && wide)
              Padding(
                padding: const EdgeInsets.only(left: 8, right: 4),
                child: GradientFab(label: tr('Sichern', 'Save'), icon: Icons.check, onPressed: _saving ? () {} : _save),
              )
            else if (!locked)
              IconButton(tooltip: tr('Sichern', 'Save'), icon: const Icon(Icons.check), onPressed: _saving ? null : _save),
            const SizedBox(width: 4),
          ],
        ),
        body: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 584, child: form),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 24, 24),
                      child: ReceiptPanel(
                        attachments: _e.attachments,
                        locked: locked,
                        onOpen: _open,
                        onRemove: (a) => setState(() => _e.attachments.remove(a)),
                        actions: addButtons,
                      ),
                    ),
                  ),
                ],
              )
            : Center(
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: form),
              ),
      ),
    );
  }

  /// Feld mit kleiner Beschriftung darüber.
  Widget _labeled(String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(label, style: TextStyle(color: context.conti.muted, fontSize: 12.5)),
      ),
      field,
    ],
  );

  /// Schalter und Angaben für eine Anschaffung, die abgeschrieben wird.
  Widget _assetEditor() {
    final c = context.conti;
    final a = _asset;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: EdgeInsets.fromLTRB(14, 4, 14, a == null ? 4 : 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Anschaffung: über mehrere Jahre abschreiben', 'Acquisition: depreciate over several years')),
            subtitle: Text(
              tr(
                'Für grössere Anschaffungen wie Instrumente, Verstärker oder Laptop. Sie zählen dann nicht als Ausgabe, sondern jedes Jahr mit einem Teil (Abschreibung).',
                'For larger purchases such as instruments, amplifiers or a laptop. They then count not as an expense but with a share every year (depreciation).',
              ),
            ),
            value: a != null,
            onChanged: (v) => setState(() {
              _asset = v ? AssetInfo(type: AssetType.machine) : null;
              _assetRate.text = '${_asset?.rate ?? ''}';
              if (v && _assetName.text.isEmpty) _assetName.text = _text.text;
            }),
          ),
          if (a != null) ...[
            const SizedBox(height: 6),
            TextField(
              controller: _assetName,
              decoration: InputDecoration(
                labelText: tr('Name der Anlage', 'Name of the asset'),
                hintText: tr('z. B. Verstärker', 'e.g. Amplifier'),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AssetType>(
              initialValue: a.type,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Art', 'Type')),
              items: [
                for (final t in AssetType.values)
                  DropdownMenuItem(
                    value: t,
                    child: Text(t.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (t) => setState(() {
                if (t == null) return;
                a.type = t;
                a.rate = a.method == DepMethod.linear ? t.rate ~/ 2 : t.rate;
                _assetRate.text = '${a.rate}';
              }),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<DepMethod>(
                    initialValue: a.method,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Abschreibung', 'Depreciation')),
                    items: [
                      for (final m in DepMethod.values)
                        DropdownMenuItem(
                          value: m,
                          child: Text(m.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (m) => setState(() {
                      if (m == null) return;
                      a.method = m;
                      a.rate = m == DepMethod.linear ? a.type.rate ~/ 2 : a.type.rate;
                      _assetRate.text = '${a.rate}';
                    }),
                  ),
                ),
                if (a.method != DepMethod.immediate) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _assetRate,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('Satz pro Jahr', 'Rate per year'), suffixText: '%'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              a.method == DepMethod.immediate
                  ? tr(
                      'Alles im Jahr der Anschaffung abschreiben (bis auf CHF 1). Erlaubt für Geräte, Computer, Mobiliar und Fahrzeuge.',
                      'Write everything off in the year of purchase (down to CHF 1). Allowed for devices, computers, furniture and vehicles.',
                    )
                  : tr(
                      'Vorschlag nach den Normalsätzen der Steuerverwaltung. Linear ist es die Hälfte.',
                      'Suggested by the standard rates of the tax administration. Straight-line is half of it.',
                    ),
              style: TextStyle(color: c.muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _splitEditor(List<(Category, int)> cats) {
    final c = context.conti;
    final amount = Money.parse(_amount.text) ?? 0;
    final rest = amount - _splitSum;
    return [
      for (final r in _splits)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  initialValue: cats.any((x) => x.$1.id == r.categoryId) ? r.categoryId : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Kategorie', 'Category'), isDense: true),
                  items: [
                    for (final (cat, depth) in cats)
                      DropdownMenuItem<String>(
                        value: cat.id,
                        child: Padding(
                          padding: EdgeInsets.only(left: depth * 14.0),
                          child: Text(cat.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => r.categoryId = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: r.amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'CHF', isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _splits.length <= 1 ? null : () => setState(() => _splits.remove(r)),
              ),
            ],
          ),
        ),
      Row(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(tr('Teil hinzufügen', 'Add part')),
            onPressed: () => setState(() => _splits.add(_SplitRow(amount: rest > 0 ? Money.forInput(rest) : ''))),
          ),
          const Spacer(),
          Text(
            rest == 0 ? tr('Geht auf', 'Balanced') : tr('Rest ${Money.format(rest)}', 'Remaining ${Money.format(rest)}'),
            style: TextStyle(color: rest == 0 ? c.plus : c.minus),
          ),
        ],
      ),
    ];
  }
}

/// Hinweis: Diese Buchung liegt in einem abgeschlossenen Jahr.
class _LockedNote extends StatelessWidget {
  const _LockedNote({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: [c.sky[0].withValues(alpha: 0.16), c.sky[1].withValues(alpha: 0.16)]),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_outline),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr(
                'Das Jahr $year ist abgeschlossen. Diese Buchung lässt sich nicht mehr ändern. Ist etwas falsch, erfasse eine Korrektur im laufenden Jahr.',
                'The year $year is closed. This entry can no longer be changed. If something is wrong, record a correction in the current year.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// Rechte Spalte der Buchung am Computer: der Beleg gross, wie ein Blatt Papier.
/// Bilder werden gezeigt, PDFs als Blatt mit Namen (Öffnen zeigt sie ganz).
class ReceiptPanel extends StatefulWidget {
  const ReceiptPanel({
    super.key,
    required this.attachments,
    required this.locked,
    required this.onOpen,
    required this.onRemove,
    required this.actions,
  });

  final List<Attachment> attachments;
  final bool locked;
  final void Function(Attachment) onOpen;
  final void Function(Attachment) onRemove;
  final Widget actions;

  @override
  State<ReceiptPanel> createState() => _ReceiptPanelState();
}

class _ReceiptPanelState extends State<ReceiptPanel> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final s = ContiScope.of(context);
    final c = context.conti;
    final list = widget.attachments;
    final i = list.isEmpty ? 0 : _index.clamp(0, list.length - 1);
    final a = list.isEmpty ? null : list[i];
    final dark = Theme.of(context).brightness == Brightness.dark;

    Widget paper(Widget child) => Transform.rotate(
      angle: -0.012,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.5 : 0.14), blurRadius: 28, offset: const Offset(0, 14)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );

    final Widget preview;
    if (a == null) {
      preview = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GradientTile(colors: c.sky, icon: Icons.receipt_long_outlined, size: 48),
          const SizedBox(height: 14),
          Text(tr('Noch kein Beleg', 'No receipt yet'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(tr('PDF oder Bild hinzufügen', 'Add a PDF or image'), style: TextStyle(color: c.muted)),
        ],
      );
    } else if (a.isImage) {
      preview = paper(Image.file(File(s.dataPath(a.file)), fit: BoxFit.contain, errorBuilder: (_, _, _) => _pdfSheet(a)));
    } else {
      preview = paper(_pdfSheet(a));
    }

    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                GradientTile(colors: c.sky, icon: Icons.attach_file, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Beleg', 'Receipt'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        a == null
                            ? tr('Quittung oder Rechnung', 'Receipt or invoice')
                            : list.length > 1
                            ? '${a.name} · ${i + 1}/${list.length}'
                            : a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                if (list.length > 1) ...[
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: i > 0 ? () => setState(() => _index = i - 1) : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: i < list.length - 1 ? () => setState(() => _index = i + 1) : null,
                  ),
                ],
                if (a != null && !widget.locked)
                  IconButton(
                    tooltip: tr('Vom Beleg lösen', 'Remove'),
                    icon: Icon(Icons.close, color: c.muted),
                    onPressed: () => widget.onRemove(a),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: c.cardHigh,
                // Türkiser Schimmer (Türkis-Blau = Hinweise, Belege).
                gradient: RadialGradient(
                  center: const Alignment(-0.6, -0.8),
                  radius: 1.3,
                  colors: [Color.alphaBlend(c.sky.first.withValues(alpha: 0.10), c.cardHigh), c.cardHigh],
                ),
              ),
              alignment: Alignment.center,
              padding: const EdgeInsets.all(28),
              child: a == null
                  ? preview
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(onTap: () => widget.onOpen(a), child: preview),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Row(
              children: [
                if (!widget.locked) Expanded(child: widget.actions) else const Spacer(),
                if (a != null)
                  OutlinedButton.icon(
                    onPressed: () => widget.onOpen(a),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(tr('Öffnen', 'Open')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Ein PDF als Blatt: Symbol, Name, ein paar Linien wie Text.
  Widget _pdfSheet(Attachment a) {
    const ink = Color(0xFF2B2E36);
    const faint = Color(0xFFE6E7EC);
    Widget bar(double w) => Container(
      height: 7,
      width: w,
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(color: faint, borderRadius: BorderRadius.circular(4)),
    );
    return AspectRatio(
      aspectRatio: 1 / 1.3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.picture_as_pdf_outlined, color: Color(0xFFD93A72), size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    a.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 13.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            bar(150), bar(110), const SizedBox(height: 14),
            bar(220), bar(200), bar(230), bar(120),
            const Spacer(),
            Container(height: 1, color: faint),
            const SizedBox(height: 10),
            Row(children: [bar(60), const Spacer(), bar(80)]),
            Text(
              tr('Antippen zum Öffnen', 'Tap to open'),
              style: const TextStyle(color: Color(0xFF6B6F7A), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
