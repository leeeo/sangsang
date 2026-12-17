import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';

import 'package:sqflite/sqflite.dart';
// 메시지를 직접 전달하는 팩토리를 만드는 공개 API가 없다(sqflite_common_ffi가 쓰는 것과 같은 진입점).
// ignore: implementation_imports
import 'package:sqflite_common/src/mixin/factory.dart'
    show SqfliteInvokeHandler, buildDatabaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:web/web.dart' as web;

import 'db_worker_recovery.dart';

/// Web: SQLite compiled to WASM, persisted in the browser (IndexedDB) via a shared worker.
DatabaseFactory? webDatabaseFactory() => _factory;

// 공유 워커가 없는 브라우저는 패키지가 페이지 전용 워커를 쓴다. 그 워커는 따로 끝나지 않는다.
final DatabaseFactory _factory = globalContext.has('SharedWorker')
    ? buildDatabaseFactory(
        tag: 'ffi_web',
        invokeMethod: RecoveringDbInvoker(_SharedWorkerLink.connect).invoke,
      )
    : databaseFactoryFfiWeb;

class _SharedWorkerLink implements DbWorkerLink {
  _SharedWorkerLink(this._worker, this._marker);

  final SqfliteInvokeHandler _worker;

  /// 이 연결이 붙은 워커의 메모리에만 있는 표시. 새로 만들어진 워커에는 없다.
  final String _marker;

  static Future<DbWorkerLink> connect() async {
    final marker = 'sangsang-link-${DateTime.now().microsecondsSinceEpoch}-'
        '${Random().nextInt(1 << 30)}';
    await _ask(['varSet', {'key': marker, 'value': true}]);
    // 팩토리는 첫 호출 때 같은 이름의 공유 워커에 새로 연결한다.
    return _SharedWorkerLink(
        createDatabaseFactoryFfiWeb() as SqfliteInvokeHandler, marker);
  }

  @override
  Future<Object?> invoke(String method, Object? arguments) =>
      _worker.invokeMethod<Object?>(method, arguments);

  @override
  Future<bool> isAlive() async {
    final reply = await _ask(['varGet', {'key': _marker}]) as Map;
    return (reply['result'] as Map)['value'] == true;
  }
}

/// sqflite_sw.js에 새 연결로 묻는다. 워커가 없으면 브라우저가 새로 띄운다.
/// 답을 기다리는 사이에 워커가 끝나면 그 질문은 오류 없이 버려지므로, 늦으면 다시 묻는다.
/// 바쁜 워커는 쌓인 질문에 차례로 답하고 먼저 온 답만 쓴다.
/// 주소와 이름은 sqflite_common_ffi_web이 쓰는 값과 같아야 같은 워커에 닿는다.
Future<Object?> _ask(Object message) {
  final reply = Completer<Object?>();
  final sent = <web.SharedWorker>[];
  Timer? again;
  var wait = const Duration(seconds: 1);
  void send() {
    final worker = web.SharedWorker(
        'sqflite_sw.js'.toJS, 'sqflite_common_ffi_web'.toJS);
    sent.add(worker);
    final channel = web.MessageChannel();
    worker.onerror = (web.Event _) {
      if (!reply.isCompleted) reply.completeError(const DbWorkerLost());
    }.toJS;
    channel.port1.onmessage = (web.MessageEvent event) {
      if (!reply.isCompleted) reply.complete(event.data.dartify());
    }.toJS;
    worker.port.postMessage(message.jsify(), [channel.port2].toJS);
    again = Timer(wait, send);
    if (wait < const Duration(seconds: 5)) wait += const Duration(seconds: 1);
  }

  send();
  return reply.future.whenComplete(() {
    again?.cancel();
    for (final worker in sent) {
      worker.port.close();
    }
  });
}
