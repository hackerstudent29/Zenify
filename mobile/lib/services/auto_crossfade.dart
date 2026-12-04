import 'dart:math' as math;
import '../models/track.dart';
import 'crossfade_controller.dart';
import 'smart_queue_engine.dart';

class AutoPick {
  const AutoPick(this.style, this.reason, [this.bpm]);
  final CrossfadeStyle style;
  final String reason;
  final double? bpm;
  /// Sent to native as "style@bpm" (bpm tempo-syncs echo and gate).
  String get nativeId => bpm == null ? style.id : '${style.id}@${bpm!.round()}';
}

class AutoCrossfade {
  static AutoPick resolve({
    required Track from, required Track to, required String setting,
    required int seconds, required bool allowFx,
    Set<String>? disabledStyles,
  }) {
    final a = _Traits(from), b = _Traits(to);
    final bpm = a.bpm ?? b.bpm;
    if (setting != 'auto') return AutoPick(CrossfadeStyle.fromId(setting), 'Your choice', bpm);

    final fx = allowFx && seconds >= 2; // 2s+ is enough for DSP transitions
    final disabled = disabledStyles ?? const <String>{};
    final allowedPool = CrossfadeStyle.values
        .where((s) =>
            s != CrossfadeStyle.auto &&
            (fx || s.group == XfGroup.classic) &&
            !disabled.contains(s.id))
        .toList();
    if (allowedPool.isEmpty) {
      return AutoPick(CrossfadeStyle.smooth, 'Auto fallback (all effects off)', bpm);
    }
    if (allowedPool.length == 1) {
      final only = allowedPool.first;
      return AutoPick(only, 'Only ${only.label} enabled in Auto', bpm);
    }

    final sig = _pairHash(from.id, to.id);

    AutoPick pick(CrossfadeStyle s, String why) {
      if (allowedPool.contains(s)) return AutoPick(s, why, bpm);
      // Map disabled style to closest enabled style in the user's Auto pool
      final sameGroup = allowedPool.where((c) => c.group == s.group).toList();
      if (sameGroup.isNotEmpty) {
        return AutoPick(sameGroup[sig % sameGroup.length], why, bpm);
      }
      final plain = switch (s) {
        CrossfadeStyle.bassSwap || CrossfadeStyle.stutterGate || CrossfadeStyle.djBlend => CrossfadeStyle.djBlend,
        CrossfadeStyle.reverbWash ||
        CrossfadeStyle.tapeStop || CrossfadeStyle.slamCut => CrossfadeStyle.dip,
        _ => CrossfadeStyle.sCurve,
      };
      if (allowedPool.contains(plain)) return AutoPick(plain, why, bpm);
      if (allowedPool.contains(CrossfadeStyle.smooth)) {
        return AutoPick(CrossfadeStyle.smooth, why, bpm);
      }
      return AutoPick(allowedPool[sig % allowedPool.length], why, bpm);
    }

    AutoPick pickFrom(List<(CrossfadeStyle, String)> options) {
      final enabled = options.where((o) => allowedPool.contains(o.$1)).toList();
      if (enabled.isNotEmpty) {
        final chosen = enabled[sig % enabled.length];
        return AutoPick(chosen.$1, chosen.$2, bpm);
      }
      final primary = options.first;
      return pick(primary.$1, primary.$2);
    }

    final eDiff = b.energy - a.energy;
    final matched = a.bpm != null && b.bpm != null && _bpmClose(a.bpm!, b.bpm!);

    // 1. Short tracks / interludes (ignore unknown durationSeconds <= 0)
    if ((from.durationSeconds > 0 && from.durationSeconds < 100) ||
        (to.durationSeconds > 0 && to.durationSeconds < 100)) {
      return pick(CrossfadeStyle.linear, 'Short track: simple fade');
    }

    // 2. Same real album / soundtrack with matching mood & tight energy
    final aAlb = from.album.trim().toLowerCase();
    final bAlb = to.album.trim().toLowerCase();
    const genericAlbums = {'', 'single', 'unknown album', 'youtube music', 'music video'};
    if (!genericAlbums.contains(aAlb) &&
        aAlb == bAlb &&
        !a.remix &&
        !b.remix &&
        eDiff.abs() < 0.16 &&
        a.vibe == b.vibe) {
      return pick(CrossfadeStyle.smooth, 'Same album: seamless blend');
    }

    // 3. Live recordings: avoid clashing crowd acoustics
    if (a.live || b.live) {
      return pick(CrossfadeStyle.dip, 'Live recording: avoids mixing crowd noise');
    }

    // 4. Lo-Fi / Slowed & Reverb aesthetic
    if (a.lofi || b.lofi) {
      return pickFrom([
        (CrossfadeStyle.lofiDive, 'Lo-fi vibe: bit-crush & warm low-pass dive'),
        (CrossfadeStyle.tapeStop, 'Lo-fi vibe: analog tape stop hand-off'),
        (CrossfadeStyle.reverbWash, 'Lo-fi vibe: dreamy reverb dissolve'),
      ]);
    }

    // 5. Vintage / Retro vinyl aesthetic
    if (a.retro) {
      return pickFrom([
        (CrossfadeStyle.turntable, 'Retro vintage: vinyl brake slowing to next track'),
        (CrossfadeStyle.radioTune, 'Retro vintage: analog radio dial blend'),
        (CrossfadeStyle.tapeStop, 'Retro vintage: warm tape stop hand-off'),
      ]);
    }
    if (b.retro && !a.retro) {
      return pickFrom([
        (CrossfadeStyle.tapeStop, 'Vintage track: tape stop hand-off'),
        (CrossfadeStyle.radioTune, 'Vintage track: warm radio band transition'),
      ]);
    }

    // 6. Hip-hop / Rap / Drill / R&B hand-off
    if (a.hiphop && b.hiphop) {
      return matched
          ? pickFrom([
              (CrossfadeStyle.stutterGate, 'Hip-hop groove: tempo-synced stutter chop'),
              (CrossfadeStyle.bassSwap, 'Hip-hop groove: tight low-end bass swap'),
              (CrossfadeStyle.djBlend, 'Hip-hop groove: crisp club DJ blend'),
            ])
          : pickFrom([
              (CrossfadeStyle.turntable, 'Hip-hop hand-off: vinyl turntable brake'),
              (CrossfadeStyle.tapeStop, 'Hip-hop hand-off: analog tape stop'),
              (CrossfadeStyle.slamCut, 'Hip-hop hand-off: punchy slam cut'),
            ]);
    }
    if (a.rnb || b.rnb) {
      if (b.energy - a.energy >= 0.25) {
        return pickFrom([
          (CrossfadeStyle.hpRiser, 'R&B build: high-pass riser into upbeat groove'),
          (CrossfadeStyle.spinUp, 'R&B build: smooth spin-up into groove'),
        ]);
      }
      if (!matched && a.rnb && b.rnb) {
        return pickFrom([
          (CrossfadeStyle.rnbGlide, 'R&B & soul: smooth warm filter glide'),
          (CrossfadeStyle.reverbWash, 'R&B & soul: silky ambient reverb wash'),
          (CrossfadeStyle.sCurve, 'R&B & soul: expressive S-curve blend'),
        ]);
      }
    }

    // 7. Both High Energy (EDM / Club / Party / Kuthu / Mass)
    if (a.energy >= 0.60 && b.energy >= 0.60) {
      if (matched) {
        if (_keysOk(a.key, b.key) || a.remix || b.remix) {
          return pickFrom([
            (CrossfadeStyle.bassSwap, 'Beat-matched bangers: clean bass swap'),
            (CrossfadeStyle.djBlend, 'Beat-matched bangers: seamless club blend'),
            (CrossfadeStyle.flangerSweep, 'Beat-matched bangers: jet flanger sweep'),
          ]);
        } else if (a.electronic || b.electronic) {
          return pickFrom([
            (CrossfadeStyle.filterSweep, 'High-energy electronic: resonant filter sweep'),
            (CrossfadeStyle.flangerSweep, 'High-energy electronic: jet sweep swirl'),
            (CrossfadeStyle.bassSwap, 'High-energy electronic: tight bass swap'),
          ]);
        } else {
          return pickFrom([
            (CrossfadeStyle.stutterGate, 'High-energy dance: tempo stutter gate'),
            (CrossfadeStyle.bassSwap, 'High-energy dance: clean low-end swap'),
            (CrossfadeStyle.filterSweep, 'High-energy dance: resonant filter sweep'),
          ]);
        }
      } else {
        // High energy with contrasting tempos
        return (a.energy >= 0.72 && b.energy >= 0.72)
            ? pickFrom([
                (CrossfadeStyle.slamCut, 'High-tempo clash: slam cut with impact tail'),
                (CrossfadeStyle.turntable, 'High-tempo clash: quick vinyl brake hand-off'),
                (CrossfadeStyle.stutterGate, 'High-tempo clash: rhythmic stutter chop'),
              ])
            : pickFrom([
                (CrossfadeStyle.filterSweep, 'Tempos differ: smooth resonant sweep'),
                (CrossfadeStyle.flangerSweep, 'Tempos differ: energetic jet sweep'),
                (CrossfadeStyle.hpRiser, 'Tempos differ: crisp high-pass bridge'),
              ]);
      }
    }

    // 8. Energy Dynamics (Climbing or Dropping)
    if (eDiff <= -0.22) {
      if (b.sad || b.vibe == SmartVibe.devotional) {
        return pickFrom([
          (CrossfadeStyle.reverbWash, 'Cooling into emotion: ambient reverb wash'),
          (CrossfadeStyle.lofiDive, 'Cooling into emotion: warm low-pass dive'),
        ]);
      }
      if (b.acoustic) {
        return pickFrom([
          (CrossfadeStyle.radioTune, 'Cooling to acoustic: vintage radio band blend'),
          (CrossfadeStyle.reverbWash, 'Cooling to acoustic: gentle reverb dissolve'),
        ]);
      }
      if (b.hiphop || a.energy >= 0.72) {
        return pickFrom([
          (CrossfadeStyle.tapeStop, 'Energy drops sharply: tape stop hand-off'),
          (CrossfadeStyle.turntable, 'Energy drops sharply: vinyl brake slowdown'),
          (CrossfadeStyle.slamCut, 'Energy drops sharply: clean impact cut'),
        ]);
      }
      return pickFrom([
        (CrossfadeStyle.rnbGlide, 'Energy eases down: smooth warm filter glide'),
        (CrossfadeStyle.reverbWash, 'Energy eases down: soft ambient dissolve'),
        (CrossfadeStyle.dip, 'Energy eases down: clean dip transition'),
      ]);
    }
    if (eDiff >= 0.22) {
      if (b.electronic || b.remix) {
        return pickFrom([
          (CrossfadeStyle.spinUp, 'Energy rises: new song spins up to speed'),
          (CrossfadeStyle.hpRiser, 'Energy rises: high-pass riser build'),
          (CrossfadeStyle.flangerSweep, 'Energy rises: energetic jet sweep'),
        ]);
      }
      return pickFrom([
        (CrossfadeStyle.hpRiser, 'Energy rises: high-pass riser build'),
        (CrossfadeStyle.spinUp, 'Energy rises: smooth vinyl spin-up'),
        (CrossfadeStyle.filterSweep, 'Energy rises: resonant sweep lift'),
      ]);
    }

    // 9. Soft / Acoustic / Emotional / Devotional
    if (a.acoustic || b.acoustic) {
      return pickFrom([
        (CrossfadeStyle.radioTune, 'Acoustic warmth: vintage radio band blend'),
        (CrossfadeStyle.reverbWash, 'Acoustic warmth: natural room reverb'),
        (CrossfadeStyle.rnbGlide, 'Acoustic warmth: smooth warm filter glide'),
        (CrossfadeStyle.sCurve, 'Acoustic warmth: gentle S-curve fade'),
      ]);
    }
    if (b.sad || (a.sad && b.soft)) {
      return pickFrom([
        (CrossfadeStyle.reverbWash, 'Emotional pair: warm reverb wash'),
        (CrossfadeStyle.lofiDive, 'Emotional pair: mellow low-pass dive'),
        (CrossfadeStyle.rnbGlide, 'Emotional pair: smooth harmonic glide'),
      ]);
    }
    if (a.vibe == SmartVibe.devotional || b.vibe == SmartVibe.devotional) {
      return (b.energy >= 0.60)
          ? pick(CrossfadeStyle.hpRiser, 'Transitioning up: crisp high-pass riser')
          : pickFrom([
              (CrossfadeStyle.reverbWash, 'Sacred ambience: gentle reverb dissolve'),
              (CrossfadeStyle.sCurve, 'Sacred ambience: serene S-curve blend'),
            ]);
    }
    if (a.soft && b.soft) {
      return pickFrom([
        (CrossfadeStyle.rnbGlide, 'Both soft melodies: slow warm filter glide'),
        (CrossfadeStyle.reverbWash, 'Both soft melodies: airy reverb wash'),
        (CrossfadeStyle.radioTune, 'Both soft melodies: intimate radio warmth'),
        (CrossfadeStyle.smooth, 'Both soft melodies: seamless equal-power blend'),
      ]);
    }

    // 10. Different Languages: dip only when vibe/energy also contrasts strongly
    if (a.lang.isNotEmpty &&
        b.lang.isNotEmpty &&
        a.lang != b.lang &&
        (eDiff.abs() >= 0.16 || a.acoustic != b.acoustic)) {
      return pickFrom([
        (CrossfadeStyle.dip, 'Language & mood shift: clean fade through silence'),
        (CrossfadeStyle.radioTune, 'Language & mood shift: analog station tune'),
        (CrossfadeStyle.tapeStop, 'Language & mood shift: clean tape stop reset'),
      ]);
    }

    // 11. Same Artist (different albums / styles)
    if (from.artist.isNotEmpty && from.artist == to.artist) {
      if (a.energy >= 0.58 && b.energy >= 0.58) {
        return pickFrom([
          (CrossfadeStyle.djBlend, 'Same artist upbeat: tight DJ blend'),
          (CrossfadeStyle.bassSwap, 'Same artist upbeat: clean bass swap'),
          (CrossfadeStyle.filterSweep, 'Same artist upbeat: resonant sweep'),
        ]);
      }
      return pickFrom([
        (CrossfadeStyle.rnbGlide, 'Same artist: smooth harmonic glide'),
        (CrossfadeStyle.reverbWash, 'Same artist: ambient reverb bridge'),
        (CrossfadeStyle.sCurve, 'Same artist: natural S-curve flow'),
      ]);
    }

    // 12. Vibe / Genre matched transitions
    if (a.electronic || b.electronic) {
      return pickFrom([
        (CrossfadeStyle.flangerSweep, 'Electronic vibe: jet sweep swirl'),
        (CrossfadeStyle.filterSweep, 'Electronic vibe: resonant filter sweep'),
        (CrossfadeStyle.bassSwap, 'Electronic vibe: punchy bass swap'),
        (CrossfadeStyle.hpRiser, 'Electronic vibe: crisp high-pass riser'),
      ]);
    }
    if (a.vibe == SmartVibe.party || b.vibe == SmartVibe.party ||
        a.vibe == SmartVibe.energetic || b.vibe == SmartVibe.energetic) {
      return pickFrom([
        (CrossfadeStyle.filterSweep, 'Upbeat vibe: resonant filter sweep'),
        (CrossfadeStyle.bassSwap, 'Upbeat vibe: clean bass swap'),
        (CrossfadeStyle.stutterGate, 'Upbeat vibe: rhythmic stutter gate'),
        (CrossfadeStyle.djBlend, 'Upbeat vibe: club DJ blend'),
      ]);
    }
    if (a.vibe == SmartVibe.romantic || b.vibe == SmartVibe.romantic) {
      return pickFrom([
        (CrossfadeStyle.rnbGlide, 'Melodic romance: warm filter glide'),
        (CrossfadeStyle.reverbWash, 'Melodic romance: dreamy reverb wash'),
        (CrossfadeStyle.sCurve, 'Melodic romance: silky S-curve blend'),
        (CrossfadeStyle.smooth, 'Melodic romance: seamless equal-power blend'),
      ]);
    }
    if (a.vibe == SmartVibe.chill || b.vibe == SmartVibe.chill) {
      return pickFrom([
        (CrossfadeStyle.rnbGlide, 'Chill flow: smooth warm filter glide'),
        (CrossfadeStyle.lofiDive, 'Chill flow: warm low-pass dive'),
        (CrossfadeStyle.radioTune, 'Chill flow: mellow radio blend'),
        (CrossfadeStyle.reverbWash, 'Chill flow: soft ambient reverb'),
      ]);
    }

    // 13. Balanced pairs: match transitions to tempo relationship + deterministic pair character
    if (!matched) {
      const tempoBridge = [
        (CrossfadeStyle.filterSweep, 'Balanced shift: smooth resonant sweep'),
        (CrossfadeStyle.tapeStop, 'Tempo shift: tape stop hand-off'),
        (CrossfadeStyle.radioTune, 'Distinct grooves: radio band blend'),
        (CrossfadeStyle.sCurve, 'Balanced pair: smooth cinematic curve'),
      ];
      final chosen = tempoBridge[sig % tempoBridge.length];
      return pick(chosen.$1, chosen.$2);
    }

    const grooveBlend = [
      (CrossfadeStyle.djBlend, 'Matched groove: quick hand-off DJ blend'),
      (CrossfadeStyle.rnbGlide, 'Matched groove: warm low/high filter glide'),
      (CrossfadeStyle.flangerSweep, 'Matched tempo: crisp jet sweep'),
      (CrossfadeStyle.bassSwap, 'Matched groove: clean low-end swap'),
      (CrossfadeStyle.smooth, 'Balanced transition: equal-power blend'),
    ];
    final chosen = grooveBlend[sig % grooveBlend.length];
    return pick(chosen.$1, chosen.$2);
  }

