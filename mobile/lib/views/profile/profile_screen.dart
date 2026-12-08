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
import '../../services/settings_service.dart';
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
      fontWeight: FontWeight.w500,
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
        final prefs = UserPreferencesService.instance.current;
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

        String summary(Iterable<String>? items, String empty) =>
            items == null || items.isEmpty ? empty : items.join(', ');

        return AMPage(
          title: 'Profile',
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
                  leading: Avatar(name: name, size: 46),
                  title: name,
                  subtitle: handle.isNotEmpty
                      ? handle
                      : (auth.isLoggedIn ? 'Zenify Member' : 'Guest Listener'),
                  trailing: _edit,
                  onTap: () => showIdentityEditSheet(context),
                ),
              ],
            ),

            // 1b. Zenify & Community Links
            AMSection(
              header: 'Zenify',
              children: [
                AMRow(
                  leading: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFF24292F),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: CupertinoColors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Center(
                      child: CustomPaint(
                        size: const Size(18, 18),
                        painter: _GitHubMarkPainter(),
                      ),
                    ),
                  ),
                  title: 'GitHub',
                  subtitle: 'Star the repo · github.com/hackerstudent29/Zenify',
                  trailing: const Icon(
                    CupertinoIcons.star_fill,
                    size: 14,
                    color: Color(0xFFF5B942),
                  ),
                  chevron: true,
                  onTap: () => _openExternalUrl(context, _githubRepoUrl),
                ),
                AMRow(
                  leading: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AM.rose.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      CupertinoIcons.arrow_up_circle_fill,
                      size: 19,
                      color: AM.rose,
                    ),
                  ),
                  title: 'Zenify Updates',
                  subtitle: 'listenzenify.vercel.app/updates',
                  chevron: true,
                  onTap: () => _openExternalUrl(context, _updatesUrl),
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

            // 2. Music Preferences
            AMSection(
              header: 'Music Preferences',
              footer: 'These shape Home, Quick Picks and regional charts.',
              children: [
                AMRow(
                  title: 'Music Region',
                  value: '${country.flag} ${country.name}',
                  chevron: true,
                  onTap: () => showRegionPickerSheet(context),
                ),
                AMRow(
                  title: 'Languages',
                  subtitle: summary(prefs?.languages, 'Not set'),
                  chevron: true,
                  onTap: () => showLanguagesPickerSheet(context),
                ),
                AMRow(
                  title: 'Genres & Vibes',
                  subtitle: summary(prefs?.genres, 'Not set'),
                  chevron: true,
                  onTap: () => showGenresPickerSheet(context),
                ),
                AMRow(
                  title: 'Favorite Artists',
                  subtitle: summary(
                    prefs?.favoriteArtists.map((a) => a.name),
                    'Not set',
                  ),
                  chevron: true,
                  onTap: () => showArtistsPickerSheet(context),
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
                  title: 'Room Together',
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

            // 5. Account & Security
            if (auth.isLoggedIn)
              AMSection(
                header: 'Account & Security',
                footer:
                    'Export includes your playlists, preferences and listening stats.',
                children: [
                  AMRow(
                    title: 'Active Sessions',
                    subtitle: 'Devices signed in to your account',
                    chevron: true,
                    onTap: () => _showSessions(context),
                  ),
                  AMRow(
                    title: 'Export My Data',
                    chevron: true,
                    onTap: () => _exportData(context),
                  ),
                  AMRow(
                    title: 'Clear Listening History',
                    subtitle: 'Reset personal playback history and stats',
                    titleColor: AM.rose,
                    onTap: () => _confirmClearHistory(
                      context,
                      context.read<SettingsState>(),
                    ),
                  ),
                ],
              ),

            // 6. Sign Out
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
                    onTap: () => _confirm(
                      context,
                      title: 'Delete Account',
                      message:
                          'This is permanent. Playlists, favorites and preferences will be deleted.',
                      action: 'Delete',
                      onConfirm: () async {
                        final token = await AuthService.instance
                            .getAccessToken();
                        if (token != null) {
                          await http.delete(
                            Uri.parse('${ApiService.baseUrl}/api/me/account'),
                            headers: {'Authorization': 'Bearer $token'},
                          );
                        }
                        auth.signOut();
                      },
                    ),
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

  Future<void> _confirmClearHistory(
    BuildContext context,
    SettingsState s,
  ) async {
    final ok = await ZenDropdown.showConfirmSheet(
      context: context,
      title: 'Clear Listening History',
      message:
          'This permanently resets your listening events, stats and Replay history on all devices.',
      confirmLabel: 'Clear History',
      isDestructive: true,
      icon: CupertinoIcons.trash,
    );
    if (ok && context.mounted) {
      final done = await s.clearListeningHistory();
      if (context.mounted) {
        appleToast(
          context,
          done ? 'Listening history cleared' : 'Could not clear history',
          icon: done
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.exclamationmark_circle,
        );
      }
    }
  }

  Future<void> _showSessions(BuildContext context) async {
    final token = await AuthService.instance.getAccessToken();
    if (token == null || !context.mounted) return;
    showAMSheet<void>(context, (_) => _SessionsSheet(token: token));
  }

  Future<void> _exportData(BuildContext context) async {
    final token = await AuthService.instance.getAccessToken();
    if (token == null) return;
    try {
      final res = await http.get(
        Uri.parse('${ApiService.baseUrl}/api/me/export'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && context.mounted) {
        appleToast(
          context,
          'Data archive export is ready',
          icon: CupertinoIcons.checkmark_circle_fill,
        );
      }
    } catch (_) {}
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

class _GitHubMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);
    final path = Path()
      ..moveTo(12, 1.27)
      ..cubicTo(5.92, 1.27, 1, 6.22, 1, 12.33)
      ..cubicTo(1, 17.22, 4.16, 21.37, 8.53, 22.84)
      ..cubicTo(9.08, 22.94, 9.28, 22.6, 9.28, 22.31)
      ..cubicTo(9.28, 22.05, 9.27, 21.19, 9.27, 20.28)
      ..cubicTo(6.21, 20.95, 5.56, 18.97, 5.56, 18.97)
      ..cubicTo(5.06, 17.69, 4.34, 17.35, 4.34, 17.35)
      ..cubicTo(3.34, 16.67, 4.42, 16.68, 4.42, 16.68)
      ..cubicTo(5.52, 16.76, 6.1, 17.82, 6.1, 17.82)
      ..cubicTo(7.08, 19.51, 8.67, 19.02, 9.3, 18.74)
      ..cubicTo(9.4, 18.02, 9.69, 17.53, 10.0, 17.26)
      ..cubicTo(7.56, 16.98, 5.0, 16.03, 5.0, 11.81)
      ..cubicTo(5.0, 10.61, 5.42, 9.63, 6.12, 8.86)
      ..cubicTo(6.01, 8.58, 5.63, 7.47, 6.23, 5.96)
      ..cubicTo(6.23, 5.96, 7.15, 5.66, 9.25, 7.09)
      ..cubicTo(10.13, 6.84, 11.06, 6.72, 12, 6.72)
      ..cubicTo(12.94, 6.72, 13.87, 6.84, 14.75, 7.09)
      ..cubicTo(16.85, 5.66, 17.77, 5.96, 17.77, 5.96)
      ..cubicTo(18.37, 7.47, 17.99, 8.58, 17.88, 8.86)
      ..cubicTo(18.58, 9.63, 19, 10.61, 19, 11.81)
      ..cubicTo(19, 16.04, 16.43, 16.97, 13.99, 17.25)
      ..cubicTo(14.39, 17.59, 14.74, 18.27, 14.74, 19.31)
      ..cubicTo(14.74, 20.8, 14.73, 21.99, 14.73, 22.31)
      ..cubicTo(14.73, 22.6, 14.93, 22.95, 15.49, 22.84)
      ..cubicTo(19.85, 21.37, 23, 17.22, 23, 12.33)
      ..cubicTo(23, 6.22, 18.08, 1.27, 12, 1.27)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = CupertinoColors.white
        ..style = PaintingStyle.fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
