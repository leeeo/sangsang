/// 웹 SQLite 공유 워커가 사라졌을 때 다시 연결한다.
///
/// 브라우저는 페이지가 열려 있어도 공유 워커를 끝낼 수 있다(광고 차단 같은 확장 프로그램의
/// 설치·업데이트·해제 때 확인). 끝난 워커로 보낸 메시지는 오류 없이 버려지고
/// sqflite는 답을 기다리며 DB 잠금을 쥐어서, 이후의 모든 저장·조회가 멈춘다.
library;

/// SQLite 워커 한 대에 대한 연결.
abstract class DbWorkerLink {
  Future<Object?> invoke(String method, Object? arguments);

  /// 이 연결의 워커가 살아 있는지 묻는다. 바쁜 워커는 답이 늦을 뿐 false가 아니다.
  Future<bool> isAlive();
}

/// 진행 중이던 트랜잭션이 워커와 함께 사라졌다. 저장되지 않았으므로 다시 시도하면 된다.
class DbWorkerLost implements Exception {
  const DbWorkerLost();

  @override
  String toString() => '저장소 연결이 끊겼어요. 다시 시도해 주세요.';
}

/// sqflite 호출(`invokeMethod`)을 워커에 전달하고, 워커가 죽으면 새 워커에서 이어 간다.
///
/// 트랜잭션 밖의 호출은 데이터베이스를 다시 연 뒤 다시 보낸다. 트랜잭션 안의 호출은
/// 앞선 문장이 새 워커에 없으므로 [DbWorkerLost]로 끝낸다.
class RecoveringDbInvoker {
  RecoveringDbInvoker(
    this._connect, {
    this.checkAfter = const Duration(seconds: 1),
  });

  final Future<DbWorkerLink> Function() _connect;

  /// 이 시간 안에 답이 없으면 워커가 살아 있는지 확인한다.
  final Duration checkAfter;

  /// 트랜잭션 번호에 워커 세대를 실어, 죽은 워커의 번호가 새 워커에 닿지 않게 한다.
  static const _generationSpan = 1000000;
  static const _attempts = 3;

  _Session? _session;
  Future<_Session>? _starting;
  var _generation = 0;

  /// sqflite가 아는 DB 번호별 열기 인자와, 연결마다 다시 걸어야 하는 설정.
  final _opened = <int, Map<Object?, Object?>>{};
  final _pragmas = <int, Map<String, Map<Object?, Object?>>>{};

  Future<Object?> invoke(String method, [Object? arguments]) async {
    final args = arguments is Map ? arguments : null;
    final transaction = args?['transactionId'] as int?;
    for (var attempt = 0; attempt < _attempts; attempt++) {
      final session = await _current();
      if (transaction != null &&
          transaction >= 0 &&
          transaction ~/ _generationSpan != session.generation) {
        // 죽은 워커의 트랜잭션은 커밋되지 않았다. 되돌릴 것도 없다.
        if (_sql(args).startsWith('ROLLBACK')) return null;
        throw const DbWorkerLost();
      }
      final reply = await _send(
          session, method, args == null ? arguments : _toWorker(session, args));
      if (reply != null) {
        final result = _fromWorker(session, method, args, reply.value);
        if (_commits(method, args)) await _persist(session);
        return result;
      }
    }
    throw const DbWorkerLost();
  }

