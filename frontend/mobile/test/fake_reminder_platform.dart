import 'package:sangbu_sangjo/data/reminder_platform.dart';

class FakeReminderPlatform extends ReminderPlatform {
  FakeReminderPlatform({
    this.supported = true,
    this.scheduledDelivery = true,
    this.granted = true,
    this.grantOnRequest = true,
    this.legacy,
  });

  @override
  bool supported;
  @override
  bool scheduledDelivery;
  bool granted;
  bool grantOnRequest;

  /// The single reminder an earlier app version left armed in the system.
  DateTime? legacy;
  int requests = 0;
  int cancels = 0;
  List<DateTime>? scheduled;
  final announcements = <String>[];

  @override
  Future<DateTime?> pending() async => legacy;

  @override
  Future<bool> allowed() async => granted;

  @override
  Future<bool> requestPermission() async {
    requests++;
    granted = grantOnRequest;
    return granted;
  }

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> scheduleAll(List<DateTime> times) async => scheduled = times;

  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled = null;
  }

  @override
  Future<void> announce(String message) async => announcements.add(message);
}
