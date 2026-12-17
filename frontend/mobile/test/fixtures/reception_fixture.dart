// Synthetic reception desk and guest list, in their stored JSON shape.
import 'dart:convert';

import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/data/wedding_guests.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> entry(int number, String at, String name) => {
  'number': number,
  'createdAt': at,
  'name': name,
  'group': '친구',
  'adults': 1,
  'children': 0,
  'method': 'envelope',
  'bearer': '',
  'memo': '',
  'amount': null,
  'checkedByTwo': false,
  'sourceId': null,
};

Map<String, dynamic> desk() => {
  'id': 'desk-1',
  'side': '신랑 측',
  'couple': '합성 예식',
  'ticketsReceived': 100,
  'createdAt': '2026-12-17T10:00:00.000',
  'salt': 'c2FsdA==',
  'pinHash': 'aGFzaA==',
  'nextNumber': 3,
  'weddingEventId': 'event-1',
  'groups': ['친구', '직장'],
  'entries': [
    entry(1, '2026-12-17T11:00:00.000', '합성 일번')
      ..['amount'] = 100000
      ..['checkedByTwo'] = true
      ..['weddingGuestId'] = 'guest-1',
    entry(2, '2026-12-17T11:01:00.000', '합성 이번')..['amount'] = 50000,
  ],
  'handovers': [
    {'time': '2026-12-17T12:00:00.000', 'count': 2, 'receiver': '합성 가족'},
  ],
};

Map<String, dynamic> guest(String id, String name) => {
  'id': id,
  'name': name,
  'side': '신랑 측',
  'reply': 'attending',
  'attended': true,
  'giftConfirmed': false,
  'thanked': false,
};

Map<String, dynamic> guests() => {
  'eventId': 'event-1',
  'rows': [guest('guest-1', '합성 일번'), guest('guest-2', '합성 이번')],
};

/// Replaces this device's stored desk and guest list.
Future<void> seedDevice({
  Map<String, dynamic>? desk,
  Map<String, dynamic>? guests,
}) async {
  SharedPreferences.setMockInitialValues({
    ReceptionStore.key: ?(desk == null ? null : jsonEncode(desk)),
    WeddingGuests.key: ?(guests == null ? null : jsonEncode(guests)),
  });
}
