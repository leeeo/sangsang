import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sangbu_sangjo/data/invitation_store.dart';
import 'package:sangbu_sangjo/data/reception_store.dart';
import 'package:sangbu_sangjo/data/reception_wedding.dart';
import 'package:sangbu_sangjo/data/wedding_guests.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptureAdapter implements HttpClientAdapter {
  final sent = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    if (options.method == 'DELETE') return ResponseBody.fromString('', 204);
    final id = 'a' * 32;
    return ResponseBody.fromString(
      jsonEncode({
        'id': id,
        'expires': 2020060000,
        'url': 'https://invite.example.test/i/$id',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'editor client only uploads allowlisted announcement fields and processed photos',
    () async {
      final endpoint = _CaptureAdapter();
      final api = InvitationApi(
        configuration: 'https://invite.example.test',
        client: Dio()..httpClientAdapter = endpoint,
      );
      expect(api.ready, isTrue);
      expect(InvitationApi(configuration: '').ready, isFalse);
      expect(
        InvitationApi(configuration: 'https://invite.example.test/path').ready,
        isFalse,
      );
      expect(
        InvitationApi(configuration: 'http://invite.example.test').ready,
        isFalse,
      );
      final page = await api.publish(
        code: 'sample-only',
        owner: 'owner-only',
        fields: {'venue': '가상식장', 'guests': '합성 하객', 'ledger': '받은 기록'},
        photos: [
          [1, 2, 3],
        ],
      );
      final request = endpoint.sent.single;
      expect(request.path, 'https://invite.example.test/api/invitations');
      expect(request.headers['Authorization'], 'Bearer sample-only');
      final json = request.data as Map<String, dynamic>;
      expect(
        json.keys,
        unorderedEquals([...invitationFields.keys, 'photos', 'owner']),
      );
      expect(json['photos'], ['AQID']);
      expect(json['owner'], 'owner-only');
      expect(api.url(page), 'https://invite.example.test/i/${'a' * 32}');
      await api.delete(page, 'owner-only');
      final delete = endpoint.sent.last;
      expect(delete.method, 'DELETE');
      expect(delete.headers['Authorization'], 'Bearer owner-only');
      expect(delete.data, isNull);
    },
  );

  test(
    'draft, owner capability and local list use independent storage',
    () async {
      final first = InvitationDraft(
        fields: {'first': '합성 A'},
        owner: newInvitationToken(32),
      );
      await first.save();
      final guests = WeddingGuests();
      final row = guests.upsert('합성 하객', '신부 측', GuestReply.attending);
      await guests.save();
      final stored = await InvitationDraft.load();
      expect(stored.fields, {'first': '합성 A'});
      expect(stored.owner, hasLength(43));
      expect(
        await WeddingGuests.load().then((list) => list.rows.single.id),
        row.id,
      );
      await stored.clear();
      expect((await InvitationDraft.load()).owner, isNull);
      expect((await WeddingGuests.load()).rows.single.id, row.id);
    },
  );

  test(
    'same name stays distinct; manual attendance and verified receipt flow separately',
    () async {
      final list = WeddingGuests();
      final first = list.upsert('합성 동명', '신랑 측', GuestReply.declined);
      final second = list.upsert('합성 동명', '신랑 측', GuestReply.attending);
      final noGift = list.upsert('합성 참석', '신랑 측', GuestReply.waiting)
        ..attended = true;
      expect(first.id, isNot(second.id));
      expect(second.needsThanks, isFalse);
      expect(noGift.needsThanks, isTrue);
      final desk = await ReceptionSession.create(
        side: '신랑 측',
        couple: '예시',
        ticketsReceived: 10,
        pin: '0123',
      );
      expect(desk.entries, isEmpty);
      desk.weddingEventId = list.eventId;
      final entry = desk.addEntry(name: first.name, weddingGuestId: first.id);
      expect(entry.amount, isNull);
      expect(desk.ticketsGiven, 0);
      expect(
        () => desk.addEntry(name: first.name, weddingGuestId: first.id),
        throwsFormatException,
      );
      desk.settle(entry, 12345, false);
      expect(updateWeddingThanks(desk, list), 0);
      expect(first.needsThanks, isFalse);
      desk.settle(entry, 12345, true);
      final restored = ReceptionSession.fromJson(desk.toJson());
      expect(updateWeddingThanks(restored, list), 1);
      expect(updateWeddingThanks(restored, list), 0);
      expect(first.needsThanks, isTrue);
      expect(second.needsThanks, isFalse);
      expect(jsonEncode(restored.toBackup()), isNot(contains(first.id)));
      expect(restored.toCsv(), isNot(contains(first.id)));
      expect(
        jsonEncode(list.rows.map((row) => row.toJson()).toList()),
        isNot(contains('12345')),
      );
      expect(
        () => updateWeddingThanks(restored, WeddingGuests()),
        throwsFormatException,
      );
    },
  );
}
