import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:leeeo_app_core/leeeo_app_core.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'providers/auth_provider.dart';
import 'providers/transaction_provider.dart';
import 'providers/category_provider.dart';
import 'providers/analytics_provider.dart';
import 'providers/relationship_provider.dart';
import 'core/api_client.dart' show navigatorKey;
import 'core/app_config.dart';
import 'core/browser_storage.dart';
import 'core/app_info.dart';
import 'core/app_theme.dart';
import 'data/backup_format.dart';
import 'data/event_reminders.dart';
import 'data/reminder_platform.dart';
import 'widgets/app_shell.dart';
import 'widgets/delayed_spinner.dart';
import 'monetization/ads.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/profile_setup_screen.dart';
import 'screens/backup/backup_screen.dart';
import 'screens/home/home_screen.dart';
import 'screens/transactions/transaction_list_screen.dart';
import 'screens/transactions/transaction_form_screen.dart';
import 'screens/relationships/relationship_list_screen.dart';
import 'screens/analytics/analytics_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/reception/reception_screen.dart';
import 'screens/invitation/invitation_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 저장된 화면 테마(기본: 기기 설정)를 첫 화면 전에 읽어 깜빡임을 막는다. 실패해도 기기 설정으로 동작.
  final themeController = ThemeModeController();
  final tabHaptics = LeeeoTabHapticsController();
  await Future.wait([themeController.load(), tabHaptics.load()]);
  final appInfo = buildAppInfo(version: await _versionLabel());
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeModeController>.value(
          value: themeController,
        ),
        ChangeNotifierProvider<LeeeoTabHapticsController>.value(
          value: tabHaptics,
        ),
        Provider<LeeeoAppConfig>.value(value: appInfo),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider(create: (_) => CategoryProvider()),
        ChangeNotifierProvider(create: (_) => AnalyticsProvider()),
        ChangeNotifierProvider(create: (_) => RelationshipProvider()),
      ],
      child: const SangbuSangjoApp(),
    ),
  );
}

/// `1.1.1 (2)`. 읽지 못하면 null이고 설정의 버전 항목이 숨는다.
Future<String?> _versionLabel() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  } catch (e) {
    debugPrint('PackageInfo unavailable: $e');
    return null;
  }
}

class SangbuSangjoApp extends StatefulWidget {
  const SangbuSangjoApp({super.key});

  @override
  State<SangbuSangjoApp> createState() => _SangbuSangjoAppState();
}

class _SangbuSangjoAppState extends State<SangbuSangjoApp> {
  static const _transfer = MethodChannel('sangsang/transfer');
  final _messages = GlobalKey<ScaffoldMessengerState>();
  final _isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool _ready = false;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    if (_isAndroid) {
      _transfer.setMethodCallHandler((call) async {
        if (call.method == 'changed') await _openTransfer();
      });
    }
  }

  @override
  void dispose() {
    if (_isAndroid) _transfer.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _openTransfer() async {
    if (!_isAndroid || !_ready || !AppConfig.isLocal) return;
    if (_busy) {
      _changed = true;
      return;
    }
    _busy = true;
    try {
      final value = await _transfer.invokeMethod<Object>(
        'take',
        BackupFormat.maxBytes,
      );
      final nav = navigatorKey.currentState;
      if (!mounted || nav == null) return;
      if (value == 'home') {
        final path = context.read<AuthProvider>().isLoggedIn
            ? '/home'
            : '/setup';
        nav.pushNamedAndRemoveUntil(path, (_) => false);
      } else if (value is Uint8List) {
        await nav.push<void>(
          MaterialPageRoute(builder: (_) => BackupScreen(sharedBackup: value)),
        );
      }
    } on MissingPluginException {
      // Android 채널을 설치하지 않은 위젯 테스트.
    } on PlatformException catch (e) {
      _messages.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            e.code == 'too_large'
                ? BackupFormat.tooLarge
                : '백업 파일을 열 수 없어요. 기록 보관에서 파일을 직접 골라 주세요.',
          ),
        ),
      );
    } finally {
      _busy = false;
      if (_changed && mounted) {
        _changed = false;
        _openTransfer();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '상부상조',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: _messages,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: context.watch<ThemeModeController>().mode,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ko', 'KR')],
      // 웹 새로고침 시 주소(/home 등)와 관계없이 진입점부터 시작해 불필요한 '뒤로'를 막는다.
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute(
          builder: (_) => _AppEntryPoint(
            onReady: () {
              _ready = true;
              _openTransfer();
            },
          ),
        ),
      ],
      routes: {
        if (!AppConfig.isLocal) '/login': (_) => const LoginScreen(),
        '/setup': (_) => const ProfileSetupScreen(),
        '/home': (_) => const HomeScreen(),
        '/transactions': (_) => const TransactionListScreen(),
        '/transactions/new': (_) => const TransactionFormScreen(),
        '/relationships': (_) => const RelationshipListScreen(),
        '/analytics': (_) => const AnalyticsScreen(),
        '/backup': (_) => const BackupScreen(),
        '/settings': (_) => const SettingsScreen(),
        '/reception': (_) => const ReceptionScreen(),
        if (kIsWeb && AppConfig.isLocal)
          '/invitation': (_) => const InvitationScreen(),
      },
    );
  }
}

