import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_components.dart';
import '../../../design/zen/zen_icons.dart';
import '../../../design/zen/zen_route.dart';
import '../../../design/zen/zen_tokens.dart';
import '../../achievements/domain/achievement_engine.dart';
import '../../achievements/domain/milestone_catalog.dart';
import '../../achievements/domain/title_catalog.dart';
import '../../achievements/presentation/zen_badge.dart';
import '../../replay/presentation/v2/replay_controller.dart';
import '../../replay/presentation/v2/replay_pages.dart';
import '../../replay/presentation/v2/replay_widgets.dart';
import '../domain/countries.dart';
import 'edit_profile_sheet.dart';
import 'public_profile_view.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.c});
  final ReplayController c;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  int _view = 0; // 0 = me, 1 = how others see me

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.c,
        builder: (context, _) {
          final c = widget.c;
          final p = c.profile;
          final snap = c.snapshot;
          return ZenPage(
            title: 'Profile',
            eyebrow: 'You',
            seed: p?.username ?? 'profile',
            actions: [ZenCircleButton(icon: ZenIcon.edit, size: 40, onTap: () => showEditProfileSheet(context, c), semanticLabel: 'Edit profile')],
            slivers: [
              if (p == null || snap == null)
                zenBox(_Onboard(onTap: () => showEditProfileSheet(context, c)), top: 20)
              else ...[
                zenBox(ZenSegmented(labels: const ['You', 'Public view'], index: _view, onChanged: (i) => setState(() => _view = i)), top: 4, bottom: 22),
                if (_view == 1)
                  zenBox(c.publicView() == null ? const SizedBox.shrink() : ZenEntrance(child: PublicProfileView(p: c.publicView()!, topArtistImages: {for (final a in c.aggregate?.topArtists ?? const []) a.artistName: a.imageUrl})))
                else ...[
                  zenBox(_Me(c: c), bottom: 24),
                  zenBox(const ZenSectionHeader(title: 'Showcase', eyebrow: 'Pinned'), bottom: 14),
                  zenBox(_Showcase(c: c), bottom: 24),
                  zenBox(ZenCard(
                    onTap: () => Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => TrophyRoomPage(c: c))),
                    child: Row(children: [
                      const ZenIconView(ZenIcon.trophy, size: 26, color: ZenColors.gold),
                      const SizedBox(width: 14),
                      Expanded(child: Text('${snap.unlockedCount} badges · ${snap.earnedTitles.length} titles', style: ZenType.headline)),
                      const ZenIconView(ZenIcon.chevronRight, size: 16, color: ZenColors.textFaint),
                    ]),
                  )),
                ],
              ],
            ],
          );
        },
      );
}

class _Onboard extends StatelessWidget {
  const _Onboard({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ZenEntrance(
        child: Column(children: [
          const ProfileAvatar(username: '?', size: 112),
          const SizedBox(height: 22),
          Text('Make it yours', style: ZenType.display.copyWith(fontSize: 30)),
          const SizedBox(height: 10),
          const Text('Pick a username and show off your badges', textAlign: TextAlign.center, style: ZenType.body),
          const SizedBox(height: 26),
          ZenButton(label: 'Create profile', icon: ZenIcon.user, style: ZenButtonStyle.gold, onPressed: onTap),
        ]),
      );
}

class _Me extends StatelessWidget {
  const _Me({required this.c});
  final ReplayController c;
  @override
  Widget build(BuildContext context) {
    final p = c.profile!;
    final snap = c.snapshot!;
    final eq = c.ledger.equippedTitleId;
    final title = (eq != null ? kTitleById[eq] : null) ?? AchievementEngine.suggestTitle(snap);
    final ring = title?.rarity.color ?? ZenColors.gold;
    final s = snap.stats;
    final country = countryByCode(p.country);
    final pr = p.privacy;

    Widget vis(String label, bool shown, {String? lead}) => Row(mainAxisSize: MainAxisSize.min, children: [
          ZenPill(label: lead == null ? label : '$lead  $label', color: shown ? ZenColors.text : ZenColors.textFaint),
          const SizedBox(width: 4),
          ZenIconView(shown ? ZenIcon.eye : ZenIcon.eyeOff, size: 13, color: shown ? ZenColors.gold : ZenColors.textFaint),
        ]);

    return ZenEntrance(
      child: Column(children: [
        ProfileAvatar(username: p.username, size: 112, ring: ring),
        const SizedBox(height: 16),
        Text('@${p.username}', style: ZenType.title.copyWith(fontSize: 28)),
        if (p.realName.isNotEmpty) ...[const SizedBox(height: 4), Row(mainAxisSize: MainAxisSize.min, children: [Text(p.realName, style: ZenType.body), const SizedBox(width: 6), ZenIconView(pr.showRealName ? ZenIcon.eye : ZenIcon.eyeOff, size: 14, color: pr.showRealName ? ZenColors.gold : ZenColors.textFaint)])],
        if (title != null) ...[
          const SizedBox(height: 14),
          SizedBox(width: 260, child: ZenPressable(onTap: () => Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => TrophyRoomPage(c: c, startOnTitles: true))), child: ZenTitlePlate.title(title, compact: true))),
        ],
        const SizedBox(height: 14),
        Text(p.bio.isEmpty ? 'Add a bio' : p.bio, textAlign: TextAlign.center, style: ZenType.body.copyWith(color: p.bio.isEmpty ? ZenColors.textFaint : ZenColors.text)),
        const SizedBox(height: 24),
        Row(children: [
          Expanded(child: _Stat(s.hours.floor(), 'Hours')),
          Expanded(child: _Stat(s.distinctArtists, 'Artists')),
          Expanded(child: _Stat(s.streakBest, 'Streak')),
        ]),
        const SizedBox(height: 22),
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
          if (country != null) vis(country.name, pr.showCountry, lead: country.flag),
          if (p.age != null) vis('${p.age}', pr.showAge),
          if (p.gender != null) vis(p.gender!.label, pr.showGender),
          for (final l in p.languages) vis(l, pr.showPreferences),
          for (final g in p.genres) vis(g, pr.showPreferences),
        ]),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final int value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(children: [
        ZenCountUp(value: value, style: ZenType.number.copyWith(fontSize: 32), duration: const Duration(milliseconds: 900)),
        const SizedBox(height: 4),
        Text(label.toUpperCase(), style: ZenType.eyebrow.copyWith(fontSize: 10)),
      ]);
}

class _Showcase extends StatelessWidget {
  const _Showcase({required this.c});
  final ReplayController c;
  @override
  Widget build(BuildContext context) {
    final ids = c.ledger.showcase;
    void open() => Navigator.of(context).push(ZenPageRoute<void>(builder: (_) => TrophyRoomPage(c: c)));
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      for (var i = 0; i < 3; i++)
        i < ids.length && kMilestoneById[ids[i]] != null
            ? ZenPressable(onTap: open, child: ZenBadge.milestone(kMilestoneById[ids[i]]!, size: 100))
            : ZenPressable(
                onTap: open,
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ZenColors.strokeStrong, width: 1.2)),
                  child: const Center(child: ZenIconView(ZenIcon.plus, size: 24, color: ZenColors.textFaint)),
                ),
              ),
    ]);
  }
}
