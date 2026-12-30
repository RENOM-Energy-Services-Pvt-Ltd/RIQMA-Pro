import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'core/auth/role_router_screen.dart';
import 'core/auth/user_session_provider.dart';
import 'firebase_options.dart';
import 'providers/app_settings_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'services/activity_log_service.dart';
import 'services/app_update_service.dart';
import 'services/notification_service.dart';
import 'services/renom_auth_service.dart';

/// Top-level background message handler (must be outside of any class)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Initialize Firebase if not already done
  await Firebase.initializeApp();
  debugPrint('Background message received: ${message.messageId}');
}

Future<void> main() async {
  // 1. This MUST be the first line
  WidgetsFlutterBinding.ensureInitialized();

  // Capture unhandled Flutter & platform async errors instead of terminating app silently.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}\n${details.stack}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Unhandled async error: $error\n$stack');
    return true;
  };
  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('ErrorWidget caught: ${details.exceptionAsString()}');
    return const Material(
      color: Colors.transparent,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Unable to display this section right now.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: Colors.grey),
          ),
        ),
      ),
    );
  };

  // Keep decoded image cache bounded to prevent OOM spikes on mid-range devices.
  PaintingBinding.instance.imageCache.maximumSize = 100;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;

  // Set system UI overlay style so status bar icons are dark on light backgrounds and nav bar is native
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  
  // 2. Initialize date formatting safely
  try {
    await initializeDateFormatting();
  } catch (e) {
    debugPrint('initializeDateFormatting error: $e');
  }
  
  // Note: AuditManager is initialized when starting an audit with a specific draftId
  // Do NOT initialize it here without a draftId

  // 2. Initialize Firebase
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // 3. Register background message handler (mobile only)
  if (!kIsWeb) {
    try {
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    } catch (e) {
      debugPrint('FirebaseMessaging.onBackgroundMessage error: $e');
    }
  }

  // 4. Enable Offline Persistence with standard bounded cache capacity (mobile only)
  if (!kIsWeb) {
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: 100 * 1024 * 1024, // 100 MB standard cache ceiling to avoid LRU GC thrashing
      );
    } catch (e) {
      debugPrint('Firestore settings error: $e');
    }
  }

  // 5. Initialize Renom Auth Session safely
  try {
    await RenomAuthService.instance.init();
  } catch (e) {
    debugPrint('RenomAuthService.init error: $e');
  }

  // 6. Clean any stale downloaded update APKs from cache (mobile only)
  if (!kIsWeb) {
    unawaited(AppUpdateService.instance.cleanOldApks());
  }

  // 7. Run App
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<AppSettingsProvider>(create: (_) => AppSettingsProvider()),
        ChangeNotifierProvider<UserSessionProvider>(create: (_) => UserSessionProvider()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // Global Navigator Key for context-free navigation if needed
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();

    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'RiQMA Pro',
      debugShowCheckedModeBanner: false,
      themeMode: themeProvider.themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.light,
        ),
        cardTheme: const CardThemeData(
          color: Colors.white,
          elevation: 2,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E1E1E),
          foregroundColor: Colors.white,
          elevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
          ),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.dark,
        ),
        cardTheme: const CardThemeData(
          color: Color(0xFF1E1E1E),
          elevation: 2,
        ),
      ),
      // Show Splash Screen first, then transition to AuthWrapper
      home: WindFarmSplash(
        onComplete: () {
          unawaited(ActivityLogService.instance.init());
          unawaited(NotificationService.instance.init().catchError((Object error) {
            debugPrint('NotificationService: Startup initialization failed: $error');
          }));
          // Navigate to Auth Wrapper using replacement to remove Splash from stack
          final navState = MyApp.navigatorKey.currentState;
          if (navState != null) {
            navState.pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const AuthWrapper()),
            );
          }
        },
      ),
    );
  }
}

/// Authentication Wrapper
/// Decides whether to show Dashboard or Login based on Renom Auth or Firebase Auth State
class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    final isLoginInProgress = context.select<UserSessionProvider, bool>(
      (provider) => provider.isLoginInProgress,
    );

    if (isLoginInProgress) {
      return const LoginScreen();
    }

    return ValueListenableBuilder<RenomUser?>(
      valueListenable: RenomAuthService.instance.userNotifier,
      builder: (context, renomUser, _) {
        if (renomUser != null && renomUser.jwtToken.isNotEmpty) {
          return const RoleRouterScreen();
        }

        return StreamBuilder<User?>(
          initialData: FirebaseAuth.instance.currentUser,
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const RoleRouterScreen();
            }
            if (snapshot.hasData &&
                snapshot.data != null &&
                !snapshot.data!.isAnonymous) {
              return const RoleRouterScreen();
            }
            return const LoginScreen();
          },
        );
      },
    );
  }
}
