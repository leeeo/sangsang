import 'person_history.dart';

typedef MonthPersonAmount = ({String name, double amount});

class MonthPeople {
  final List<MonthPersonAmount> preview;
  final int others;
  final int unnamed;

  const MonthPeople(this.preview, this.others, this.unnamed);

  static MonthPeople summarize(Iterable<Map<String, Object?>> rows) {
    final amounts = <String, double>{};
    var unnamed = 0;
    for (final row in rows) {
      final name = normalizePersonName(
        row['counterparty_name'] as String? ?? '',
      );
      if (name.isEmpty) {
        unnamed++;
      } else {
        amounts.update(
          name,
          (sum) => sum + (row['amount'] as num),
          ifAbsent: () => (row['amount'] as num).toDouble(),
        );
      }
    }
    final sorted = amounts.entries.toList()
      ..sort((a, b) {
        final amount = b.value.compareTo(a.value);
        return amount == 0 ? a.key.compareTo(b.key) : amount;
      });
    return MonthPeople(
      [for (final item in sorted.take(3)) (name: item.key, amount: item.value)],
      sorted.length > 3 ? sorted.length - 3 : 0,
      unnamed,
    );
  }
}

class AnalyticsSummary {
  final int year;
  final int month;
  final double income;
  final double expense;
  final double balance;
  final int incomeCount;
  final int expenseCount;
  final MonthPeople? receivedPeople;
  final MonthPeople? sentPeople;

  AnalyticsSummary({
    required this.year,
    required this.month,
    required this.income,
    required this.expense,
    required this.balance,
    required this.incomeCount,
    required this.expenseCount,
    this.receivedPeople,
    this.sentPeople,
  });

  factory AnalyticsSummary.fromJson(Map<String, dynamic> json) =>
      AnalyticsSummary(
        year: json['year'],
        month: json['month'],
        income: (json['income'] as num).toDouble(),
        expense: (json['expense'] as num).toDouble(),
        balance: (json['balance'] as num).toDouble(),
        incomeCount: json['income_count'],
        expenseCount: json['expense_count'],
        receivedPeople: json['received_people'] as MonthPeople?,
        sentPeople: json['sent_people'] as MonthPeople?,
      );
}

class TrendPoint {
  final int year;
  final int month;
  final double income;
  final double expense;

  TrendPoint({
    required this.year,
    required this.month,
    required this.income,
    required this.expense,
  });

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
    year: json['year'],
    month: json['month'],
    income: (json['income'] as num).toDouble(),
    expense: (json['expense'] as num).toDouble(),
  );

  String get label {
    final m = month.toString().padLeft(2, '0');
    return '$year.$m';
  }
}

class CategoryStat {
  final String id;
  final String name;
  final String? color;
  final double total;
  final int count;
  final double ratio;

  CategoryStat({
    required this.id,
    required this.name,
    this.color,
    required this.total,
    required this.count,
    required this.ratio,
  });

  String get displayName => switch (id) {
    'sys-14' => '기타 보낸 마음',
    'sys-15' => '기타 받은 마음',
    _ => name,
  };

  factory CategoryStat.fromJson(Map<String, dynamic> json) => CategoryStat(
    id: json['id'],
    name: json['name'],
    color: json['color'],
    total: (json['total'] as num).toDouble(),
    count: json['count'],
    ratio: (json['ratio'] as num).toDouble(),
  );
}
