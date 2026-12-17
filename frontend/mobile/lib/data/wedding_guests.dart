import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'invitation_store.dart' show newInvitationToken;

enum GuestReply { waiting, attending, declined }

extension GuestReplyLabel on GuestReply {
  String get label => switch (this) {
    GuestReply.waiting => '미응답',
    GuestReply.attending => '참석 예정',
    GuestReply.declined => '불참 예정',
  };
}

class WeddingGuest {
  WeddingGuest(
    this.id,
    this.name,
    this.side,
    this.reply, {
    this.attended = false,
    this.giftConfirmed = false,
    this.thanked = false,
  });

  final String id;
  final String name;
  final String side;
  final GuestReply reply;
  bool attended;
  bool giftConfirmed;
  bool thanked;

  factory WeddingGuest.fromJson(Map<String, dynamic> data) => WeddingGuest(
    data['id'] as String,
    data['name'] as String,
    data['side'] as String,
    GuestReply.values.byName(data['reply'] as String),
    attended: data['attended'] == true,
    giftConfirmed: data['giftConfirmed'] == true,
    thanked: data['thanked'] == true,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'side': side,
    'reply': reply.name,
    'attended': attended,
    'giftConfirmed': giftConfirmed,
    'thanked': thanked,
  };

  bool get needsThanks => attended || giftConfirmed || thanked;
}

class WeddingGuests {
  WeddingGuests({String? eventId, List<WeddingGuest>? rows})
    : eventId = eventId ?? newInvitationToken(16),
      rows = rows ?? [];
  static const key = 'wedding-guests-v1';
  static const maxRows = 500;
  final String eventId;
  final List<WeddingGuest> rows;

  static Future<WeddingGuests> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(key);
    if (raw == null) return WeddingGuests();
    return WeddingGuests.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  factory WeddingGuests.fromJson(Map<String, dynamic> data) => WeddingGuests(
    eventId: data['eventId'] as String,
    rows: (data['rows'] as List)
        .map((e) => WeddingGuest.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  Map<String, Object> toJson() => {
    'eventId': eventId,
    'rows': rows.map((e) => e.toJson()).toList(),
  };

  Future<void> save() async {
    if (!await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode(toJson()),
    )) {
      throw const FormatException('이 브라우저에 명단을 저장하지 못했어요.');
    }
  }

  Future<void> clear() async {
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw const FormatException('이 브라우저의 명단을 지우지 못했어요.');
    }
  }

  WeddingGuest upsert(
    String name,
    String side,
    GuestReply reply, {
    WeddingGuest? previous,
  }) {
    final label = name.trim();
    if (label.isEmpty || label.length > 80) {
      throw const FormatException('하객 이름을 확인해 주세요.');
    }
    if (previous == null && rows.length >= maxRows) {
      throw const FormatException('하객은 최대 500명까지 저장할 수 있어요.');
    }
    final row = WeddingGuest(
      previous?.id ?? newInvitationToken(16),
      label,
      side,
      reply,
      attended: previous?.attended ?? false,
      giftConfirmed: previous?.giftConfirmed ?? false,
      thanked: previous?.thanked ?? false,
    );
    if (previous == null) {
      rows.add(row);
    } else {
      rows[rows.indexWhere((e) => e.id == previous.id)] = row;
    }
    return row;
  }
}
