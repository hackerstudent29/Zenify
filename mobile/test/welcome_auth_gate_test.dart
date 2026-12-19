import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mobile/views/auth/auth_ui.dart';
import 'package:mobile/services/auth_state.dart';
import 'package:mobile/services/dock_visibility.dart';
import 'package:mobile/services/user_preferences_service.dart';
import 'package:mobile/views/auth/onboarding_sheet.dart';
import 'package:mobile/views/auth/welcome_screen.dart';

class _TestAuthState extends AuthState {
  bool guestTapped = false;
  String? sentEmail;
  String? verifiedCode;
  bool legacyPasswordCalled = false;
  int requestCount = 0;

  @override
  Future<void> signIn(String email, String password) async {
    legacyPasswordCalled = true;
    throw StateError('Legacy password sign-in must not be used.');
  }

  @override
  Future<void> register(String name, String email, String password) async {
    legacyPasswordCalled = true;
    throw StateError('Legacy password registration must not be used.');
  }

  @override
  Future<({bool success, String message, int cooldownSec})> requestEmailOtp(
      String email) async {
    sentEmail = email;
    requestCount++;
    return (success: true, message: 'Sent', cooldownSec: 45);
  }

  @override
  Future<({bool success, bool isNewUser, String? error})> verifyEmailOtp(
      String email, String code) async {
    verifiedCode = code;
    return (success: true, isNewUser: false, error: null);
  }

  @override
  Future<void> continueAsGuest() async {
    guestTapped = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
      'AuthState shows Sign-In on launch, loops every 3 days for guests, and never for signed-in users',
      () async {
    final fresh = AuthState();
    await fresh.ensureLoaded();
    expect(fresh.shouldShowSignInPromptOnLaunch, isTrue);

    // Continue as Guest -> allowed straight in for < 3 days
    await fresh.continueAsGuest();
    expect(fresh.isGuest, isTrue);
    expect(fresh.isLoggedIn, isFalse);

    final acceptedAt =
        DateTime.fromMillisecondsSinceEpoch(fresh.lastGuestAcceptedAtMs!);
    expect(
      fresh.shouldShowSignInPromptAt(
        acceptedAt.add(const Duration(days: 2, hours: 23)),
      ),
      isFalse,
    );

    // After 3 days -> re-prompts Sign In
    expect(
      fresh.shouldShowSignInPromptAt(
        acceptedAt.add(const Duration(days: 3)),
      ),
      isTrue,
    );

    // Persisted across app restarts: still skips before 3 days, prompts at >= 3 days
    final restarted = AuthState();
    await restarted.ensureLoaded();
    expect(
      restarted.shouldShowSignInPromptAt(
        acceptedAt.add(const Duration(hours: 12)),
      ),
      isFalse,
    );
    expect(
      restarted.shouldShowSignInPromptAt(
        acceptedAt.add(const Duration(days: 4)),
      ),
      isTrue,
    );

    // Sign in permanently suppresses the Sign-In prompt forever
    await restarted.signIn('user@zenify.music', 'secret');
    expect(restarted.isLoggedIn, isTrue);
    expect(
      restarted.shouldShowSignInPromptAt(
        acceptedAt.add(const Duration(days: 365)),
      ),
      isFalse,
    );
  });

  testWidgets(
      'WelcomeScreen renders the Stitch-style auth controls and preserves guest onboarding',
      (tester) async {
    late _TestAuthState auth;
    await tester.runAsync(() async {
      await UserPreferencesService.instance.clearLocal();
      auth = _TestAuthState();
      await auth.ensureLoaded();
    });
    var finished = false;

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthState>.value(
        value: auth,
        child: MaterialApp(
          home: WelcomeScreen(
            onFinished: () => finished = true,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(AuthButton), findsNWidgets(3));
    expect(DockVisibility.hideMiniPlayerNotifier.value, isTrue);
    expect(find.text('Welcome to Zenify.'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);

    await tester.ensureVisible(find.text('Continue as Guest'));
    await tester.tap(find.text('Continue as Guest'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(auth.guestTapped, isTrue);
    expect(finished, isFalse);
    expect(find.byType(OnboardingSheet), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'WelcomeScreen skips OnboardingSheet on Guest when onboarding was already completed',
      (tester) async {
    late _TestAuthState auth;
    await tester.runAsync(() async {
      auth = _TestAuthState();
      await auth.ensureLoaded();
      await UserPreferencesService.instance.save(
        const OnboardingPrefs(
          completed: true,
          displayName: 'Arjun',
          countryCode: 'IN',
          countryName: 'India',
          languages: ['Tamil'],
          genres: ['Film Music'],
        ),
        syncRemote: false,
      );
    });
    var finished = false;

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthState>.value(
        value: auth,
        child: MaterialApp(
          home: WelcomeScreen(
            onFinished: () => finished = true,
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 1450));
    await tester.pump(const Duration(milliseconds: 1050));

    await tester.ensureVisible(find.text('Continue as Guest'));
    await tester.tap(find.text('Continue as Guest'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(auth.guestTapped, isTrue);
    expect(finished, isTrue);

    await tester.runAsync(() => UserPreferencesService.instance.clearLocal());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Sign in sends a real OTP request and verifies once',
      (tester) async {
    final auth = _TestAuthState();
    var finished = false;
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthState>.value(
        value: auth,
        child: MaterialApp(
          home: WelcomeScreen(onFinished: () => finished = true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign in / Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign In'), findsWidgets);
    expect(find.byType(AuthSegment), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ram@example.com');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Send Sign-in Code'));
    await tester.tap(find.text('Send Sign-in Code'));
    await tester.pumpAndSettle();

    expect(auth.sentEmail, 'ram@example.com');
    expect(auth.requestCount, 1);
    expect(find.text('Verification Code'), findsOneWidget);
    expect(find.text('ram@example.com'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(auth.verifiedCode, '123456');
    expect(auth.legacyPasswordCalled, isFalse);
    expect(finished, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Forgot password explains and uses supported email recovery',
      (tester) async {
    final auth = _TestAuthState();
    await tester.pumpWidget(ChangeNotifierProvider<AuthState>.value(
      value: auth,
      child: const MaterialApp(home: WelcomeScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in / Create account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    expect(find.text('Forgot Password'), findsOneWidget);
    expect(find.textContaining('passwordless sign-in'), findsWidgets);
    expect(find.text('Send Sign-in Code'), findsOneWidget);
    expect(auth.legacyPasswordCalled, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

}
