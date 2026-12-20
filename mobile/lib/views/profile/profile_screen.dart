import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../atlas/atlas.dart';
import '../../design_system/apple/apple_kit.dart' show Avatar, appleToast;
import '../../design_system/apple/apple_music_kit.dart';
import '../../design_system/widgets/zen_dropdown.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/auth_state.dart';
import '../../services/country_service.dart';
import '../../services/dock_visibility.dart';
import '../../services/user_preferences_service.dart';
import '../auth/onboarding_sheet.dart';
import '../auth/welcome_screen.dart';
import '../insights/insights_screen.dart';
import '../room_together/room_together_screen.dart';
import '../settings/settings_screen.dart';
import 'profile_edit_sheets.dart';

class ProfileScreen extends StatefulWidget {
  /// When opened from Settings, the navigation bar avoids redundant gear icon.
  const ProfileScreen({super.key, this.fromSettings = false});
  final bool fromSettings;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with HideDocksMixin {
  @override
  bool get hideMiniPlayerWhileActive => true;

  static const String _githubRepoUrl =
      'https://github.com/hackerstudent29/Zenify';
  static const String _updatesUrl = 'https://listenzenify.vercel.app/updates';
  static const String _sponsorUrl = 'https://github.com/sponsors/hackerstudent29';

  Future<void> _openExternalUrl(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      appleToast(context, 'Could not open link');
    }
  }

  static const _edit = Text(
    'Edit',
    style: TextStyle(
      fontFamily: 'SF Pro',
      color: AM.rose,
      fontSize: 17,
      fontWeight: FontWeight.w400,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final user = auth.user;

    return ListenableBuilder(
      listenable: Listenable.merge([
        UserPreferencesService.instance.prefsNotifier,
        CountryService.instance.countryNotifier,
      ]),
      builder: (context, _) {
        final country = CountryService.instance.currentCountry;
        final name = UserPreferencesService.resolveDisplayName(
          accountName: user?.name,
          displayName: user?.displayName,
          username: user?.username,
        );
        final handle = [
          if (user != null &&
              user.username.trim().isNotEmpty &&
              user.username != 'guest')
            '@${user.username.trim()}',
          if (user != null && user.email.trim().isNotEmpty) user.email.trim(),
        ].join(' · ');

        return AMPage(
          title: 'Account',
          trailing: widget.fromSettings
              ? null
              : DynamicIslandActionButton(
                  icon: CupertinoIcons.gear,
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const SettingsScreen(),
                    ),
                  ),
                ),
          children: [
            // 1. Identity
            AMSection(
              children: [
                AMRow(
                  leading: Avatar(name: name, size: 40),
                  title: name,
                  subtitle: handle.isNotEmpty
                      ? handle
                      : (auth.isLoggedIn ? 'Zenify Member' : 'Guest Listener'),
                  trailing: _edit,
                  onMenuTap: (anchor) => showIdentityEditSheet(context, anchor: anchor),
                ),
              ],
            ),

            if (!auth.isLoggedIn)
              AMSection(
                children: [
                  AMRow(
                    title: 'Sign In',
                    subtitle:
                        'Sync your library and see your Replay stats on every device.',
                    chevron: true,
                    onTap: () =>
                        Navigator.of(context, rootNavigator: true).push(
                          CupertinoPageRoute<void>(
                            fullscreenDialog: true,
                            builder: (_) => WelcomeScreen(
                              onFinished: () => Navigator.of(
                                context,
                                rootNavigator: true,
                              ).pop(),
                            ),
                          ),
                        ),
                  ),
                ],
              ),

            // 1b. Support Zenify (Solo Student Developer)
            AMSection(
              header: 'Built by One Student',
              footer:
                  'Zenify is solo-built by one student since Feb 2026 (10+ months & counting). Your sponsorship helps keep Zenify alive, covers maintenance, supports my college education, and helps me buy a better laptop.',
              children: [
                AMRow(
                  title: 'Sponsor Me',
                  subtitle: 'Support Zenify on GitHub Sponsors',
                  trailing: const Icon(
                    CupertinoIcons.heart_fill,
                    size: 15,
                    color: AM.rose,
                  ),
                  onTap: () => _openExternalUrl(context, _sponsorUrl),
                ),
              ],
            ),

            // 2. Music Preferences
            AMSection(
              header: 'Music Preferences',
              footer: 'These shape Home, Quick Picks and regional charts.',
              children: [
                AMRow(
                  title: 'Music Region',
                  value: '${country.code}  ${country.name}',
                  chevron: true,
                  onMenuTap: (anchor) => showRegionPickerSheet(context, anchor: anchor),
                ),
                AMRow(
                  title: 'Guided Setup',
                  subtitle: 'Re-run taste onboarding anytime',
                  chevron: true,
                  onTap: () => OnboardingSheet.show(context, isEditing: true),
                ),
              ],
            ),

            // 3. Your Music
            AMSection(
              header: 'Your Music',
              children: [
                AMRow(
                  title: 'Replay & Insights',
                  subtitle: 'Your listening statistics and highlights',
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const InsightsScreen(),
                    ),
                  ),
                ),
                AMRow(
                  title: 'Sound Atlas',
                  subtitle: 'Explore music scenes & radio around the globe',
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const AtlasScreen(),
                    ),
                  ),
                ),
              ],
            ),

