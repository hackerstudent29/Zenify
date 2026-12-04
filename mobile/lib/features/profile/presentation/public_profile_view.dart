import 'package:flutter/widgets.dart';

import '../../../design/zen/zen_artwork.dart';
import '../../../design/zen/zen_components.dart';
import '../../../design/zen/zen_icons.dart';
import '../../../design/zen/zen_tokens.dart';
import '../../achievements/domain/milestone_catalog.dart';
import '../../achievements/domain/title_catalog.dart';
import '../../achievements/presentation/zen_badge.dart';
import '../domain/countries.dart';
import '../domain/public_profile.dart';

/// Generated avatar: tinted orb with initial; the ring takes the best rarity.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.username, this.size = 96, this.ring = ZenColors.gold});
  final String username;
  final double size;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    final pal = ZenColors.palette(username);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [ring, ring.withValues(alpha: 0.35)]), boxShadow: [BoxShadow(color: ring.withValues(alpha: 0.35), blurRadius: 24)]),
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: pal), border: Border.all(color: ZenColors.ink, width: 3)),
        child: Center(child: Text(username.isEmpty ? '?' : username[0].toUpperCase(), style: ZenType.display.copyWith(fontSize: size * 0.42))),
      ),
    );
  }
}

/// What other people see. Used for "preview as others" and for visiting a friend.
class PublicProfileView extends StatelessWidget {
  const PublicProfileView({super.key, required this.p, this.topArtistImages = const {}});
  final PublicProfile p;
  final Map<String, String?> topArtistImages;

  @override
  Widget build(BuildContext context) {
    final title = p.titleId == null ? null : kTitleById[p.titleId!];
    final country = countryByCode(p.country);
    final chips = <Widget>[
      if (country != null) ZenPill(label: '${country.flag}  ${country.name}'),
      if (p.age != null) ZenPill(label: '${p.age}'),
      if (p.gender != null) ZenPill(label: p.gender!),
      for (final l in p.languages) ZenPill(label: l, color: ZenColors.goldHi),
      for (final g in p.genres) ZenPill(label: g, color: ZenColors.accentSoft),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.center, children: [
      ProfileAvatar(username: p.username, size: 104, ring: title?.rarity.color ?? ZenColors.gold),
      const SizedBox(height: 16),
      Text('@${p.username}', style: ZenType.title.copyWith(fontSize: 26)),
      if (p.realName != null) ...[const SizedBox(height: 4), Text(p.realName!, style: ZenType.body)],
      if (title != null) ...[const SizedBox(height: 14), SizedBox(width: 240, child: ZenTitlePlate.title(title, compact: true))],
      if (p.bio.isNotEmpty) ...[const SizedBox(height: 14), Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(p.bio, textAlign: TextAlign.center, style: ZenType.body.copyWith(color: ZenColors.text)))],
      if (p.hours != null) ...[
        const SizedBox(height: 22),
        Row(children: [
          Expanded(child: _Stat(value: p.hours!, label: 'Hours')),
          Expanded(child: _Stat(value: p.artists ?? 0, label: 'Artists')),
          Expanded(child: _Stat(value: p.streakBest ?? 0, label: 'Streak')),
        ]),
      ],
      if (chips.isNotEmpty) ...[
        const SizedBox(height: 20),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: chips),
      ],
      if (p.showcase.isNotEmpty) ...[
        const SizedBox(height: 26),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final id in p.showcase)
            if (kMilestoneById[id] != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: ZenBadge.milestone(kMilestoneById[id]!, size: 94)),
        ]),
      ],
      if (p.badgeCount != null) ...[
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const ZenIconView(ZenIcon.trophy, size: 16, color: ZenColors.gold),
          const SizedBox(width: 6),
          Text('${p.badgeCount} badges · ${p.titleCount ?? 0} titles', style: ZenType.caption.copyWith(color: ZenColors.textDim)),
        ]),
      ],
      if (p.topArtists.isNotEmpty) ...[
        const SizedBox(height: 26),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final a in p.topArtists)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Column(children: [ZenArtwork(seed: a, url: topArtistImages[a], shape: ArtworkShape.circle, width: 64), const SizedBox(height: 6), SizedBox(width: 70, child: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ZenType.caption.copyWith(fontSize: 11)))])),
        ]),
      ],
      if (p.memberSinceYm != null) ...[const SizedBox(height: 22), Text('Listening since ${p.memberSinceYm}', style: ZenType.caption)],
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final int value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(children: [
        ZenCountUp(value: value, style: ZenType.number.copyWith(fontSize: 30), duration: const Duration(milliseconds: 900)),
        const SizedBox(height: 4),
        Text(label.toUpperCase(), style: ZenType.eyebrow.copyWith(fontSize: 10)),
      ]);
}
