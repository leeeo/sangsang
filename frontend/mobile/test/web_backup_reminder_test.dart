import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/web_backup_reminder.dart';

void main() {
  final now = DateTime.utc(2026, 12, 8);
  bool remind(bool hasRecords, DateTime? lastBackup) => shouldRemindWebBackup(
    hasRecords: hasRecords,
    lastBackup: lastBackup,
    now: now,
  );

  test('empty ledgers never show the backup reminder', () {
    expect(remind(false, null), isFalse);
    expect(remind(false, DateTime.utc(2026)), isFalse);
  });

  test('records without a previous backup show the reminder', () {
    expect(remind(true, null), isTrue);
  });

  test('the reminder starts after 30 days, not at the boundary', () {
    final boundary = now.subtract(const Duration(days: 30));
    expect(remind(true, now), isFalse);
    expect(remind(true, boundary), isFalse);
    expect(remind(true, boundary.subtract(const Duration(seconds: 1))), isTrue);
    expect(remind(true, now.add(const Duration(days: 1))), isFalse);
  });
}
