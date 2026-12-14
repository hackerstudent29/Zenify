/** Web port of mobile/lib/views/lyrics/lyrics_engine/{lyrics_physics,lyrics_models,lyrics_wave_mesh,lyrics_interlude}.dart. Seconds, CSS pixels. */
export const clamp = (v: number, lo = 0, hi = 1) => Math.min(hi, Math.max(lo, v));
export const smooth = (x: number) => {
  const p = clamp(x);
  return p * p * (3 - 2 * p);
};
const mix = (a: number, b: number, p: number) => a + (b - a) * p;
const times = [0, 0.08, 0.16, 0.22, 0.28, 0.35, 0.44, 0.6, 0.78, 1];
const values = [0, 0.025, 0.15, 0.39, 0.62, 0.76, 0.85, 0.94, 0.983, 1];
function slope(i: number) {
  if (!i || i === times.length - 1) return 0;
  const l = (values[i] - values[i - 1]) / (times[i] - times[i - 1]);
  const r = (values[i + 1] - values[i]) / (times[i + 1] - times[i]);
  return l + r === 0 ? 0 : (2 * l * r) / (l + r);
}
export function travel(t: number) {
  const p = clamp(t);
  let i = 0;
  while (i < times.length - 2 && p > times[i + 1]) i++;
  const span = times[i + 1] - times[i],
    u = (p - times[i]) / span,
    u2 = u * u,
    u3 = u2 * u;
  return (
    (2 * u3 - 3 * u2 + 1) * values[i] +
    (u3 - 2 * u2 + u) * span * slope(i) +
    (3 * u2 - 2 * u3) * values[i + 1] +
    (u3 - u2) * span * slope(i + 1)
  );
}
export const criticalSpring = (t: number) =>
  t >= 1 ? 1 : 1 - (1 + Math.sqrt(175) * t * 0.78) * Math.exp(-Math.sqrt(175) * t * 0.78);
export const easeInOut = (t: number) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
export const SCROLL_LEAD = 0.85,
  INTERLUDE_MIN = 4,
  LIFT = 2.2,
  WAVE_RELEASE = 0.34;