            // 4. Social
            AMSection(
              header: 'Social',
              children: [
                AMRow(
                  title: 'WePlay',
                  subtitle: 'Listen with friends in real time',
                  chevron: true,
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const RoomTogetherScreen(),
                    ),
                  ),
                ),
              ],
            ),

            // 5. Sign Out
            if (auth.isLoggedIn)
              AMSection(
                children: [
                  AMRow(
                    title: 'Sign Out',
                    titleColor: AM.rose,
                    subtitle: user?.email,
                    onTap: () => _confirm(
                      context,
                      title: 'Sign Out',
                      message: 'Are you sure you want to sign out of Zenify?',
                      action: 'Sign Out',
                      onConfirm: auth.signOut,
                    ),
                  ),
                ],
              ),

            // 7. Delete Account
            if (auth.isLoggedIn)
              AMSection(
                children: [
                  AMRow(
                    title: 'Delete Account',
                    titleColor: AM.rose,
                    subtitle: 'Permanently remove your account and data',
                    onTap: () => showAMSheet<void>(
                      context,
                      (_) => _DeleteAccountSheet(
                        accountEmail: auth.user?.email ?? '',
                        onDeleted: () => auth.signOut(),
                      ),
                      allowAdaptive: false,
                    ),
                  ),
                ],
              ),
            AMSection(
              header: 'Zenify',
              children: [
                AMRow(
                  title: 'GitHub',
                  trailing: const Icon(CupertinoIcons.arrow_up_right, size: 14, color: AM.rose),
                  onTap: () => _openExternalUrl(context, _githubRepoUrl),
                ),
                AMRow(
                  title: 'Zenify Updates',
                  trailing: const Icon(CupertinoIcons.arrow_up_right, size: 14, color: AM.rose),
                  onTap: () => _openExternalUrl(context, _updatesUrl),
                ),
                AMRow(
                  title: 'Sponsor Zenify',
                  trailing: const Icon(CupertinoIcons.heart_fill, size: 14, color: AM.rose),
                  onTap: () => _openExternalUrl(context, _sponsorUrl),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String action,
    required FutureOr<void> Function() onConfirm,
  }) async {
    final ok = await ZenDropdown.showConfirmSheet(
      context: context,
      title: title,
      message: message,
      confirmLabel: action,
      isDestructive: true,
      icon: CupertinoIcons.exclamationmark_triangle,
    );
    if (ok) {
      await onConfirm();
    }
  }
}

class _DeleteAccountSheet extends StatefulWidget {
  const _DeleteAccountSheet({
    required this.accountEmail,
    required this.onDeleted,
  });

