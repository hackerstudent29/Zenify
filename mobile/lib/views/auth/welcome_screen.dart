import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/user_preferences_service.dart';
import 'auth_ui.dart';
import 'email_otp_sheet.dart';
import 'google_logo.dart';
import 'onboarding_sheet.dart';

enum _AuthPage { welcome, signIn, signUp, email, otp, recovery }

enum _AuthOperation { idle, google, guest, send, resend, verify }

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, this.onFinished});
  final VoidCallback? onFinished;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin, HideDocksMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;

  _AuthPage _page = _AuthPage.welcome;
  _AuthPage _otpOrigin = _AuthPage.email;
  _AuthOperation _operation = _AuthOperation.idle;
  final ValueNotifier<String?> _errorNotifier = ValueNotifier<String?>(null);
  String? get _error => _errorNotifier.value;
  set _error(String? value) => _errorNotifier.value = value;
  String _requestedEmail = '';
  DateTime? _resendAt;
  Timer? _countdown;
  int _remaining = 0;
  bool _finishing = false;
  final _email = TextEditingController();
  final _code = TextEditingController();
  late final AnimationController _shake;

  @override
  void initState() {
    super.initState();
    _shake = AnimationController.unbounded(vsync: this, value: 0);
  }

  bool get _busy => _operation != _AuthOperation.idle || _finishing;
  bool get _validEmail =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email.text.trim());

  bool get _accountPage =>
      _page == _AuthPage.signIn || _page == _AuthPage.signUp;

  @override
  void dispose() {
    _countdown?.cancel();
    _errorNotifier.dispose();
    _email.dispose();
    _code.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _go(_AuthPage next) {
    if (_busy || _page == next) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _page = next;
      _error = null;
    });
  }

  void _back() {
    if (_busy) return;
    switch (_page) {
      case _AuthPage.welcome:
        Navigator.of(context).maybePop();
        break;
      case _AuthPage.otp:
        _code.clear();
        _go(_otpOrigin);
        break;
      case _AuthPage.recovery:
        _go(_AuthPage.signIn);
        break;
      default:
        _go(_AuthPage.welcome);
        break;
    }
  }

  void _begin(_AuthOperation operation) {
    setState(() {
      _operation = operation;
      _error = null;
    });
  }

  void _fail(String message, {bool shake = false}) {
    if (!mounted) return;
    setState(() {
      _operation = _AuthOperation.idle;
      _error = message;
    });
    HapticFeedback.mediumImpact();
    if (shake && !MediaQuery.disableAnimationsOf(context)) {
      _shake.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 900, damping: 16),
          _shake.value,
          0,
          240,
        ),
      );
    }
  }

  void _editEmail(String _) {
    if (_busy || _error == null) return;
    _error = null;
  }

  Future<void> _sendCode({bool resend = false}) async {
    if (_busy || (!resend && !_validEmail) || (resend && _remaining > 0))
      return;
    final address = resend ? _requestedEmail : _email.text.trim();
    final origin = _page;
    _begin(resend ? _AuthOperation.resend : _AuthOperation.send);
    FocusManager.instance.primaryFocus?.unfocus();
    final auth = context.read<AuthState>();
    try {
      final result = await auth.requestEmailOtp(address);
      if (!mounted) return;
      if (!result.success) {
        _fail(result.message);
        return;
      }
      _code.clear();
      setState(() {
        _requestedEmail = address;
        if (!resend) _otpOrigin = origin;
        _page = _AuthPage.otp;
        _operation = _AuthOperation.idle;
        _resendAt = DateTime.now().add(
          Duration(seconds: result.cooldownSec < 0 ? 0 : result.cooldownSec),
        );
        _remaining = _secondsUntilResend();
      });
      _startCountdown();
    } catch (_) {
      _fail('Unable to send a code. Please try again.');
    }
  }

  int _secondsUntilResend() {
    final milliseconds =
        _resendAt?.difference(DateTime.now()).inMilliseconds ?? 0;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  void _startCountdown() {
    _countdown?.cancel();
    if (_remaining == 0) return;
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = _secondsUntilResend();
      if (remaining != _remaining) setState(() => _remaining = remaining);
      if (remaining == 0) timer.cancel();
    });
  }

  Future<void> _pasteCode() async {
    if (_busy) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || _page != _AuthPage.otp || _busy) return;
      final value = data?.text?.trim() ?? '';
      if (!RegExp(r'^\d{6}$').hasMatch(value)) {
        _error = 'Copy a six-digit verification code first.';
        return;
      }
      _code.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
      _editCode(value);
    } catch (_) {
      if (mounted) _error = 'Unable to paste the code.';
    }
  }

  void _editCode(String value) {
    if (_busy || _page != _AuthPage.otp) return;
    if (_error != null) _error = null;
    if (value.length == 6) unawaited(_verifyCode());
  }

  Future<void> _verifyCode() async {
    if (_busy || !RegExp(r'^\d{6}$').hasMatch(_code.text)) return;
    final submitted = _code.text;
    _begin(_AuthOperation.verify);
    FocusManager.instance.primaryFocus?.unfocus();
    final auth = context.read<AuthState>();
    try {
      final result = await auth.verifyEmailOtp(_requestedEmail, submitted);
      if (!mounted) return;
      if (result.success) {
        TextInput.finishAutofillContext(shouldSave: false);
        _completeAuthentication(result.isNewUser);
      } else {
        _code.clear();
        _fail(result.error ?? 'Invalid verification code.', shake: true);
      }
    } catch (_) {
      _fail('Unable to verify the code. Please try again.', shake: true);
    }
  }

  Future<void> _google() async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _begin(_AuthOperation.google);
    final auth = context.read<AuthState>();
    try {
      final result = await auth.signInWithGoogle();
      if (!mounted) return;
      if (result.success) {
        _completeAuthentication(result.isNewUser);
      } else if (result.error?.toLowerCase().contains('cancel') ?? false) {
        setState(() => _operation = _AuthOperation.idle);
      } else {
        _fail(result.error ?? 'Google sign-in failed. Please try again.');
      }
    } catch (_) {
      _fail('Google sign-in failed. Please try again.');
    }
  }

  Future<void> _guest() async {
    if (_busy) return;
    _begin(_AuthOperation.guest);
    final auth = context.read<AuthState>();
    try {
      await auth.continueAsGuest();
      await UserPreferencesService.instance.ensureLoaded();
      if (!mounted) return;
      _completeAuthentication(!UserPreferencesService.instance.hasCompleted);
    } catch (_) {
      _fail('Unable to start guest mode. Please try again.');
    }
  }

  void _completeAuthentication(bool needsOnboarding) {
    if (!mounted || _finishing) return;
    _countdown?.cancel();
    setState(() {
      _finishing = true;
      _operation = _AuthOperation.idle;
    });
    if (!needsOnboarding) {
      _done();
      return;
    }
    OnboardingSheet.show(
      context,
      onCompleted: () {
        if (!mounted) return;
        if (Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop(true);
        }
        _done();
      },
    ).whenComplete(() {
      if (mounted && _finishing) {
        setState(() => _finishing = false);
      }
    });
  }

  void _done() {
    if (!mounted) return;
    if (widget.onFinished != null) {
      widget.onFinished!();
    } else {
      // PopScope blocks system back during requests, but the successful
      // authentication callback may intentionally close this route.
      final navigator = Navigator.of(context);
      if (navigator.canPop()) navigator.pop();
    }
  }

  Widget _errorNotice(String? error) {
    if (error == null) return const SizedBox.shrink(key: ValueKey('no-error'));
    return Padding(
      key: ValueKey(error),
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          error,
          style: AuthPalette.body.copyWith(
            color: AuthPalette.error,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _animatedError() => ValueListenableBuilder<String?>(
    valueListenable: _errorNotifier,
    builder: (context, error, _) => AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _errorNotice(error),
    ),
  );

  Widget _googleButton() => AuthButton(
    key: const ValueKey('google'),
    label: 'Continue with Google',
    onTap: _busy ? null : _google,
    loading: _operation == _AuthOperation.google,
    primary: false,
    icon: const GoogleLogo(size: 19),
  );

  Widget _emailField() => AuthField(
    label: 'Email address',
    placeholder: 'name@example.com',
    controller: _email,
    enabled: !_busy,
    onChanged: _editEmail,
    onSubmitted: (_) => _sendCode(),
  );

  Widget _sendButton(String label) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _email,
    builder: (_, _, _) => AuthButton(
      label: label,
      onTap: _busy || !_validEmail ? null : () => _sendCode(),
      loading: _operation == _AuthOperation.send,
    ),
  );

  Widget _footer(String prefix, String action, VoidCallback? onTap) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(prefix, style: AuthPalette.body.copyWith(fontSize: 12)),
      AuthLink(action, onTap: onTap),
    ],
  );

  Widget _welcome() => AuthLayout(
    back: Navigator.of(context).canPop()
        ? AuthBack(onTap: _busy ? null : _back)
        : null,
    footer: const Text(
      'By continuing, you agree to\nZenify’s Terms and Privacy Policy.',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: 'SF Pro',
        fontSize: 12,
        color: AuthPalette.muted,
        height: 1.4,
      ),
    ),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: AuthPalette.primary,
              borderRadius: BorderRadius.circular(28),
            ),
            child: const Icon(
              CupertinoIcons.waveform,
              color: AuthPalette.text,
              size: 28,
            ),
          ),
        ),
        const SizedBox(height: 20),
        const AuthHeading(
          'Welcome to Zenify.',
          'Sign in to access your library, playlists, and lossless audio across your devices.',
        ),
        const SizedBox(height: 30),
        AuthButton(
          label: 'Continue with Email',
          onTap: _busy ? null : () => _go(_AuthPage.email),
          icon: const Icon(
            CupertinoIcons.envelope,
            color: AuthPalette.text,
            size: 19,
          ),
        ),
        const SizedBox(height: 12),
        _googleButton(),
        const SizedBox(height: 12),
        AuthButton(
          label: 'Sign in / Create account',
          primary: false,
          onTap: _busy ? null : () => _go(_AuthPage.signIn),
        ),
        Center(
          child: _operation == _AuthOperation.guest
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: CupertinoActivityIndicator(color: AuthPalette.text),
                )
              : AuthLink(
                  'Continue as Guest',
                  muted: true,
                  onTap: _busy ? null : _guest,
                ),
        ),
        _animatedError(),
      ],
    ),
  );

  Widget _account() {
    final signup = _page == _AuthPage.signUp;
    return AuthLayout(
      back: AuthBack(onTap: _busy ? null : _back),
      footer: _footer(
        signup ? 'Already have an account?' : 'New to Zenify?',
        signup ? 'Sign In' : 'Create Account',
        _busy ? null : () => _go(signup ? _AuthPage.signIn : _AuthPage.signUp),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthSegment(
            index: signup ? 1 : 0,
            onChanged: _busy
                ? null
                : (i) => _go(i == 0 ? _AuthPage.signIn : _AuthPage.signUp),
          ),
          const SizedBox(height: 42),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: AuthHeading(
              signup ? 'Create Account' : 'Sign In',
              signup
                  ? 'Set up your profile for lossless audio and personalized mixes.'
                  : 'Enter your email address to continue.',
            ),
          ),
          const SizedBox(height: 24),
          _emailField(),
          const SizedBox(height: 12),
          // Password authentication is not supported by the supplied mobile
          // API. Never call legacy AuthState.signIn/register local profile mocks.
          Text(
            signup
                ? 'Verify your email first. Set up your profile after verification.'
                : 'Sign in securely using a one-time code instead of a password.',
            style: AuthPalette.body.copyWith(fontSize: 13),
          ),
          if (!signup)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                AuthLink(
                  'Use email code',
                  muted: true,
                  onTap: _busy ? null : () => _go(_AuthPage.email),
                ),
                AuthLink(
                  'Forgot password?',
                  onTap: _busy ? null : () => _go(_AuthPage.recovery),
                ),
              ],
            )
          else
            const SizedBox(height: 16),
          _animatedError(),
          const SizedBox(height: 10),
          _sendButton(signup ? 'Create Account' : 'Send Sign-in Code'),
          const SizedBox(height: 12),
          _googleButton(),
        ],
      ),
    );
  }

  Widget _emailPage({bool recovery = false}) => AuthLayout(
    back: AuthBack(onTap: _busy ? null : _back),
    footer: recovery
        ? _footer(
            'Need help?',
            'Use passwordless sign-in',
            _busy ? null : () => _go(_AuthPage.email),
          )
        : null,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthHeading(
          recovery ? 'Forgot Password' : 'Continue with Email',
          recovery
              ? 'Zenify currently uses passwordless sign-in. Enter your email to recover access with a secure one-time code.'
              : 'We’ll send a one-time 6-digit code to your inbox.',
        ),
        const SizedBox(height: 24),
        _emailField(),
        _animatedError(),
        const SizedBox(height: 16),
        _sendButton(recovery ? 'Send Sign-in Code' : 'Send Code'),
        const SizedBox(height: 12),
        AuthButton(
          label: recovery ? 'Back to Sign In' : 'Sign In / Create Account',
          primary: false,
          onTap: _busy ? null : () => _go(_AuthPage.signIn),
        ),
      ],
    ),
  );

  Widget _otpPage() => AuthLayout(
    back: AuthBack(onTap: _busy ? null : _back),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AuthHeading(
          'Verification Code',
          'Enter the 6-digit code sent to',
        ),
        Text(
          _requestedEmail,
          style: AuthPalette.body.copyWith(
            fontWeight: FontWeight.w600,
            color: AuthPalette.text,
          ),
        ),
        const SizedBox(height: 24),
        AnimatedBuilder(
          animation: _shake,
          builder: (_, child) => Transform.translate(
            offset: Offset(_shake.value.clamp(-12.0, 12.0).toDouble(), 0),
            child: child,
          ),
          child: AuthOtpInput(
            controller: _code,
            enabled: !_busy,
            onChanged: _editCode,
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AuthLink(
              'Paste code',
              muted: true,
              onTap: _busy ? null : _pasteCode,
            ),
            AuthLink(
              _operation == _AuthOperation.resend
                  ? 'Sending…'
                  : _remaining > 0
                  ? 'Resend in ${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}'
                  : 'Resend code',
              onTap: _busy || _remaining > 0
                  ? null
                  : () => _sendCode(resend: true),
            ),
          ],
        ),
        _animatedError(),
        const SizedBox(height: 10),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _code,
          builder: (_, value, _) => AuthButton(
            label: 'Verify Code',
            onTap: _busy || value.text.length != 6 ? null : _verifyCode,
            loading: _operation == _AuthOperation.verify,
          ),
        ),
        const SizedBox(height: 12),
        AuthButton(
          label: 'Change Email',
          primary: false,
          onTap: _busy ? null : _back,
        ),
      ],
    ),
  );

  Widget _currentPage() {
    switch (_page) {
      case _AuthPage.welcome:
        return _welcome();
      case _AuthPage.signIn:
      case _AuthPage.signUp:
        return _account();
      case _AuthPage.email:
        return _emailPage();
      case _AuthPage.recovery:
        return _emailPage(recovery: true);
      case _AuthPage.otp:
        return _otpPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final pageKey = ValueKey(_accountPage ? 'account' : _page.name);
    return PopScope(
      canPop: _page == _AuthPage.welcome && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _page != _AuthPage.welcome) _back();
      },
      child: Scaffold(
        backgroundColor: AuthPalette.background,
        resizeToAvoidBottomInset: true,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // A quiet static gradient, matching the welcome reference.
            // No expensive perpetual full-screen blur or shader repaint.
            AnimatedOpacity(
              opacity: _page == _AuthPage.welcome ? 1 : 0,
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              child: const RepaintBoundary(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-0.8, -1),
                      radius: 1.05,
                      colors: [Color(0xFF0F192A), AuthPalette.background],
                      stops: [0, 0.95],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: AutofillGroup(
                onDisposeAction: AutofillContextAction.cancel,
                child: AnimatedSwitcher(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  reverseDuration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  switchInCurve: const AuthPageSpringCurve(),
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final child in previous)
                        IgnorePointer(
                          child: ExcludeFocus(
                            child: ExcludeSemantics(child: child),
                          ),
                        ),
                      if (current != null) current,
                    ],
                  ),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.035, 0.012),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(key: pageKey, child: _currentPage()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