export function accentFor(text: string, seconds: number, last: boolean, accent?: number) {
  if (seconds <= 0 || (accent != null && accent < 0.18)) return 0;
  const length = Array.from(text.replace(/[\s.,!?;:…()]/g, "")).length;
  if (!length) return 0;
  let threshold = length >= 7 ? 950 : 1100;
  if (last) threshold = Math.min(threshold, 900);
  if ((accent ?? 0) >= 0.65) threshold = 750;
  if (seconds * 1000 < threshold) return 0;
  return clamp(
    0.3 + 0.55 * clamp((seconds * 1000 - threshold) / 1800) + (last ? 0.06 : 0) + (length >= 7 ? 0.04 : 0),
    0.3,
    1,
  );
}
export function normalMotion(age: number) {
  return { leading: smooth((age + 0.11) / 0.32), trailing: smooth((age + 0.11 - 0.075) / 0.32) };
}
export function waveSample(u: number, p: number, age: number, span: number, accent: number, width: number) {
  const long = smooth((span - 1.5) / 2.5),
    attack = smooth(age / Math.min(0.2, span * 0.32)),
    release = 1 - smooth((age - span) / WAVE_RELEASE);
  const gain = accent * (1 - 0.32 * long),
    feather = clamp(width * 0.28, 5, 28),
    front = -feather / 2 + p * (width + feather);
  const rise = attack * smooth((p - u + 0.45) / 0.45),
    d = (u - p) / (0.31 + 0.07 * long),
    crest = Math.exp(-0.5 * d * d);
  const dist = u * width - front,
    lit = 1 - smooth((dist + feather / 2) / feather);
  const gd = (dist + feather * 0.18) / (feather * 0.62);
  return {
    lift: -LIFT * rise,
    scale: 1 + 0.07 * gain * attack * release * crest,
    alpha: 0.2 + 0.8 * lit,
    glow: 0.085 * gain * smooth(p / 0.1) * (1 - smooth((p - 0.84) / 0.16)) * Math.exp(-0.5 * gd * gd),
  };
}
export function dotFrame(t: number, start: number, end: number, i: number, reduce = false) {
  const span = Math.max(0.6, end - start),
    close = Math.min(0.3, span * 0.34),
    fill = Math.max(0.3, span - close),
    third = end - close;
  const starts = [start, start + fill * 0.33, start + fill * 0.66],
    ends = [starts[1], starts[2], third];
  const age = Math.max(0, t - start),
    enter = reduce ? 1 : smooth(age / 0.55),
    exit = reduce ? 1 : 1 - smooth((t - third) / close),
    ep = 1 - exit;
  const breath = reduce ? 1 : 0.94 + 0.095 * Math.cos(((age - 1.65) * 2 * Math.PI) / 4.67),
    bloom = reduce ? 0 : smooth((t - third + 0.48) / 0.62);
  const anticipation = reduce ? 0 : Math.sin(Math.PI * clamp(ep * 1.6)) * 0.1;
  const group = mix(breath, 1.025, bloom) * mix(0.66, 1, enter) * mix(0.3, 1, exit) * (1 + anticipation);
  const q = clamp((t - starts[i]) / Math.max(0.05, ends[i] - starts[i])),
    local = age - i * 0.13,
    ei = reduce ? 1 : smooth(local / 0.35);
  const x = clamp(local / 0.5) - 1,
    s = 1.70158 * 1.25,
    pop = reduce ? 1 : x * x * ((s + 1) * x + s) + 1;
  return {
    x: (i - 1) * 28 * 0.62 * (group * (1 - 0.7 * ep * ep * ep) - 1),
    y: reduce ? 0 : Math.sin((age * 2 * Math.PI) / 1.6 - i * 0.9) * 28 * 0.05 * exit * enter,
    scale: group * clamp(pop, 0, 1.3),
    alpha: t < start - 0.05 || t > end + 0.05 ? 0 : clamp(ei * exit * mix(0.21, 1, q)),
    glow: reduce ? 0 : 0.26 * q,
  };
}
export type NativeLine = {
  groupId?: string | number;
  time: number;
  endTime?: number;
  text?: string;
  isBackground?: boolean;
  isInterlude?: boolean;
  isInstrumental?: boolean;
  isUnsynced?: boolean;
  words?: { time: number; endTime?: number }[];
};
export function lineEnd(l: NativeLine, next?: NativeLine) {
  const explicit = Number.isFinite(l.endTime) && l.endTime! > l.time ? l.endTime! : l.time;
  const end = Math.max(
    explicit,
    ...(l.words ?? []).map((w) =>
      Number.isFinite(w.endTime) ? w.endTime! : Number.isFinite(w.time) ? w.time + 0.16 : l.time,
    ),
  );
  if (end > l.time) return end;
  return next && next.time > l.time
    ? Math.min(next.time, l.time + Math.max(2, (l.text ?? "").split(/\s+/).length * 0.55))
    : l.time + Math.max(2.5, (l.text ?? "").split(/\s+/).length * 0.6);
}

// The scroll clock is already normalized. Android recovers this same value
// by inverting the travel curve from the native scroll position.
export function drift(t: number, distance: number, pixels: number, ms: number) {
  if (distance < 1 || distance > 6 || pixels <= 0.5 || travel(t) >= 0.999) return 0;
  const delay = Math.min(0.15, (Math.min(distance, 7 - distance) * 22) / ms);
  return clamp(pixels * (travel(t) - travel((t - delay) / (1 - delay))), 0, 16);
}

