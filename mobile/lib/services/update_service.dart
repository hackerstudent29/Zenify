import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../design_system/tokens/app_colors.dart';
import '../design_system/widgets/media_action_surface.dart';
import 'api_service.dart';
import '../design_system/widgets/zen_menu_route.dart';
import 'dock_visibility.dart';
import 'settings_service.dart';
import 'system_notification_service.dart';

/// Information regarding the latest available app release.
class UpdateInfo {
  const UpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.currentBuild,
    required this.latestVersion,
    required this.updateUrl,
    required this.releaseNotes,
    this.releaseDate = 'November 12, 2026',
    this.releaseTime = '03:00 PM IST',
    this.features = const [],
    this.fixes = const [],
    this.improvements = const [],
    this.isForceUpdate = false,
  });

  final bool hasUpdate;
  final String currentVersion;
  final int currentBuild;
  final String latestVersion;
  final String updateUrl;
  final String releaseNotes;
  final String releaseDate;
  final String releaseTime;
  final List<String> features;
  final List<String> fixes;
  final List<String> improvements;
  final bool isForceUpdate;
}

/// Service that checks for remote app updates and provides dialogs & update triggers.
class UpdateService {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const MethodChannel _appChannel = MethodChannel('com.zenify.mobile/app');

  final ValueNotifier<UpdateInfo?> availableUpdateNotifier = ValueNotifier<UpdateInfo?>(null);
  UpdateInfo? get availableUpdate => availableUpdateNotifier.value;

  bool _isChecking = false;
  bool get isChecking => _isChecking;

  bool _hasDismissedPrompt = false;
  bool get hasDismissedPrompt => _hasDismissedPrompt;

  void dismissPrompt() {
    _hasDismissedPrompt = true;
  }

  /// Compares [latest] semantic version against [current] installed version.
  /// Returns true if [latest] is strictly newer than [current].
  static bool isNewerVersion(String latest, String current) {
    try {
      var lClean = latest.trim().toLowerCase().replaceAll(RegExp(r'^v'), '').split('+')[0];
      var cClean = current.trim().toLowerCase().replaceAll(RegExp(r'^v'), '').split('+')[0];

      // Correct legacy typo where 1.0.11 was mistakenly tagged as 1.1.11
      if (lClean == '1.1.11') lClean = '1.0.11';
      if (cClean == '1.1.11') cClean = '1.0.11';
      // Treat 1.1.23 and 1.11.23 as the same release milestone
      if (lClean == '1.1.23') lClean = '1.11.23';
      if (cClean == '1.1.23') cClean = '1.11.23';

      // If current is 1.0.x and remote returned legacy 2.x from previous repo, ignore
      if (cClean.startsWith('1.') && lClean.startsWith('2.')) {
        return false;
      }
      if (lClean == cClean) return false;

      final lParts = lClean.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final cParts = cClean.split('.').map((e) => int.tryParse(e) ?? 0).toList();

      final maxLen = math.max(lParts.length, cParts.length);
      for (int i = 0; i < maxLen; i++) {
        final l = i < lParts.length ? lParts[i] : 0;
        final c = i < cParts.length ? cParts[i] : 0;
        if (l > c) return true;
        if (l < c) return false;
      }
    } catch (_) {}
    return false;
  }

