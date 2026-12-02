import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'config/theme.dart';
import 'providers/auth_provider.dart';
import 'providers/sales_provider.dart';
import 'providers/customer_provider.dart';
import 'providers/product_provider.dart';
import 'providers/call_plan_provider.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // sqflite has no native web implementation - back it with IndexedDB on web (desktop/mobile
  // keep using the default, platform-native factory sqflite already registers itself). Needs
  // `dart run sqflite_common_ffi_web:setup` once per machine to fetch web/sqlite3.wasm and
  // web/sqflite_sw.js (see sqflite_common_ffi_web's README) before `flutter run -d chrome`
  // will work - without it, the app still loads, but any sqflite call throws (surfaces to the
  // rep as "Could not save this action - please try again" on check-in/out/skip/add-visit).
  //
  // On a Windows machine with only Flutter's bundled Dart on PATH (no standalone `dart.exe`),
  // that setup command can fail two ways in a row - neither caused by this app's own code:
  //   1. webdev locates the SDK via `where.exe dart.exe`, which finds nothing when only the
  //      `dart.bat`/`dart` shims under <flutter>\bin are on PATH - prepend
  //      <flutter>\bin\cache\dart-sdk\bin to PATH for the one setup command to fix this part.
  //   2. build_runner then fails with "'dart compile' does not support build hooks, use 'dart
  //      build' instead" (a newer Dart SDK + build_runner's AOT-precompile step disagreeing
  //      over a hook-enabled dependency, e.g. sqlite3's native hooks, even though the actual
  //      build target is JS). Work around it by building directly instead of via the setup
  //      script: `cd .dart_tool/sqflite_common_ffi_web/setup/<version>` then
  //      `dart run build_runner build -o web:build --force-jit`, then copy the resulting
  //      `build/sqflite_sw.dart.js` to `web/sqflite_sw.js` and fetch the matching sqlite3.wasm
  //      (see that directory's own lib/src/setup/sqlite3_wasm_version.dart for the exact
  //      release URL) to `web/sqlite3.wasm`.
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  }

  // Set preferred orientations
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Set system UI overlay style
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  runApp(const ERPSalesApp());
}

class ERPSalesApp extends StatelessWidget {
  const ERPSalesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => SalesProvider()),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => CallPlanProvider()),
      ],
      child: MaterialApp(
        title: 'ERP Sales App',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AuthProvider>().checkAuthStatus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, authProvider, _) {
        switch (authProvider.status) {
          case AuthStatus.initial:
          case AuthStatus.loading:
            return const SplashScreen();
          case AuthStatus.authenticated:
            return const HomeScreen();
          case AuthStatus.unauthenticated:
          case AuthStatus.error:
            return const LoginScreen();
        }
      },
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.point_of_sale,
                size: 60,
                color: AppTheme.primaryColor,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'ERP Sales',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sales Representative App',
              style: TextStyle(
                fontSize: 14,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 48),
            const CircularProgressIndicator(
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}