class _AppEntryPoint extends StatefulWidget {
  const _AppEntryPoint({required this.onReady});

  final VoidCallback onReady;

  @override
  State<_AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends State<_AppEntryPoint> {
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (kIsWeb && AppConfig.isLocal) unawaited(checkBrowserPersistence());
      // 광고 초기화 (UMP 동의 → iOS ATT → SDK). 실패해도 앱 흐름을 막지 않는다.
      appAds.init();
      // Not awaited: the ledger must open even if this is slow or fails.
      unawaited(_adoptOldReminder());
      _openRecords();
    });
  }

  Future<void> _adoptOldReminder() async {
    try {
      await adoptLegacyReminder(
        await EventReminderStore.open(),
        ReminderPlatform.current(),
      );
    } catch (e) {
      // Must not block the ledger; the reminder screen tries again.
      debugPrint('Old reminder not carried over: $e');
    }
  }

  Future<void> _openRecords() async {
    setState(() => _error = null);
    try {
      final auth = context.read<AuthProvider>();
      await auth.fetchMe();
      if (mounted) {
        // 로컬 모드: 프로필 없으면 최초 설정 화면, 서버 모드: 로그인 화면
        final entry = AppConfig.isLocal ? '/setup' : '/login';
        Navigator.pushReplacementNamed(
          context,
          auth.isLoggedIn ? '/home' : entry,
        );
        widget.onReady();
      }
    } catch (_) {
      if (mounted) setState(() => _error = '기록장을 열지 못했어요. 다시 시도해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: _error != null
          ? AppErrorState(message: _error!, onRetry: _openRecords)
          : kIsWeb
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.volunteer_activism_outlined,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text('상부상조', style: theme.textTheme.headlineMedium),
                    Text(
                      '경조사비 장부',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      liveRegion: true,
                      child: const Text('마음 기록장을 준비하고 있어요.'),
                    ),
                  ],
                ),
              ),
            )
          : const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('기록장을 여는 중이에요.'),
                  SizedBox(height: 16),
                  DelayedSpinner(),
                ],
              ),
            ),
    );
  }
}

// MyHomePage removed - replaced by SangbuSangjoApp routing
/*
class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  // This widget is the home page of your application. It is stateful, meaning
  // that it has a State object (defined below) that contains fields that affect
  // how it looks.

  // This class is the configuration for the state. It holds the values (in this
  // case the title) provided by the parent (in this case the App widget) and
  // used by the build method of the State. Fields in a Widget subclass are
  // always marked "final".

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _counter = 0;

  void _incrementCounter() {
    setState(() {
      // This call to setState tells the Flutter framework that something has
      // changed in this State, which causes it to rerun the build method below
      // so that the display can reflect the updated values. If we changed
      // _counter without calling setState(), then the build method would not be
      // called again, and so nothing would appear to happen.
      _counter++;
    });
  }

  @override
  Widget build(BuildContext context) {
    // This method is rerun every time setState is called, for instance as done
    // by the _incrementCounter method above.
    //
    // The Flutter framework has been optimized to make rerunning build methods
    // fast, so that you can just rebuild anything that needs updating rather
    // than having to individually change instances of widgets.
    return Scaffold(
      appBar: AppBar(
        // TRY THIS: Try changing the color here to a specific color (to
        // Colors.amber, perhaps?) and trigger a hot reload to see the AppBar
        // change color while the other colors stay the same.
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        // Here we take the value from the MyHomePage object that was created by
        // the App.build method, and use it to set our appbar title.
        title: Text(widget.title),
      ),
      body: Center(
        // Center is a layout widget. It takes a single child and positions it
        // in the middle of the parent.
        child: Column(
          // Column is also a layout widget. It takes a list of children and
          // arranges them vertically. By default, it sizes itself to fit its
          // children horizontally, and tries to be as tall as its parent.
          //
          // Column has various properties to control how it sizes itself and
          // how it positions its children. Here we use mainAxisAlignment to
          // center the children vertically; the main axis here is the vertical
          // axis because Columns are vertical (the cross axis would be
          // horizontal).
          //
          // TRY THIS: Invoke "debug painting" (choose the "Toggle Debug Paint"
          // action in the IDE, or press "p" in the console), to see the
          // wireframe for each widget.
          mainAxisAlignment: .center,
          children: [
            const Text('You have pushed the button this many times:'),
            Text(
              '$_counter',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _incrementCounter,
        tooltip: 'Increment',
        child: const Icon(Icons.add),
      ),
    );
  }
}
*/
