import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:riqma_pro/core/auth/role_router_screen.dart';
import 'package:riqma_pro/core/auth/user_session_provider.dart';
import 'package:riqma_pro/widgets/renom_loading_indicator.dart';

class _HangingSessionProvider extends UserSessionProvider {
  @override
  Future<UserSession?> resolveAndLoadSession({
    AppWorkspaceMode? requestedMode,
  }) async {
    return null;
  }

  @override
  Future<void> clearSession() async {}
}

void main() {
  testWidgets(
    'RenomLoadingIndicator renders, animates, and disposes cleanly',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: RenomLoadingIndicator(size: 54)),
          ),
        ),
      );
      expect(find.byType(RenomLoadingIndicator), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));

      // Unmount to ensure AnimationController disposes with no ticker leak
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      expect(find.byType(RenomLoadingIndicator), findsNothing);
    },
  );

  testWidgets(
    'RoleRouterScreen shows RenomLoadingIndicator instead of CircularProgressIndicator',
    (tester) async {
      final provider = _HangingSessionProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<UserSessionProvider>.value(
          value: provider,
          child: const MaterialApp(home: RoleRouterScreen()),
        ),
      );

      expect(find.byType(RenomLoadingIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Loading workspace...'), findsOneWidget);
    },
  );
}