  final String accountEmail;
  final VoidCallback onDeleted;

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  bool _otpSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final entered = _emailCtrl.text.trim().toLowerCase();
    final actual = widget.accountEmail.trim().toLowerCase();
    if (entered.isEmpty || entered != actual) {
      setState(() => _error = 'Enter the exact email linked to this account.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await http.post(
        Uri.parse('${ApiService.baseUrl}/api/auth/otp/request'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': entered}),
      );
      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        setState(() {
          _otpSent = true;
          _busy = false;
        });
      } else {
        setState(() {
          _busy = false;
          _error = 'Could not send OTP. Please try again.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Network error. Please try again.';
        });
      }
    }
  }

  Future<void> _verifyAndDelete() async {
    final otp = _otpCtrl.text.trim();
    if (otp.length < 4) {
      setState(() => _error = 'Enter the verification code sent to your email.');
      return;
    }
    final email = widget.accountEmail.trim().toLowerCase();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final verifyRes = await http.post(
        Uri.parse('${ApiService.baseUrl}/api/auth/otp/verify'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'otp': otp}),
      );
      if (verifyRes.statusCode < 200 || verifyRes.statusCode >= 300) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'Invalid or expired code.';
          });
        }
        return;
      }
      final token = await AuthService.instance.getAccessToken();
      if (token != null) {
        await http.delete(
          Uri.parse('${ApiService.baseUrl}/api/me/account'),
          headers: {'Authorization': 'Bearer $token'},
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onDeleted();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not delete account. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AMSheetFrame(
      title: _otpSent ? 'Verify Code' : 'Delete Account',
      subtitle: _otpSent
          ? 'Enter the code sent to ${widget.accountEmail}'
          : 'Confirm your email to permanently delete this account.',
      leadingLabel: 'Cancel',
      actionLabel: _otpSent ? 'Delete' : 'Send OTP',
      actionLoading: _busy,
      onAction: _otpSent ? _verifyAndDelete : _sendOtp,
      heightFactor: 0.44,
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          AMSection(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CupertinoTextField(
                  controller: _otpSent ? _otpCtrl : _emailCtrl,
                  keyboardType: _otpSent
                      ? TextInputType.number
                      : TextInputType.emailAddress,
                  autocorrect: false,
                  cursorColor: AM.rose,
                  style: const TextStyle(color: AM.label, fontSize: 16),
                  placeholder: _otpSent ? 'Enter OTP code' : 'Enter your email',
                  placeholderStyle:
                      const TextStyle(color: AM.label3, fontSize: 16),
                  decoration: const BoxDecoration(),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
              child: Text(
                _error!,
                style: const TextStyle(color: AM.rose, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _SessionsSheet extends StatefulWidget {
  const _SessionsSheet({required this.token});
  final String token;

  @override
  State<_SessionsSheet> createState() => _SessionsSheetState();
}

class _SessionsSheetState extends State<_SessionsSheet> {
  late Future<List<Map<String, dynamic>>?> _future = _load();

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${widget.token}',
  };

  Future<List<Map<String, dynamic>>?> _load() async {
    try {
      final r = await http.get(
        Uri.parse('${ApiService.baseUrl}/api/me/sessions'),
        headers: _headers,
      );
      if (r.statusCode != 200) return null;
      return (jsonDecode(r.body) as List<dynamic>).cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _revoke(Object? id) async {
    try {
      await http.delete(
        Uri.parse('${ApiService.baseUrl}/api/me/sessions/$id'),
        headers: _headers,
      );
    } catch (_) {}
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AMSheetFrame(
      title: 'Active Sessions',
      heightFactor: 0.6,
      body: FutureBuilder<List<Map<String, dynamic>>?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CupertinoActivityIndicator());
          }
          final list = snap.data;
          if (list == null) {
            return const Center(
              child: Text(
                'Could not load sessions',
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  color: AM.label2,
                  fontSize: 15,
                ),
              ),
            );
          }
          return ListView(
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              AMSection(
                footer:
                    '${list.length} signed-in device${list.length == 1 ? '' : 's'}',
                children: [
                  for (final s in list)
                    AMRow(
                      title: (s['deviceName'] as String?) ?? 'Device',
                      subtitle: s['isCurrent'] == true
                          ? '${s['platform'] ?? 'Mobile'} · This device'
                          : '${s['platform'] ?? 'Mobile'}',
                      trailing: s['isCurrent'] == true
                          ? null
                          : CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(28, 28),
                              onPressed: () => _revoke(s['id']),
                              child: const Text(
                                'Revoke',
                                style: TextStyle(
                                  fontFamily: 'SF Pro',
                                  color: AM.rose,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
