import 'dart:convert';
import 'dart:typed_data';

import 'reception_store.dart' show ReceptionMethod;
import 'wedding_guests.dart' show GuestReply, WeddingGuests;

/// Format 1 is the ledger. Format 2 adds the optional `reception` and
/// `wedding_guests` sections; apps released up to 1.1.7 reject it unread.
abstract final class BackupFormat {
  static const maxBytes = 8 * 1024 * 1024;
  static const maxRows = 20000;
  static const tooLarge = '백업 파일은 8MB 이하여야 해요.';
  static const invalid = FormatException('올바른 상부상조 JSON 백업 파일이 아니에요.');
  static const _tooDeep = FormatException('백업 파일 구조가 너무 복잡해요.');
  static const _tooMany = FormatException('백업 파일의 항목이 20,000개를 넘어요.');

  static Uint8List encode(Map<String, dynamic> data) {
    validate(data);
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length > maxBytes) throw const FormatException(tooLarge);
    return bytes;
  }

  static Map<String, dynamic> decode(Uint8List bytes) {
    if (bytes.length > maxBytes) throw const FormatException(tooLarge);
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw invalid;
    }
    var depth = 0;
    var separators = 0;
    var string = false;
    var escaped = false;
    // Bound work and nesting before handing untrusted text to jsonDecode.
    for (final c in text.codeUnits) {
      if (string) {
        if (escaped) {
          escaped = false;
        } else if (c == 92) {
          escaped = true;
        } else if (c == 34) {
          string = false;
        }
      } else if (c == 34) {
        string = true;
      } else if (c == 91 || c == 123) {
        if (++depth > 4) throw _tooDeep;
      } else if (c == 93 || c == 125) {
        if (--depth < 0) throw invalid;
      } else if (c == 44 && ++separators > maxRows * 10) {
        throw _tooMany;
      }
    }
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw invalid;
    }
    if (data is! Map<String, dynamic>) throw invalid;
    validate(data);
    return data;
  }

  static const _required = {
    'profile': {'id', 'name', 'created_at'},
    'categories': {'id', 'name', 'type', 'is_system'},
    'transactions': {
      'id',
      'category_id',
      'amount',
      'type',
      'transaction_date',
      'created_at',
    },
    'relationships': {'id', 'counterparty_name', 'created_at'},
  };
  static const _optional = {
    'profile': <String>{},
    'categories': {'icon', 'color'},
    'transactions': {'counterparty_name', 'memo', 'event_type'},
    'relationships': {'relationship_type', 'notes'},
  };

  static void validate(Map<String, dynamic> data) {
    final schema = data['schema'];
    if (data['app'] != 'sangbu-sangjo' ||
        (schema != 1 && schema != 2) ||
        (data['exported_at'] != null && !_date(data['exported_at'])) ||
        data.keys.any(
          (k) =>
              !const {'app', 'schema', 'exported_at'}.contains(k) &&
              !_required.containsKey(k) &&
              !(schema == 2 && _sections.containsKey(k)),
        )) {
      throw invalid;
    }
    var total = 0;
    for (final section in _sections.entries) {
      if (!data.containsKey(section.key)) continue;
      total += section.value(data[section.key]);
      if (total > maxRows) throw _tooMany;
    }
    for (final entry in _required.entries) {
      final rows = data[entry.key];
      if (rows is! List || (entry.key == 'profile' && rows.length > 1)) {
        throw invalid;
      }
      total += rows.length;
      if (total > maxRows) throw _tooMany;
      for (final row in rows) {
        if (row is! Map || !entry.value.every(row.containsKey)) throw invalid;
        for (final field in row.entries) {
          final value = field.value;
          final key = field.key;
          if (_optional[entry.key]!.contains(key)) {
            if (value != null && !_text(value)) throw invalid;
          } else if (!entry.value.contains(key)) {
            throw invalid;
          } else {
            final valid = switch (key) {
              'type' => value == 'expense' || value == 'income',
              'is_system' => value is int && value == 0,
              'amount' => value is num && value.isFinite && value > 0,
              'created_at' || 'transaction_date' => _date(value),
              'id' || 'category_id' =>
                _text(value, 128) && (value as String).isNotEmpty,
              _ => _text(value),
            };
            if (!valid) throw invalid;
          }
        }
        if (entry.key == 'profile' && row['id'] != 'local-user') throw invalid;
      }
    }
  }

  /// Each check returns how many rows its section holds.
  static const _sections = {'reception': _desk, 'wedding_guests': _guestList};

  static const _deskFields = <String, bool Function(Object?)>{
    'id': _id,
    'side': _text,
    'couple': _text,
    'ticketsReceived': _count,
    'createdAt': _date,
    'salt': _base64,
    'pinHash': _base64,
    'nextNumber': _count,
    'weddingEventId': _optionalText,
    'groups': _list,
    'entries': _list,
    'handovers': _list,
  };
  static const _entryFields = <String, bool Function(Object?)>{
    'number': _count,
    'createdAt': _date,
    'name': _text,
    'group': _text,
    'adults': _count,
    'children': _count,
    'method': _method,
    'bearer': _text,
    'memo': _text,
    'amount': _optionalCount,
    'checkedByTwo': _flag,
    'sourceId': _optionalText,
    'weddingGuestId': _optionalText,
  };
  static const _handoverFields = <String, bool Function(Object?)>{
    'time': _date,
    'count': _count,
    'receiver': _text,
  };
  static const _listFields = <String, bool Function(Object?)>{
    'eventId': _id,
    'rows': _list,
  };
  static const _guestFields = <String, bool Function(Object?)>{
    'id': _id,
    'name': _text,
    'side': _text,
    'reply': _reply,
    'attended': _flag,
    'giftConfirmed': _flag,
    'thanked': _flag,
  };

  static int _desk(Object? value) {
    final desk = _record(value, _deskFields);
    final groups = desk['groups'] as List;
    final entries = [
      for (final row in desk['entries'] as List) _record(row, _entryFields),
    ];
    final handovers = desk['handovers'] as List;
    for (final row in handovers) {
      _record(row, _handoverFields);
    }
    if (!groups.every(_text) ||
        {for (final e in entries) e['number']}.length != entries.length) {
      throw invalid;
    }
    return groups.length + entries.length + handovers.length;
  }

  static int _guestList(Object? value) {
    final rows = _record(value, _listFields)['rows'] as List;
    final ids = {for (final row in rows) _record(row, _guestFields)['id']};
    if (rows.length > WeddingGuests.maxRows || ids.length != rows.length) {
      throw invalid;
    }
    return rows.length;
  }

  static Map _record(
    Object? row,
    Map<String, bool Function(Object?)> fields,
  ) {
    if (row is! Map ||
        !row.keys.every(fields.containsKey) ||
        !fields.entries.every((field) => field.value(row[field.key]))) {
      throw invalid;
    }
    return row;
  }

  static bool _id(Object? v) => _text(v, 128) && (v as String).isNotEmpty;
  static bool _optionalText(Object? v) => v == null || _text(v);
  static bool _count(Object? v) => v is int && v >= 0;
  static bool _optionalCount(Object? v) => v == null || _count(v);
  static bool _flag(Object? v) => v is bool;
  static bool _list(Object? v) => v is List;
  static bool _method(Object? v) =>
      ReceptionMethod.values.any((method) => method.name == v);
  static bool _reply(Object? v) =>
      GuestReply.values.any((reply) => reply.name == v);
  static bool _base64(Object? v) =>
      v is String &&
      v.length <= 128 &&
      v.length % 4 == 0 &&
      RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(v);
  static bool _text(Object? v, [int max = 16384]) =>
      v is String && v.length <= max && !v.contains('\u0000');
  static bool _date(Object? v) =>
      v is String && v.length <= 64 && DateTime.tryParse(v) != null;
}

String spreadsheetCsvCell(Object? value) {
  var text = (value ?? '').toString();
  if (RegExp(r'^[ \uFEFF]*[=+\-@\t\r\n＝＋－＠]').hasMatch(text)) {
    text = "'$text";
  }
  if (text.contains(RegExp(r'[,"\n\r]'))) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}
