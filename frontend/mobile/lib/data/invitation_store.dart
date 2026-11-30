import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

String newInvitationToken(int length) {
  final random = Random.secure();
  return base64UrlEncode(
    List.generate(length, (_) => random.nextInt(256)),
  ).replaceAll('=', '');
}

const invitationFields = <String, int>{
  'first': 30,
  'second': 30,
  'when': 16,
  'venue': 80,
  'address': 180,
  'greeting': 700,
  'phone': 17,
  'account': 160,
};

class PublishedInvitation {
  const PublishedInvitation(this.id, this.expires);

  factory PublishedInvitation.fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    final expiry = data['expires'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        expiry is! int) {
      throw const FormatException('발행 결과를 확인하지 못했어요.');
    }
    return PublishedInvitation(id, expiry);
  }

  final String id;
  final int expires;
  bool get expired => DateTime.now().millisecondsSinceEpoch ~/ 1000 >= expires;
}

class InvitationDraft {
  InvitationDraft({Map<String, String>? fields, this.owner, this.published})
    : fields = fields ?? {};

  final Map<String, String> fields;
  String? owner;
  PublishedInvitation? published;

  static const key = 'wedding-invitation-draft-v1';

  static Future<InvitationDraft> load() async {
    final stored = (await SharedPreferences.getInstance()).getString(key);
    if (stored == null) return InvitationDraft();
    final data = jsonDecode(stored) as Map<String, dynamic>;
    return InvitationDraft(
      fields: (data['fields'] as Map<String, dynamic>).cast<String, String>(),
      owner: data['owner'] as String?,
      published: data['id'] == null ? null : PublishedInvitation.fromJson(data),
    );
  }

  Future<void> save() async {
    if (!await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode({
        'fields': fields,
        'owner': owner,
        'id': published?.id,
        'expires': published?.expires,
      }),
    )) {
      throw const FormatException('이 브라우저에 초안을 저장하지 못했어요.');
    }
  }

  Future<void> clear() async {
    if (!await (await SharedPreferences.getInstance()).remove(key)) {
      throw const FormatException('이 브라우저의 초안을 지우지 못했어요.');
    }
  }
}

class InvitationApi {
  InvitationApi({Dio? client, String configuration = origin})
    : base = Uri.tryParse(configuration),
      _client =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 25),
              followRedirects: false,
            ),
          );

  static const origin = String.fromEnvironment('INVITATION_ORIGIN');
  final Uri? base;
  final Dio _client;

  bool get ready {
    final url = base;
    return url != null &&
        url.hasAuthority &&
        url.host.isNotEmpty &&
        url.userInfo.isEmpty &&
        !url.hasQuery &&
        !url.hasFragment &&
        url.path.isEmpty &&
        (url.scheme == 'https' ||
            (url.scheme == 'http' && url.host == '127.0.0.1'));
  }

  String url(PublishedInvitation page) =>
      base!.replace(path: '/i/${page.id}').toString();

  Options _auth(String token) => Options(
    contentType: Headers.jsonContentType,
    headers: {'Authorization': 'Bearer $token'},
  );

  Future<PublishedInvitation> publish({
    required String code,
    required String owner,
    required Map<String, String> fields,
    required List<List<int>> photos,
  }) async {
    final result = await _client.post<Map<String, dynamic>>(
      base!.replace(path: '/api/invitations').toString(),
      data: {
        for (final key in invitationFields.keys) key: fields[key] ?? '',
        'photos': photos.map(base64Encode).toList(),
        'owner': owner,
      },
      options: _auth(code),
    );
    final page = PublishedInvitation.fromJson(result.data!);
    if (result.data!['url'] != url(page)) {
      throw const FormatException('발행 주소를 확인하지 못했어요.');
    }
    return page;
  }

  Future<void> delete(PublishedInvitation page, String owner) async {
    await _client.delete<void>(
      base!.replace(path: '/api/invitations/${page.id}').toString(),
      options: _auth(owner),
    );
  }
}