export function prepareTimeline(lines: NativeLine[]) {
  const groups = new Map<string | number, number>();
  const anchors: number[] = [],
    ends: number[] = [],
    ranks: number[] = [];
  let lead = -1,
    rank = 0;
  const rows = lines.map((line, i) => {
    let anchor = i;
    const group = line.groupId == null ? undefined : groups.get(line.groupId);
    const end = lineEnd(line, lines[i + 1]);
    if (line.isInterlude) {
      lead = -1;
      groups.clear();
    } else {
      if (group != null && line.time - lines[group].time < 12) anchor = group;
      else if (
        lead >= 0 &&
        (line.isBackground
          ? line.time - ends[lead] <= 1.8
          : line.groupId == null && line.time - lines[lead].time <= 0.035)
      )
        anchor = anchors[lead];
      if (!line.isBackground) lead = i;
      if (line.groupId != null) groups.set(line.groupId, anchor);
    }
    anchors.push(anchor);
    ends[i] = end;
    ends[anchor] = Math.max(ends[anchor], end);
    const grouped = anchor === i && (lines[i - 1]?.isBackground || lines[i + 1]?.isBackground);
    const collapsible = !!line.isInterlude || !!(line.isBackground && !grouped);
    ranks.push(rank);
    if (!collapsible) rank++;
    return {
      anchor,
      end,
      collapsible,
      reserve:
        line.isBackground && collapsible && i > 0 && !lines[i - 1].isBackground && anchors[i - 1] === anchor
          ? 12
          : 0,
    };
  });
  // Re-evaluate the active voices only at cue boundaries, including seeks.
  const boundaries: number[] = [];
  const cues = rows.map(({ anchor, collapsible }, i) => {
    const line = lines[i],
      end = ends[anchor];
    const release = end + (line.isInterlude ? 0 : line.isBackground ? 0.12 : 0.4);
    const reveal =
      collapsible && line.isBackground ? Math.min(lines[anchor].time - 0.22, line.time - 0.28) : line.time;
    boundaries.push(line.time, line.time - SCROLL_LEAD, end, release, reveal);
    return { end, release, reveal };
  });
  boundaries.sort((a, b) => a - b);
  function read(t: number, playing: boolean) {
    let latest = -1,
      focus = -1;
    const active: number[] = [],
      shown: number[] = [];
    for (let i = 0; i < lines.length; i++) {
      const { end, release, reveal } = cues[i];
      if (rows[i].collapsible && t >= reveal && t < release) shown.push(i);
      if (lines[i].time > t) continue;
      latest = i;
      if (t < release) active.push(i);
      if (t < end && focus < 0) focus = rows[i].anchor;
    }
    if (focus < 0 && latest >= 0) focus = rows[latest].anchor;
    if (playing && focus >= 0 && !lines[focus].isInterlude && t >= ends[focus]) {
      for (let i = latest + 1; i < lines.length; i++) {
        if (rows[i].anchor <= focus) continue;
        if (!lines[i].isInterlude && t >= lines[i].time - SCROLL_LEAD) focus = rows[i].anchor;
        break;
      }
    }
    return { active, focus, latest, shown };
  }
  let from = Infinity,
    until = -Infinity,
    wasPlaying = false,
    cached: ReturnType<typeof read>;
  function at(t: number, playing: boolean) {
    if (t >= from && t < until && playing === wasPlaying) return cached;
    let lo = 0,
      hi = boundaries.length;
    while (lo < hi) {
      const mid = (lo + hi) >>> 1;
      if (boundaries[mid] <= t) lo = mid + 1;
      else hi = mid;
    }
    from = boundaries[lo - 1] ?? -Infinity;
    until = boundaries[lo] ?? Infinity;
    wasPlaying = playing;
    return (cached = read(t, playing));
  }
  return { rows, at, distance: (i: number, focus: number) => ranks[rows[i].anchor] - (ranks[focus] ?? 0) };
}
export function timeline(lines: NativeLine[], t: number, playing: boolean) {
  return prepareTimeline(lines).at(t, playing);
}
