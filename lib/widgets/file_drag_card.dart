import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app/l10n.dart';
import '../app/mail.dart';
import '../app/theme.dart';

/// Kärtchen mit einer Datei, das man mit der Maus in ein anderes Programm
/// zieht (z. B. das PDF in eine E-Mail). Am Computer ohne Ziehen: Klick zeigt
/// die Datei im Dateimanager.
class FileDragCard extends StatefulWidget {
  const FileDragCard({super.key, required this.file});
  final File file;

  @override
  State<FileDragCard> createState() => _FileDragCardState();
}

class _FileDragCardState extends State<FileDragCard> {
  bool _dragging = false;
  bool _dropped = false;

  Future<void> _start() async {
    if (_dragging || !Mailer.canDragOut) return;
    setState(() => _dragging = true);
    final ok = await Mailer.dragOut(widget.file.path);
    if (mounted) {
      setState(() {
        _dragging = false;
        _dropped = _dropped || ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.conti;
    final name = p.basename(widget.file.path);
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: c.cardHigh,
        border: Border.all(color: _dragging ? c.sky[1] : c.line, width: _dragging ? 2 : 1),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: LinearGradient(colors: c.pink, begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            alignment: Alignment.center,
            child: const Text('PDF', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  _dropped
                      ? tr('Angehängt ✓', 'Attached ✓')
                      : Mailer.canDragOut
                      ? tr('Mit der Maus packen und in die E-Mail ziehen', 'Grab with the mouse and drag into the e-mail')
                      : tr('Klicken: im Ordner zeigen', 'Click: show in folder'),
                  style: TextStyle(color: _dropped ? c.plus : c.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(Mailer.canDragOut ? Icons.open_with : Icons.folder_open_outlined, color: c.muted),
        ],
      ),
    );
    return MouseRegion(
      cursor: Mailer.canDragOut ? SystemMouseCursors.grab : SystemMouseCursors.click,
      child: GestureDetector(
        // Ziehen beginnt, sobald die Maus mit gedrückter Taste bewegt wird.
        onPanStart: Mailer.canDragOut ? (_) => _start() : null,
        onTap: () => Mailer.reveal(widget.file.path),
        child: card,
      ),
    );
  }
}