  /// Checks remote configuration for updates.
  Future<UpdateInfo?> checkForUpdate({bool silent = true}) async {
    if (_isChecking) return availableUpdate;
    _isChecking = true;

    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version.isNotEmpty ? packageInfo.version : '1.0.9';
      final currentBuild = int.tryParse(packageInfo.buildNumber) ?? 13;

      // Remote config candidates in priority order (raw GitHub first for instantaneous release updates)
      final urls = [
        'https://raw.githubusercontent.com/hackerstudent29/Zenify/main/frontend/public/remote_config.json',
        'https://listenzenify.com/remote_config.json',
        '${ApiService.baseUrl}/remote_config.json',
        '${ApiService.liveCloudUrl}/remote_config.json',
      ];

      Map<String, dynamic>? configData;

      for (final url in urls) {
        try {
          final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 4));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(utf8.decode(res.bodyBytes));
            if (decoded is Map<String, dynamic>) {
              configData = decoded;
              break;
            }
          }
        } catch (_) {}
      }

      if (configData == null) {
        _isChecking = false;
        return null;
      }

      var latestAppVersion = (configData['latestAppVersion'] ?? configData['version'] ?? currentVersion).toString();
      if (latestAppVersion.trim().toLowerCase().replaceAll(RegExp(r'^v'), '').startsWith('1.1.11')) {
        latestAppVersion = '1.0.11';
      }
      final minAppVersion = (configData['minAppVersion'] ?? '1.0.0').toString();
      final updateUrl = (configData['updateUrl'] ?? 'https://listenzenify.com/downloads/zenify.apk').toString();
      final releaseDate = (configData['releaseDate'] ?? 'November 12, 2026').toString();
      final releaseTime = (configData['releaseTime'] ?? '03:00 PM IST').toString();

      List<String> parseList(dynamic val) {
        if (val is List) return val.map((e) => e.toString()).toList();
        return const [];
      }

      final features = parseList(configData['features']);
      final fixes = parseList(configData['fixes']);
      final improvements = parseList(configData['improvements']);

      final releaseNotes = (configData['releaseNotes'] ??
              '• Native Apple San Francisco Pro (SF Pro) typography across all screens and sheets\n• Liquid Glass 3-Dock Morphing Island with circular stadium edges\n• Smart left dock button: one-tap restoration to normal dock and miniplayer state\n• Stability & performance improvements')
          .toString();

      final remoteBuild = int.tryParse((configData['version'] ?? '').toString()) ?? 0;
      final hasUpdate = (remoteBuild > 0 && currentBuild >= remoteBuild)
          ? false
          : isNewerVersion(latestAppVersion, currentVersion);
      // Force update if explicitly marked in remote config or if current is below minAppVersion
      final isForceUpdate = configData['isForceUpdate'] == true || isNewerVersion(minAppVersion, currentVersion);

      final info = UpdateInfo(
        hasUpdate: hasUpdate,
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        latestVersion: latestAppVersion,
        updateUrl: updateUrl,
        releaseNotes: releaseNotes,
        releaseDate: releaseDate,
        releaseTime: releaseTime,
        features: features,
        fixes: fixes,
        improvements: improvements,
        isForceUpdate: isForceUpdate,
      );

      availableUpdateNotifier.value = info;
      _isChecking = false;

      if (hasUpdate) {
        unawaited(SystemNotificationService.instance.notifyAppUpdate(
          latestVersion: info.latestVersion,
          releaseNotes: info.releaseNotes,
        ));
      }

      return info;
    } catch (_) {
      _isChecking = false;
      return null;
    }
  }

  /// Opens the update download URL via native Android Intent.
  Future<bool> launchUpdate([String? url]) async {
    final targetUrl = url ?? availableUpdate?.updateUrl ?? 'https://listenzenify.com/downloads/zenify.apk';
    try {
      final success = await _appChannel.invokeMethod<bool>('openUrl', {'url': targetUrl});
      return success ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Displays an Apple Music / Zenify styled modal bottom sheet detailing the update.
  void showUpdateSheet(BuildContext context, UpdateInfo info, {bool configuredMenu = false, Offset? anchor}) {
    if (configuredMenu && !info.isForceUpdate) {
      ZenMenuRoute.show<void>(
        context: context,
        autoFloating: false,
        allowAdaptive: false,
        anchor: anchor,
        builder: (_) => _UpdateSheetContent(info: info, inMenu: true),
      );
      return;
    }
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    DockVisibility.runModal(
      () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        isDismissible: !info.isForceUpdate,
        enableDrag: !info.isForceUpdate,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(
          alpha: info.isForceUpdate ? 0.65 : 0.27,
        ),
        sheetAnimationStyle: AnimationStyle(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
          reverseDuration:
              reduce ? Duration.zero : const Duration(milliseconds: 200),
        ),
        builder: (sheetContext) {
          return PopScope(
            canPop: !info.isForceUpdate,
            child: _UpdateSheetContent(info: info),
          );
        },
      ),
    );
  }
}

class _UpdateSheetContent extends StatefulWidget {
  const _UpdateSheetContent({required this.info, this.inMenu = false});
  final bool inMenu;
  final UpdateInfo info;

  @override
  State<_UpdateSheetContent> createState() => _UpdateSheetContentState();
}

class _UpdateSheetContentState extends State<_UpdateSheetContent> {
  bool _isAutoUpdating = false;

  void _triggerAutoUpdate() {
    setState(() => _isAutoUpdating = true);
    HapticFeedback.heavyImpact();
    UpdateService.instance.launchUpdate(widget.info.updateUrl);
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final reduce = SettingsState.instance.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);

