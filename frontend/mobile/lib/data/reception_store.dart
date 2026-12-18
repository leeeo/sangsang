import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_format.dart';

enum ReceptionMethod { envelope, transfer, proxy }

extension ReceptionMethodLabel on ReceptionMethod {
  String get label => switch (this) {
    ReceptionMethod.envelope => '봉투',
    ReceptionMethod.transfer => '이체 확인',
    ReceptionMethod.proxy => '대리',
  };
}

class ReceptionEntry {
  ReceptionEntry({
    required this.number,
    required this.createdAt,
    this.name = '',
    this.group = '지인',
    this.adults = 0,
    this.children = 0,
    this.method = ReceptionMethod.envelope,
    this.bearer = '',
    this.memo = '',
    this.amount,
    this.checkedByTwo = false,
    this.sourceId,
    this.weddingGuestId,
  });

  final int number;
  final String createdAt;
  String name;
  String group;
  int adults;
  int children;
  ReceptionMethod method;
  String bearer;
  String memo;
  int? amount;
  bool checkedByTwo;
  final String? sourceId;
  String? weddingGuestId;

  Map<String, dynamic> toJson() => {
    'number': number,
    'createdAt': createdAt,
    'name': name,
    'group': group,
    'adults': adults,
    'children': children,
    'method': method.name,
    'bearer': bearer,
    'memo': memo,
    'amount': amount,
    'checkedByTwo': checkedByTwo,
    'sourceId': sourceId,
    if (weddingGuestId != null) 'weddingGuestId': weddingGuestId,
  };

  factory ReceptionEntry.fromJson(Map<String, dynamic> j) => ReceptionEntry(
    number: j['number'] as int,
    createdAt: j['createdAt'] as String,
    name: j['name'] as String,
    group: j['group'] as String,
    adults: j['adults'] as int,
    children: j['children'] as int,
    method: ReceptionMethod.values.byName(j['method'] as String),
    bearer: j['bearer'] as String,
    memo: j['memo'] as String,
    amount: j['amount'] as int?,
    checkedByTwo: j['checkedByTwo'] as bool,
    sourceId: j['sourceId'] as String?,
    weddingGuestId: j['weddingGuestId'] as String?,
  );
}

class ReceptionHandover {
  ReceptionHandover(this.time, this.count, this.receiver);
  final String time;
  final int count;
  final String receiver;
  Map<String, dynamic> toJson() => {
    'time': time,
    'count': count,
    'receiver': receiver,
  };
}

class ReceptionSession {
  ReceptionSession._({
    required this.id,
    required this.side,
    required this.couple,
    required this.ticketsReceived,
    required this.createdAt,
    required this.salt,
    required this.pinHash,
    this.nextNumber = 1,
    this.weddingEventId,
  });

  final String id;
  final String side;
  final String couple;
  final int ticketsReceived;
  final String createdAt;
  final String salt;
  final String pinHash;
  int nextNumber;
  String? weddingEventId;
  final List<ReceptionEntry> entries = [];
  final List<ReceptionHandover> handovers = [];
  final List<String> groups = ['친구', '직장', '친척', '가족', '지인'];