  static int _pairHash(String a, String b) {
    var h = 17;
    for (final c in '$a|$b'.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  static bool _bpmClose(double x, double y) =>
      [1.0, 2.0, 0.5].any((r) => (x / (y * r) - 1).abs() < 0.04);

  /// Camelot keys (e.g. 8A): same letter and number within 1, or same number.
  static bool _keysOk(String? x, String? y) {
    final re = RegExp(r'^(\d{1,2})([AB])$', caseSensitive: false);
    final m = x == null ? null : re.firstMatch(x.trim());
    final n = y == null ? null : re.firstMatch(y.trim());
    if (m == null || n == null) return false;
    final d = (int.parse(m[1]!) - int.parse(n[1]!)).abs();
    final diff = math.min(d, 12 - d);
    return diff == 0 || (diff == 1 && m[2]!.toUpperCase() == n[2]!.toUpperCase());
  }
}

class _Traits {
  _Traits(Track t) {
    final s = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
    vibe = SmartQueueEngine.detectVibe(t);
    genre = SmartQueueEngine.detectGenre(t);
    lang = SmartQueueEngine.detectLanguage(t);
    live = RegExp(r'\blive\b|\bconcert\b|unplugged live|\bstadium\b|\btour\b').hasMatch(s);
    remix = RegExp(r'\bremix\b|\bmix\b|\bclub\b|\bedm\b|bass boost|\bextended\b|\bvip\b|\bparty\b|\bdance\b|\bbanger\b|\bmass\b|\bkuthu\b').hasMatch(s);
    acoustic = genre == 'acoustic' || RegExp(r'\bacoustic\b|\bunplugged\b|\bpiano\b').hasMatch(s);
    soft = RegExp(r'\bacoustic\b|\bpiano\b|\bunplugged\b|\blo-?fi\b|\bslowed\b|\bballad\b|\binstrumental\b|\bsleep\b|\bcalm\b|\bchill\b|\blullaby\b|\bmelody\b|\bpeaceful\b').hasMatch(s);
    hiphop = genre == 'hiphop' || RegExp(r'\brap\b|hip[\s-]?hop|\bdrill\b|\btrap\b|\bfreestyle\b|\bcypher\b').hasMatch(s);
    rnb = genre == 'rnb' || RegExp(r'\br&b\b|\brnb\b|\bsoul\b|the weeknd|justin bieber|\bsza\b|frank ocean|\bkhalid\b|bruno mars|sid sriram').hasMatch(s);
    lofi = genre == 'lofi' || RegExp(r'\blo-?fi\b|\bslowed\b|\breverb\b|\bchillhop\b|\bmidnight\b|\brainy\b|\baesthetic\b').hasMatch(s);
    retro = vibe == SmartVibe.retro || RegExp(r'\bretro\b|\bvintage\b|\bdisco\b|\b70s\b|\b80s\b|\b90s\b|\bclassic\b|\bnostalgia\b|\bvinyl\b|\boldies\b').hasMatch(s);
    electronic = genre == 'electronic' || RegExp(r'\bedm\b|\belectronic\b|\bsynth\b|\btechno\b|\bhouse\b|future bass|\bdubstep\b|\btrance\b|\belectro\b|starboy|blinding lights').hasMatch(s);
    sad = !remix && !electronic && RegExp(r'\bsad\b|\bheartbreak\b|\bbreakup\b|\blonely\b|\btears\b|\bcry\b|\bbroken\b|\bfarewell\b|\bpathos\b|\bsogam\b|\bkanneer\b|\bpirivu\b|\bbewafa\b|\bjudai\b|\balvida\b|\byaarum illaye\b|\bchanna mereya\b|\bkhairiyat\b|\bbekhayali\b').hasMatch(s);

    final rawBpm = _num(t, () => (t as dynamic).bpm);
    final rawEnergy = _num(t, () => (t as dynamic).energy);
    key = _str(() => (t as dynamic).key);

    // Multi-lingual NLP keyword & vibe scoring from SmartQueueEngine
    final estimatedEn = SmartQueueEngine.estimateEnergy(t);
    var e = rawEnergy ?? estimatedEn;
    if (rawEnergy == null) {
      if (vibe == SmartVibe.party || vibe == SmartVibe.energetic) {
        e = math.max(e, 0.74);
      } else if (vibe == SmartVibe.hiphop || genre == 'rock') {
        e = math.max(e, 0.64);
      } else if (vibe == SmartVibe.chill || sad || vibe == SmartVibe.devotional || acoustic) {
        e = math.min(e, 0.34);
      } else if (vibe == SmartVibe.romantic) {
        e = math.min(e, 0.42);
      }
      if (remix || electronic) e = math.min(1.0, e + 0.15);
      if (soft || lofi) e = math.max(0.0, e - 0.18);
    }
    energy = e.clamp(0.0, 1.0).toDouble();

    // Estimate realistic tempo BPM for beat-synced native DSP (echo / stutter gate)
    if (rawBpm != null) {
      bpm = rawBpm;
    } else {
      final hashOffset = _idHash(t.id) % 17 - 8; // deterministic -8..+8 BPM spread
      if (hiphop) {
        bpm = 92.0 + hashOffset;
      } else if (energy >= 0.70 || remix || electronic) {
        bpm = 126.0 + hashOffset;
      } else if (energy <= 0.35 || soft) {
        bpm = 76.0 + hashOffset;
      } else {
        bpm = 106.0 + hashOffset;
      }
    }
  }

  late final bool live, remix, soft, hiphop, rnb, lofi, retro, electronic, sad, acoustic;
  late final SmartVibe vibe;
  late final String genre, lang;
  late final double? bpm;
  late final double energy;
  late final String? key;

  static int _idHash(String id) {
    var h = 23;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return h;
  }

  static double? _num(Track t, dynamic Function() get) {
    try { final v = get(); return v is num && v > 0 ? v.toDouble() : null; } catch (_) { return null; }
  }
  static String? _str(dynamic Function() get) {
    try { final v = get(); return v is String && v.isNotEmpty ? v : null; } catch (_) { return null; }
  }
}
