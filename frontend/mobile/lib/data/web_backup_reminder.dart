import 'package:shared_preferences/shared_preferences.dart';

const _lastBackupKey = 'webLastJsonBackupAt';

bool shouldRemindWebBackup({
  required bool hasRecords,
  required DateTime? lastBackup,
  required DateTime now,
}) =>
    hasRecords &&
    (lastBackup == null || now.difference(lastBackup) > const Duration(days: 30));

Future<DateTime?> readLastWebBackup() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(prefs.getString(_lastBackupKey) ?? '');
  } catch (_) {
    return null;
  }
}

Future<void> noteWebBackupDownload() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupKey, DateTime.now().toUtc().toIso8601String());
  } catch (_) {
    // Downloading the backup does not depend on saving reminder metadata.
  }
}