  static final _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  );

  static Future<String> _hash(String pin, String salt) async {
    final key = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: base64Decode(salt),
    );
    return base64Encode(await key.extractBytes());
  }

  static final pinPattern = RegExp(r'^\d{4,6}$');

  static String _newSalt() {
    final random = Random.secure();
    return base64Encode(List.generate(32, (_) => random.nextInt(256)));
  }

  static Future<ReceptionSession> create({
    required String side,
    required String couple,
    required int ticketsReceived,
    required String pin,
  }) async {
    if (!['신랑 측', '신부 측'].contains(side) ||
        ticketsReceived < 0 ||
        ticketsReceived > 100000 ||
        !pinPattern.hasMatch(pin)) {
      throw const FormatException('식권은 0~100,000장, PIN은 숫자 4~6자리로 입력해 주세요.');
    }
    final random = Random.secure();
    final salt = _newSalt();
    return ReceptionSession._(
      id: 'desk-${DateTime.now().microsecondsSinceEpoch}-${random.nextInt(1 << 30)}',
      side: side,
      couple: couple.trim(),
      ticketsReceived: ticketsReceived,
      createdAt: DateTime.now().toIso8601String(),
      salt: salt,
      pinHash: await _hash(pin, salt),
    );
  }

  /// 백업 파일의 축의대에 이 기기에서 쓸 새 PIN을 건다([toBackupJson]은 PIN 확인값을 담지 않는다).
  static Future<ReceptionSession> fromBackup(
    Map<String, dynamic> json,
    String pin,
  ) async {
    if (!pinPattern.hasMatch(pin)) {
      throw const FormatException('PIN은 숫자 4~6자리로 입력해 주세요.');
    }
    final salt = _newSalt();
    return ReceptionSession.fromJson({
      ...json,
      'salt': salt,
      'pinHash': await _hash(pin, salt),
    });
  }

  Future<bool> verifyPin(String pin) async {
    if (!pinPattern.hasMatch(pin)) return false;
    final candidate = await _hash(pin, salt);
    var diff = candidate.length ^ pinHash.length;
    for (var i = 0; i < candidate.length && i < pinHash.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ pinHash.codeUnitAt(i);
    }
    return diff == 0;
  }

  int get envelopeCount =>
      entries.where((e) => e.method != ReceptionMethod.transfer).length;
  int get ticketsGiven => entries.fold(0, (n, e) => n + e.adults + e.children);
  int get ticketsRemaining => ticketsReceived - ticketsGiven;
  List<ReceptionEntry> get missingNames =>
      entries.where((e) => e.name.trim().isEmpty).toList();
  List<ReceptionEntry> get missingAmounts =>
      entries.where((e) => e.amount == null).toList();
  int get uncheckedCount => entries.where((e) => !e.checkedByTwo).length;
  Map<String, int> get totalsByMethod => {
    '현금': entries
        .where((e) => e.method != ReceptionMethod.transfer)
        .fold(0, (n, e) => n + (e.amount ?? 0)),
    '이체': entries
        .where((e) => e.method == ReceptionMethod.transfer)
        .fold(0, (n, e) => n + (e.amount ?? 0)),
  };
  Map<String, int> get totalsByRelation {
    final totals = <String, int>{};
    for (final e in entries) {
      totals.update(
        e.group,
        (n) => n + (e.amount ?? 0),
        ifAbsent: () => e.amount ?? 0,
      );
    }
    return totals;
  }

  ReceptionEntry addEntry({
    String name = '',
    String group = '지인',
    int adults = 0,
    int children = 0,
    ReceptionMethod method = ReceptionMethod.envelope,
    String bearer = '',
    String memo = '',
    int? amount,
    String? sourceId,
    String? weddingGuestId,
  }) {
    if (adults < 0 ||
        children < 0 ||
        adults + children > 1000 ||
        (amount != null && (amount < 0 || amount > 100000000000)) ||
        (method == ReceptionMethod.proxy &&
            (name.trim().isEmpty || bearer.trim().isEmpty))) {
      throw const FormatException('식권 수와 대리인·보낸 사람을 확인해 주세요.');
    }
    if (sourceId != null && entries.any((e) => e.sourceId == sourceId)) {
      throw const FormatException('이미 불러온 이체 기록이에요.');
    }
    if (weddingGuestId != null &&
        (weddingEventId == null ||
            entries.any((e) => e.weddingGuestId == weddingGuestId))) {
      throw const FormatException('이 하객은 이미 접수했거나 명단이 바뀌었어요.');
    }
    final entry = ReceptionEntry(
      number: nextNumber++,
      createdAt: DateTime.now().toIso8601String(),
      name: name.trim(),
      group: group.trim().isEmpty ? '지인' : group.trim(),
      adults: adults,
      children: children,
      method: method,
      bearer: bearer.trim(),
      memo: memo.trim(),
      amount: amount,
      sourceId: sourceId,
      weddingGuestId: weddingGuestId,
    );
    entries.add(entry);
    return entry;
  }

  ReceptionEntry? undoLastEntry() =>
      entries.isEmpty ? null : entries.removeLast();

  void updateReceipt(
    int number, {
    required String name,
    required String group,
    required int adults,
    required int children,
    required String memo,
  }) {
    final entry = entries.firstWhere((e) => e.number == number);
    if (adults < 0 ||
        children < 0 ||
        adults + children > 1000 ||
        ticketsGiven - entry.adults - entry.children + adults + children >
            ticketsReceived) {
      throw const FormatException('남은 식권과 대인·소인 수를 확인해 주세요.');
    }
    if (entry.method == ReceptionMethod.proxy && name.trim().isEmpty) {
      throw const FormatException('대리 봉투의 보낸 사람은 비워 둘 수 없어요.');
    }
    if (entry.name != name.trim()) entry.weddingGuestId = null;
    entry.name = name.trim();
    entry.group = group.trim().isEmpty ? '지인' : group.trim();
    entry.adults = adults;
    entry.children = children;
    entry.memo = memo.trim();
  }

  void settle(ReceptionEntry entry, int amount, bool checkedByTwo) {
    if (amount < 0 || amount > 100000000000) {
      throw const FormatException('금액은 0~100,000,000,000원으로 입력해 주세요.');
    }
    entry.amount = amount;
    entry.checkedByTwo = checkedByTwo;
  }

  void handover(String receiver) {
    if (receiver.trim().isEmpty) throw const FormatException('받는 사람을 입력해 주세요.');
    handovers.add(
      ReceptionHandover(
        DateTime.now().toIso8601String(),
        envelopeCount,
        receiver.trim(),
      ),
    );
  }

  int importTransfers(Map<String, dynamic> backup) {
    BackupFormat.validate(backup);
    var added = 0;
    for (final raw in backup['transactions'] as List) {
      final row = raw as Map;
      if (row['type'] != 'income' ||
          entries.any((e) => e.sourceId == row['id'])) {
        continue;
      }
      addEntry(
        name: (row['counterparty_name'] as String?) ?? '',
        method: ReceptionMethod.transfer,
        sourceId: row['id'] as String,
        amount: (row['amount'] as num).round(),
        memo: (row['memo'] as String?) ?? '',
      );
      added++;
    }
    return added;
  }

  Map<String, dynamic> toBackup() => {
    'app': 'sangbu-sangjo',
    'schema': 1,
    'exported_at': DateTime.now().toIso8601String(),
    'profile': <Object>[],
    'categories': <Object>[],
    'relationships': <Object>[],
    'transactions': [
      for (final e in entries)
        if (e.amount != null && e.amount! > 0)
          {
            'id': e.sourceId ?? '$id-${e.number}',
            'category_id': 'sys-10',
            'amount': e.amount,
            'type': 'income',
            'transaction_date': createdAt.substring(0, 10),
            'created_at': e.createdAt,
            'counterparty_name': e.name,
            'event_type': '결혼',
            'memo':
                '$side $couple · 축의대 #${e.number} · ${e.group} · '
                '${e.method.label} · 식권 ${e.adults}/${e.children}'
                '${e.bearer.isEmpty ? '' : ' · ${e.name} 대신 ${e.bearer}'}'
                '${e.memo.isEmpty ? '' : ' · ${e.memo}'}',
          },
    ],
  };

  String toCsv() {
    final rows = <List<Object?>>[
      ['측', side, '예식', couple, '시작', createdAt],
      [
        '받은 식권',
        ticketsReceived,
        '나간 식권',
        ticketsGiven,
        '남은 식권',
        ticketsRemaining,
      ],
      [
        '번호',
        '이름',
        '관계',
        '방식',
        '대리인',
        '대인 식권',
        '소인 식권',
        '금액',
        '두 사람 확인',
        '메모',
        '접수 시각',
      ],
      for (final e in entries)
        [
          e.number,
          e.name,
          e.group,
          e.method.label,
          e.bearer,
          e.adults,
          e.children,
          e.amount,
          e.checkedByTwo ? '확인' : '미확인',
          e.memo,
          e.createdAt,
        ],
      ['방식별 합계'],
      for (final t in totalsByMethod.entries) [t.key, t.value],
      ['관계별 합계'],
      for (final t in totalsByRelation.entries) [t.key, t.value],
      ['인계 시각', '봉투 수', '받는 사람'],
      for (final h in handovers) [h.time, h.count, h.receiver],
    ];
    return rows.map((r) => r.map(spreadsheetCsvCell).join(',')).join('\r\n');
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'side': side,
    'couple': couple,
    'ticketsReceived': ticketsReceived,
    'createdAt': createdAt,
    'salt': salt,
    'pinHash': pinHash,
    'nextNumber': nextNumber,
    if (weddingEventId != null) 'weddingEventId': weddingEventId,
    'groups': groups,
    'entries': entries.map((e) => e.toJson()).toList(),
    'handovers': handovers.map((h) => h.toJson()).toList(),
  };

  /// 백업 파일용. PIN이 4~6자리라 파일을 가진 사람이 확인값에서 PIN을 추측할 수 있어 빼고 담는다.
  Map<String, dynamic> toBackupJson() => toJson()
    ..remove('salt')
    ..remove('pinHash');

  factory ReceptionSession.fromJson(Map<String, dynamic> j) {
    final session = ReceptionSession._(
      id: j['id'] as String,
      side: j['side'] as String,
      couple: j['couple'] as String,
      ticketsReceived: j['ticketsReceived'] as int,
      createdAt: j['createdAt'] as String,
      salt: j['salt'] as String,
      pinHash: j['pinHash'] as String,
      nextNumber: j['nextNumber'] as int,
      weddingEventId: j['weddingEventId'] as String?,
    );
    session.groups
      ..clear()
      ..addAll((j['groups'] as List).cast<String>());
    session.entries.addAll(
      (j['entries'] as List).map(
        (e) => ReceptionEntry.fromJson(Map<String, dynamic>.from(e as Map)),
      ),
    );
    session.handovers.addAll(
      (j['handovers'] as List).map(
        (h) => ReceptionHandover(
          h['time'] as String,
          h['count'] as int,
          h['receiver'] as String,
        ),
      ),
    );
    return session;
  }
}

abstract final class ReceptionStore {
  static const key = 'reception-desk-v1';
  static Future<ReceptionSession?> load() async {
    final text = (await SharedPreferences.getInstance()).getString(key);
    if (text == null) return null;
    return ReceptionSession.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }

  static Future<void> save(ReceptionSession session) async {
    if (!await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode(session.toJson()),
    )) {
      throw StateError('축의대 기록을 저장하지 못했습니다.');
    }
  }

  static Future<void> clear() async {
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw StateError('축의대 기록을 지우지 못했습니다.');
    }
  }
}