    Widget buildBody(BuildContext c, Color fg) {
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!info.isForceUpdate && !widget.inMenu)
            Center(
              child: Container(
                width: 34,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            )
          else
            const SizedBox(height: 4),

          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.crimson.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.crimson.withValues(alpha: 0.28),
                    width: 0.7,
                  ),
                ),
                child: const Icon(
                  Icons.system_update_rounded,
                  color: AppColors.crimson,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          info.isForceUpdate
                              ? 'REQUIRED UPDATE'
                              : 'UPDATE AVAILABLE',
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: fg,
                            letterSpacing: 0.2,
                          ),
                        ),
                        if (info.isForceUpdate) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.crimson.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color:
                                    AppColors.crimson.withValues(alpha: 0.45),
                              ),
                            ),
                            child: const Text(
                              'MANDATORY',
                              style: TextStyle(
                                fontFamily: 'SF Pro',
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: AppColors.crimson,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.crimson.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'v${info.latestVersion}',
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.crimson,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Installed: v${info.currentVersion}',
                          style: TextStyle(
                            fontFamily: 'SF Pro',
                            fontSize: 11.5,
                            color: fg.withValues(alpha: 0.58),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: fg.withValues(alpha: 0.065),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: fg.withValues(alpha: 0.07),
                width: 0.7,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 13,
                  color: fg.withValues(alpha: 0.65),
                ),
                const SizedBox(width: 6),
                Text(
                  'Released ${info.releaseDate} at ${info.releaseTime}',
                  style: TextStyle(
                    fontFamily: 'SF Pro',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (info.features.isNotEmpty)
                    _buildSectionCard(
                      fg: fg,
                      icon: Icons.auto_awesome_rounded,
                      title: "WHAT'S NEW",
                      accentColor: const Color(0xFFFF375F),
                      items: info.features,
                    ),
                  if (info.fixes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      fg: fg,
                      icon: Icons.build_circle_rounded,
                      title: 'FIXES & RESOLUTIONS',
                      accentColor: const Color(0xFF30D158),
                      items: info.fixes,
                    ),
                  ],
                  if (info.improvements.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      fg: fg,
                      icon: Icons.bolt_rounded,
                      title: 'PERFORMANCE & ARCHITECTURE',
                      accentColor: const Color(0xFF0A84FF),
                      items: info.improvements,
                    ),
                  ],
                  if (info.features.isEmpty &&
                      info.fixes.isEmpty &&
                      info.improvements.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: 0.065),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: fg.withValues(alpha: 0.07),
                          width: 0.7,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CHANGES IN THIS RELEASE',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.crimson,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            info.releaseNotes,
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 12.5,
                              color: fg.withValues(alpha: 0.85),
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              if (!info.isForceUpdate) ...[
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      UpdateService.instance.dismissPrompt();
                      Navigator.of(c).pop();
                    },
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: 0.075),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'Later',
                        style: TextStyle(
                          fontFamily: 'SF Pro',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                flex: info.isForceUpdate ? 1 : 2,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _isAutoUpdating ? null : _triggerAutoUpdate,
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_isAutoUpdating) ...[
                          const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.crimson,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Starting Update…',
                            style: TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.crimson,
                            ),
                          ),
                        ] else ...[
                          const Icon(
                            Icons.download_rounded,
                            color: AppColors.crimson,
                            size: 18,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            info.isForceUpdate
                                ? 'Update to Continue'
                                : 'Auto Update Now',
                            style: const TextStyle(
                              fontFamily: 'SF Pro',
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.crimson,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              UpdateService.instance.launchUpdate(
                'https://github.com/hackerstudent29/Zenify',
              );
            },
            child: Container(
              height: 44,
              width: double.infinity,
              decoration: BoxDecoration(
                color: fg.withValues(alpha: 0.075),
                borderRadius: BorderRadius.circular(999),
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    color: Color(0xFFFBBF24),
                    size: 17,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'Star the Repo on GitHub',
                    style: TextStyle(
                      fontFamily: 'SF Pro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: fg.withValues(alpha: 0.88),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    Icons.open_in_new_rounded,
                    color: fg.withValues(alpha: 0.5),
                    size: 13,
                  ),
                ],
              ),
            ),
          ),
        ],
      );

      return Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          widget.inMenu ? 16 : 16,
        ),
        child: reduce
            ? content
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, (1 - t) * 8),
                    child: child,
                  ),
                ),
                child: content,
              ),
      );
    }

    if (widget.inMenu) {
      return Builder(
        builder: (c) => SizedBox(
          width: double.infinity,
          child: buildBody(c, MediaActionSurface.foregroundOf(c)),
        ),
      );
    }

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Align(
        heightFactor: 1,
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: RepaintBoundary(
            child: MediaActionSurface(
              allowAdaptive: false,
              maxHeight: maxHeight,
              radius: BorderRadius.circular(29),
              child: Builder(
                builder: (c) => buildBody(c, MediaActionSurface.foregroundOf(c)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required Color fg,
    required IconData icon,
    required String title,
    required Color accentColor,
    required List<String> items,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.065),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: fg.withValues(alpha: 0.07),
          width: 0.7,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: accentColor),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'SF Pro',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 6, right: 8),
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontFamily: 'SF Pro',
                        fontSize: 12.5,
                        color: fg.withValues(alpha: 0.85),
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
