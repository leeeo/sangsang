import 'reception_store.dart';
import 'wedding_guests.dart';

typedef BackupCounts = ({int added, int overwritten});

/// The reception desk and guest list sections of a backup file. They live in
/// preferences, not in the ledger database.
///
/// [plan] decides what a restore does without writing; [apply] writes it.
class ReceptionBackup {
  ReceptionBackup._({
    ReceptionSession? desk,
    Map<String, dynamic>? freshDesk,
    WeddingGuests? guestList,
    this.entries = (added: 0, overwritten: 0),
    this.guests = (added: 0, overwritten: 0),
    this.skippedEntries = 0,
    this.skippedGuests = 0,
  }) : _desk = desk,
       _freshDesk = freshDesk,
       _guestList = guestList;

  final ReceptionSession? _desk;

  /// 빈 기기로 옮길 백업의 축의대. PIN 확인값이 없어 [apply]에서 새 PIN으로 만든다.
  final Map<String, dynamic>? _freshDesk;
  final WeddingGuests? _guestList;
  final BackupCounts entries;
  final BackupCounts guests;

  /// Records left out because this device holds a different desk or list.
  final int skippedEntries;
  final int skippedGuests;

  /// The backup's desk fills an unused device, which needs a new PIN.
  bool get needsNewPin => _freshDesk != null;

  /// Adds this device's records to a ledger backup. A backup without any stays
  /// in format 1, which released apps can still restore.
  static Future<Map<String, dynamic>> addTo(
    Map<String, dynamic> ledger,
  ) async {
    final desk = await ReceptionStore.load();
    final list = await WeddingGuests.load();
    if (desk == null && list.rows.isEmpty) return ledger;
    return {
      ...ledger,
      'schema': 2,
      'reception': ?desk?.toBackupJson(),
      if (list.rows.isNotEmpty) 'wedding_guests': list.toJson(),
    };
  }

  /// [data] must have passed `BackupFormat.validate`.
  static Future<ReceptionBackup> plan(Map<String, dynamic> data) async {
    ReceptionSession? desk;
    Map<String, dynamic>? freshDesk;
    WeddingGuests? list;
    var entries = (added: 0, overwritten: 0);
    var guests = (added: 0, overwritten: 0);
    var skippedEntries = 0;
    var skippedGuests = 0;

    final savedDesk = data['reception'] as Map<String, dynamic>?;
    if (savedDesk != null) {
      final receipts = (savedDesk['entries'] as List).length;
      final current = await ReceptionStore.load();
      if (current == null ||
          (current.entries.isEmpty && current.handovers.isEmpty)) {
        freshDesk = savedDesk;
        entries = (added: receipts, overwritten: 0);
      } else if (current.id == savedDesk['id']) {
        // 합치는 축의대는 이 기기의 PIN을 그대로 쓴다.
        final incoming = ReceptionSession.fromJson({
          ...savedDesk,
          'salt': current.salt,
          'pinHash': current.pinHash,
        });
        entries = _mergeDesk(current, incoming);
        desk = current;
      } else {
        skippedEntries = receipts;
      }
    }

    final savedList = data['wedding_guests'] as Map<String, dynamic>?;
    if (savedList != null) {
      final incoming = WeddingGuests.fromJson(savedList);
      final current = await WeddingGuests.load();
      final ids = {for (final row in current.rows) row.id};
      final added = incoming.rows.where((row) => !ids.contains(row.id)).length;
      if (current.rows.isEmpty) {
        list = incoming;
        guests = (added: added, overwritten: 0);
      } else if (current.eventId == incoming.eventId &&
          current.rows.length + added <= WeddingGuests.maxRows) {
        for (final row in incoming.rows) {
          final at = current.rows.indexWhere((e) => e.id == row.id);
          if (at < 0) {
            current.rows.add(row);
          } else {
            current.rows[at] = row;
          }
        }
        list = current;
        guests = (added: added, overwritten: incoming.rows.length - added);
      } else {
        skippedGuests = incoming.rows.length;
      }
    }

    return ReceptionBackup._(
      desk: desk,
      freshDesk: freshDesk,
      guestList: list,
      entries: entries,
      guests: guests,
      skippedEntries: skippedEntries,
      skippedGuests: skippedGuests,
    );
  }

  /// [pin]은 [needsNewPin]일 때 이 기기에서 쓸 축의대 PIN이다.
  Future<void> apply({String? pin}) async {
    final fresh = _freshDesk;
    final desk = fresh == null
        ? _desk
        : await ReceptionSession.fromBackup(
            fresh,
            pin ?? (throw StateError('새 축의대 PIN이 필요해요.')),
          );
    if (_guestList != null) await _guestList.save();
    if (desk != null) await ReceptionStore.save(desk);
  }

  /// A receipt keeps its identity across copies of the same desk: transfers by
  /// the ledger record they came from, the rest by when they were received.
  static bool _sameReceipt(ReceptionEntry a, ReceptionEntry b) =>
      a.sourceId != null || b.sourceId != null
      ? a.sourceId == b.sourceId
      : a.createdAt == b.createdAt;

  /// Merges [incoming] into [desk]. The backup wins for the same receipt; this
  /// device keeps its PIN and the envelope numbers it already issued.
  static BackupCounts _mergeDesk(ReceptionSession desk, ReceptionSession incoming) {
    var added = 0;
    var overwritten = 0;
    final unmatched = [...desk.entries];
    for (final entry in incoming.entries) {
      final at = unmatched.indexWhere((e) => _sameReceipt(e, entry));
      final old = at < 0 ? null : unmatched.removeAt(at);
      var number = old?.number ?? entry.number;
      if (old == null && desk.entries.any((e) => e.number == number)) {
        // Two envelopes got this number after the backup was made.
        number = [
          ...desk.entries.map((e) => e.number + 1),
          ...incoming.entries.map((e) => e.number + 1),
        ].reduce((a, b) => a > b ? a : b);
      }
      final next = ReceptionEntry.fromJson({
        ...entry.toJson(),
        'number': number,
      });
      if (desk.entries.any(
        (e) => e != old && e.weddingGuestId == next.weddingGuestId,
      )) {
        next.weddingGuestId = null;
      }
      if (old == null) {
        desk.entries.add(next);
        added++;
      } else {
        desk.entries[desk.entries.indexOf(old)] = next;
        overwritten++;
      }
    }
    for (final handover in incoming.handovers) {
      if (!desk.handovers.any(
        (h) =>
            h.time == handover.time &&
            h.count == handover.count &&
            h.receiver == handover.receiver,
      )) {
        desk.handovers.add(handover);
      }
    }
    desk.groups.addAll(
      incoming.groups.where((group) => !desk.groups.contains(group)).toList(),
    );
    desk.weddingEventId ??= incoming.weddingEventId;
    for (final number in [
      incoming.nextNumber,
      ...desk.entries.map((e) => e.number + 1),
    ]) {
      if (number > desk.nextNumber) desk.nextNumber = number;
    }
    return (added: added, overwritten: overwritten);
  }
}
