import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:riqma_pro/core/auth/role_router_screen.dart';
import 'package:riqma_pro/core/auth/user_session_provider.dart';
import 'package:riqma_pro/screens/login_screen.dart';

class _FakeSessionProvider extends UserSessionProvider {
  _FakeSessionProvider({this.throwError, this.resultSession});

  final Object? throwError;
  final UserSession? resultSession;

  @override
  Future<UserSession?> resolveAndLoadSession({
    AppWorkspaceMode? requestedMode,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (throwError != null) {
      throw throwError!;
    }
    return resultSession;
  }

  @override
  Future<void> clearSession() async {}
}

void main() {
  testWidgets(
    'RoleRouterScreen never throws during build and shows recovery card on error',
    (tester) async {
      final provider = _FakeSessionProvider(
        throwError: Exception('Network unavailable'),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<UserSessionProvider>.value(
          value: provider,
          child: const MaterialApp(home: RoleRouterScreen()),
        ),
      );

      // Initially shows branded workspace loading view
      expect(find.text('Loading workspace...'), findsOneWidget);

      // Post-frame callback triggers async resolution; wait for completion
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // Shows error recovery UI instead of infinite white loading screen
      expect(find.text('Unable to Load Session'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Back to Login'), findsOneWidget);
    },
  );

  testWidgets(
    'RoleRouterScreen falls back to LoginScreen when session resolves null',
    (tester) async {
      final provider = _FakeSessionProvider(resultSession: null);

      await tester.pumpWidget(
        ChangeNotifierProvider<UserSessionProvider>.value(
          value: provider,
          child: const MaterialApp(home: RoleRouterScreen()),
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );
}
