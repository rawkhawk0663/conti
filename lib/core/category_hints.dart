import 'model/entry.dart';

/// Vorschläge für die Kategorie beim schnellen Erfassen, gelernt aus den
/// eigenen Buchungen (nichts verlässt das Gerät).
class CategoryHints {
  /// Wörter ab drei Buchstaben, klein geschrieben.
  static List<String> words(String text) => [
    for (final w in text.toLowerCase().split(RegExp(r'[^a-z0-9äöüéèàç]+'))) if (w.length >= 3) w,
  ];

  /// Kategorie der jüngsten Buchung gleicher Art, deren Text ein Wort mit [text]
  /// teilt („Saiten“ passt zu „Saiten Musikhaus“, „Zug“ zu „Zugbillett“).
  /// Aufgeteilte Buchungen zählen nicht. null = nichts Passendes.
  static String? suggest(Iterable<Entry> entries, String text, {required EntryKind kind}) {
    final typed = words(text);
    if (typed.isEmpty) return null;
    final list = entries.where((e) => e.kind == kind && e.categoryId != null && !e.deleted).toList()
      ..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
      });
    for (final e in list) {
      for (final w in words(e.text)) {
        if (typed.any((t) => w.startsWith(t) || t.startsWith(w))) return e.categoryId;
      }
    }
    return null;
  }

  /// Die am häufigsten benutzten Kategorien einer Art (seit [since]), höchstens [max].
  static List<String> frequent(Iterable<Entry> entries, {required EntryKind kind, DateTime? since, int max = 5}) {
    final count = <String, int>{};
    for (final e in entries) {
      if (e.kind != kind || e.deleted || (since != null && e.date.isBefore(since))) continue;
      for (final id in e.amountsByCategory.keys.where((id) => id.isNotEmpty)) {
        count[id] = (count[id] ?? 0) + 1;
      }
    }
    final ids = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
    return ids.take(max).toList();
  }
}