  Future<_Session> _current() {
    final session = _session;
    if (session != null && !session.dead) return Future.value(session);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  /// 새 워커에 연결하고, 열려 있던 데이터베이스를 같은 상태로 다시 연다.
  Future<_Session> _start() async {
    for (var attempt = 0; attempt < _attempts; attempt++) {
      final session = _Session(await _connect(), _generation++);
      if (await _restore(session)) return _session = session;
    }
    throw const DbWorkerLost();
  }

  Future<bool> _restore(_Session session) async {
    for (final MapEntry(key: id, value: openArguments) in _opened.entries) {
      final opened = await _send(session, 'openDatabase', openArguments);
      if (opened == null) return false;
      session.ids[id] = (opened.value as Map)['id'] as int;
      for (final pragma in [...?_pragmas[id]?.values]) {
        final applied =
            await _send(session, 'execute', _toWorker(session, pragma));
        if (applied == null) return false;
        applied.value; // 설정이 실패했으면 그 오류를 올린다.
      }
    }
    return true;
  }

  /// 답을 돌려준다. 워커가 죽어 답이 오지 않을 호출이면 null.
  Future<_Reply?> _send(_Session session, String method, Object? args) async {
    final pending = session.link.invoke(method, args).then<_Reply?>(
          (value) => _Reply(value),
          onError: (Object error, StackTrace stack) =>
              _Reply.error(error, stack),
        );
    var wait = checkAfter;
    while (true) {
      final reply = await pending.timeout(wait, onTimeout: () => null);
      if (reply != null) return reply;
      if (!session.dead && await session.link.isAlive()) {
        if (wait < checkAfter * 5) wait += checkAfter;
        continue;
      }
      session.dead = true;
      // 생존 확인을 기다리는 사이에 도착한 답이 있으면 쓴다.
      return pending.timeout(Duration.zero, onTimeout: () => null);
    }
  }

  /// 워커의 IndexedDB 파일 시스템은 커밋한 내용을 나중에 기록한다(sqlite3 `IndexedDbFileSystem`은
  /// 내구성을 보장하지 않고 `flush`로만 기다릴 수 있다). 그 사이 워커가 끝나면 저장했다고 알린
  /// 기록이 사라진다. 워커가 `flush`를 부르는 유일한 호출이 `readDatabaseBytes`라서, 확정된 쓰기
  /// 뒤에 그것을 보내 기록이 끝날 때까지 결과를 돌려주지 않는다.
  Future<void> _persist(_Session session) async {
    for (final path in {for (final args in _opened.values) args['path']}) {
      final flushed = await _send(session, 'readDatabaseBytes', {'path': path});
      if (flushed == null) throw const DbWorkerLost();
      flushed.value;
    }
  }

  /// 트랜잭션 밖에서 내용을 바꾸는 호출과 COMMIT. 트랜잭션 안의 문장은 COMMIT 때 한 번만 기다린다.
  static bool _commits(String method, Map<Object?, Object?>? args) {
    final sql = _sql(args).trimLeft().toUpperCase();
    if (sql.startsWith('COMMIT') || sql.startsWith('END')) return true;
    final transaction = args?['transactionId'] as int?;
    if (transaction != null && transaction >= 0) return false;
    return switch (method) {
      'insert' || 'update' || 'batch' => true,
      'execute' => _writes.any(sql.startsWith),
      _ => false,
    };
  }

  static const _writes = [
    'INSERT', 'UPDATE', 'DELETE', 'REPLACE', 'CREATE', 'DROP', 'ALTER',
  ];

  Map<Object?, Object?> _toWorker(_Session session, Map<Object?, Object?> args) {
    final id = args['id'];
    final transaction = args['transactionId'] as int?;
    return {
      ...args,
      if (id is int) 'id': session.ids[id] ?? id,
      if (transaction != null && transaction >= 0)
        'transactionId': transaction % _generationSpan,
    };
  }

  /// 워커의 답을 sqflite가 아는 번호로 바꾸고, 다시 열 때 필요한 것을 기억한다.
  Object? _fromWorker(_Session session, String method,
      Map<Object?, Object?>? args, Object? result) {
    switch (method) {
      case 'openDatabase':
        final workerId = (result as Map)['id'] as int;
        var id = workerId;
        while (_opened.containsKey(id) && _opened[id]!['path'] != args!['path']) {
          id++;
        }
        _opened[id] = args!;
        session.ids[id] = workerId;
        return {...result, 'id': id};
      case 'closeDatabase':
        _opened.remove(args!['id']);
        _pragmas.remove(args['id']);
      case 'execute' when _sql(args).startsWith('PRAGMA foreign_keys'):
        (_pragmas[args!['id'] as int] ??= {})[_sql(args)] = args;
    }
    if (result is Map && result['transactionId'] is int) {
      return {
        ...result,
        'transactionId': session.generation * _generationSpan +
            (result['transactionId'] as int),
      };
    }
    return result;
  }

  static String _sql(Map<Object?, Object?>? args) =>
      (args?['sql'] as String?) ?? '';
}

class _Session {
  _Session(this.link, this.generation);

  final DbWorkerLink link;
  final int generation;

  /// sqflite가 아는 DB 번호 → 이 워커의 번호.
  final ids = <int, int>{};
  var dead = false;
}

class _Reply {
  _Reply(this._value) : _error = null, _stack = null;
  _Reply.error(Object this._error, StackTrace this._stack) : _value = null;

  final Object? _value;
  final Object? _error;
  final StackTrace? _stack;

  Object? get value {
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error, _stack!);
    return _value;
  }
}
