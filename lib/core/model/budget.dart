import '../dates.dart';
import 'synced.dart';

/// Eine Zeile im Budget: Ziel (Einnahmen) oder Rahmen (Ausgaben) für eine
/// Kategorie samt Unterkategorien.
class BudgetLine {
  BudgetLine({required this.id, required this.categoryId, this.amount = 0, this.monthly = false});

  final String id;
  String categoryId;

  /// Betrag in Rappen: pro Jahr, oder pro Monat wenn [monthly].
  int amount;
  bool monthly;

  /// Betrag fürs ganze Jahr.
  int get yearly => monthly ? amount * 12 : amount;

  Map<String, dynamic> toJson() => {'id': id, 'categoryId': categoryId, 'amount': amount, if (monthly) 'monthly': true};

  factory BudgetLine.fromJson(Map<String, dynamic> j) => BudgetLine(
    id: j.str('id', newId()),
    categoryId: j.str('categoryId'),
    amount: j.integer('amount'),
    monthly: j.flag('monthly'),
  );
}

/// Budget eines Jahres (`budgets.json`, ein Eintrag pro Jahr).
class Budget implements Synced {
  Budget({required this.year, List<BudgetLine>? lines, DateTime? updatedAt, this.deleted = false})
    : lines = lines ?? [],
      updatedAt = updatedAt ?? DateTime.utc(2000);

  static String idOf(int year) => 'budget-$year';

  @override
  String get id => idOf(year);
  final int year;
  List<BudgetLine> lines;
  @override
  DateTime updatedAt;
  @override
  bool deleted;

  void touch() => updatedAt = DateTime.now().toUtc();

  Budget copy() => Budget.fromJson(toJson());

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'year': year,
    'lines': [for (final l in lines) l.toJson()],
    'updatedAt': Day.stamp(updatedAt),
    if (deleted) 'deleted': true,
  };

  factory Budget.fromJson(Map<String, dynamic> j) => Budget(
    year: j.integer('year', int.tryParse(j.str('id').replaceFirst('budget-', '')) ?? Day.today().year),
    lines: [for (final m in j.maps('lines')) BudgetLine.fromJson(m)],
    updatedAt: j.stamp('updatedAt'),
    deleted: j.flag('deleted'),
  );
}
