"use client";
import React from "react";
import { type MotionValue } from "framer-motion";
import { cn } from "@/lib/utils";
import { accentFor, clamp, dotFrame, LIFT, normalMotion, waveSample, WAVE_RELEASE } from "./nativeLyricsMotion";

const CSS = `
.ly-row { border-radius:18px; -webkit-tap-highlight-color:transparent; }
.ly-in { transition:opacity 280ms cubic-bezier(.215,.61,.355,1), transform 420ms cubic-bezier(.2,.75,.25,1); }
.ly-row[data-lyrics-active=true] .ly-in { transition-duration:280ms,340ms; }
.ly-fold { display:grid;grid-template-rows:1fr;transition:grid-template-rows 350ms ease,opacity 350ms ease,transform 350ms ease; }
.ly-fold > div { min-height:0;overflow:clip; }
.ly-fold[data-closed=true] { grid-template-rows:0fr;opacity:0;pointer-events:none;transform:translateY(-5px) scale(.975);transition-duration:320ms; }
.ly-fold[data-lyrics-interlude=true] { transition-duration:620ms;transition-timing-function:cubic-bezier(.18,.85,.28,1); }
.ly-fold[data-lyrics-interlude=true][data-closed=true] { transition-duration:520ms;transform:none; }
.ly-row:not(.ly-nohover):active .ly-press { background:rgba(255,255,255,.14);transform:scale(.975);transition-duration:120ms,90ms; }
.ly-press { border-radius:18px;transition:transform 360ms cubic-bezier(.2,.75,.25,1),background 320ms ease; }
.ly-word { position:relative;display:inline-block;max-width:100%;overflow-wrap:anywhere;transform-origin:center bottom; }
.ly-base { color:rgba(255,255,255,.20); }
.ly-row[data-lyrics-active=true] .ly-base { color:rgba(255,255,255,.26); }
.ly-static-past .ly-base { color:#ffffff; }
.ly-static-past.ly-backing .ly-base { color:rgba(255,255,255,.92); }
@media(prefers-reduced-motion:no-preference){.ly-static-past:not(.ly-backing) .ly-word{transform:translateY(-2.2px)}}
.ly-fill { position:absolute;inset:0;pointer-events:none;color:#ffffff;opacity:0;user-select:none; }
.ly-row[data-lyrics-active=true] .ly-fill { color:#ffffff;text-shadow:0 0 1px #ffffff,0 0 6px rgba(255,255,255,.88),0 0 18px rgba(255,255,255,.58);filter:brightness(1.25) contrast(1.08); }
.ly-wave { position:absolute;left:-7px;top:-7px;width:calc(100% + 14px);height:calc(100% + 14px);pointer-events:none;visibility:hidden; }
.ly-dot { position:absolute;top:calc(50% - 5.46px);width:10.92px;height:10.92px;border-radius:50%;background:#fff;box-shadow:0 0 12px rgba(255,255,255,.75);opacity:0; }
.ly-backing .ly-base { color:rgba(255,255,255,.28); }
.ly-backing .ly-fill { color:#ffffff; }
.ly-row[data-lyrics-active=true].ly-backing .ly-fill { text-shadow:0 0 1px #ffffff,0 0 6px rgba(255,255,255,.7),0 0 14px rgba(255,255,255,.45);filter:brightness(1.18); }
@media(prefers-reduced-motion:reduce){.ly-in,.ly-press,.ly-fold{transition:none!important}.ly-row:not(.ly-nohover):active .ly-press{transform:none}}
`;
export function LyricsStyles() {
  return <style>{CSS}</style>;
}
export function lyricRuns(text: string) {
  return text.split(/([\u0900-\u0DFF\u200C\u200D]+|[\u0590-\u08FF]+|[\u0E00-\u0FFF]+)/u).map((run, i) =>
    !run ? null : /[\u0900-\u0DFF]/u.test(run) ? (
      <span key={i} className="lyric-indic-run">
        {run}
      </span>
    ) : /[\u0590-\u08FF\u0E00-\u0FFF]/u.test(run) ? (
      <span key={i} className="lyric-complex-run">
        {run}
      </span>
    ) : (
      run
    ),
  );
}
type Word = { word: string; time: number; endTime?: number; accent?: number; newLine?: boolean };
type Token = { text: string; s: number; e: number; accent: number; space: string };
function stripTagsAndBrackets(raw: string): string {
  let prev: string;
  let next = raw;
  do {
    prev = next;
    next = next.replace(/<[^>]*>/g, "");
  } while (next !== prev);
  return next.replace(/[<>()[\]{}]/g, "");
}

function tokensFor(text: string, words: Word[] | undefined, start: number, end: number): Token[] {
  // Map provider syllables into the original phrase, retaining punctuation and whitespace.
  const result: Token[] = [];
  let cursor = 0;
  const lower = text.toLowerCase(),
    sep = /^[\s.,!?;:…'’"“”()[\]{}–—-]*$/;
  if (words?.length) {
    for (let i = 0; i < (words?.length ?? 0); i++) {
      const w = words![i],
        token = stripTagsAndBrackets(w.word ?? "").trim(),
        a = lower.indexOf(token.toLowerCase(), cursor);
      if (
        !token ||
        a < 0 ||
        !sep.test(text.slice(cursor, a)) ||
        !Number.isFinite(w.time) ||
        Math.abs(words![0].time - start) > 3
      ) {
        result.length = 0;
        break;
      }
      let b = a + token.length;
      while (b < text.length && /[.,!?;:…'’"“”–—]/.test(text[b])) b++;
      const prefix = text.slice(cursor, a);
      const nextTime = words![i + 1]?.time;
      const rawEnd = Number.isFinite(w.endTime) ? w.endTime! : (nextTime ?? end);
      const e = Math.max(w.time + (rawEnd <= w.time ? 0.16 : 0.085), rawEnd);
      result.push({
        text: (i === 0 ? prefix : "") + text.slice(a, b),
        s: w.time,
        e,
        accent: accentFor(token, rawEnd - w.time, i === words!.length - 1, w.accent),
        space: i === 0 ? "" : w.newLine ? "\n" : prefix,
      });
      cursor = b;
    }
  }
  if (result.length && sep.test(text.slice(cursor))) {
    result[result.length - 1].text += text.slice(cursor);
    return result;
  }
  const ts = text.match(/\S+/g) ?? [],
    weights = ts.map((w, i) => Math.max(1, Array.from(w).length) * (i === ts.length - 1 ? 1.32 : 1)),
    total = weights.reduce((a, b) => a + b, 0) || 1;
  let n = 0;
  return ts.map((w, i) => {
    const s = start + ((end - start) * n) / total;
    n += weights[i];
    return { text: w, s, e: start + ((end - start) * n) / total, accent: 0, space: i ? " " : "" };
  });
}
// Rasterize a complete Latin word once, then draw adjacent strips from the same texture.
// Complex scripts retain shaped DOM text instead of splitting grapheme clusters.
type Texture = { ink: HTMLCanvasElement; w: number; h: number; dpr: number };
function bake(base: HTMLSpanElement, word: string): Texture | null {
  const w = base.parentElement?.offsetWidth || base.offsetWidth,
    h = base.parentElement?.offsetHeight || base.offsetHeight;
  if (!w || !h || w > 700 || h > 160) return null;
  const dpr = Math.min(2, window.devicePixelRatio || 1),
    ink = document.createElement("canvas");
  ink.width = Math.ceil((w + 14) * dpr);
  ink.height = Math.ceil((h + 14) * dpr);
  const ctx = ink.getContext("2d");
  if (!ctx) return null;
  const css = getComputedStyle(base);
  ctx.scale(dpr, dpr);
  ctx.font = `${css.fontWeight} ${css.fontSize} ${css.fontFamily}`;
  ctx.fillStyle = "#fff";
  ctx.textBaseline = "alphabetic";
  const m = ctx.measureText(word);
  const ascent = m.fontBoundingBoxAscent ?? parseFloat(css.fontSize) * 0.8,
    descent = m.fontBoundingBoxDescent ?? parseFloat(css.fontSize) * 0.2;
  ctx.translate(7, 7 + (h - ascent - descent) / 2 + ascent);
  ctx.scale(w / Math.max(1, m.width), 1);
  ctx.fillText(word, 0, 0);
  return { ink, w, h, dpr };
}
function drawWave(
  canvas: HTMLCanvasElement,
  texture: Texture,
  p: number,
  age: number,
  span: number,
  accent: number,
) {
  const { ink, w, h, dpr } = texture;
  if (canvas.width !== ink.width || canvas.height !== ink.height) {
    canvas.width = ink.width;
    canvas.height = ink.height;
  }
  const ctx = canvas.getContext("2d");
  if (!ctx) return false;
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, w + 14, h + 14);
  const strips = Math.round(clamp(Math.ceil((w + 14) / 2.8), 18, 48));
  for (let i = 0; i < strips; i++) {
    const x = ((w + 14) * i) / strips,
      width = (w + 14) / strips,
      u = clamp((x + width / 2 - 7) / w),
      s = waveSample(u, p, age, span, accent, w);
    const top = 7 + h - (7 + h) * s.scale + s.lift;
    ctx.globalAlpha = s.alpha;
    ctx.drawImage(ink, x * dpr, 0, width * dpr, ink.height, x, top, width + 0.15, (h + 14) * s.scale);
    if (s.glow > 0.002) {
      ctx.globalAlpha = Math.min(1, s.glow * 1.85);
      ctx.shadowColor = "#ffffff";
      ctx.shadowBlur = 9 * dpr;
      ctx.drawImage(ink, x * dpr, 0, width * dpr, ink.height, x, top, width + 0.15, (h + 14) * s.scale);
      ctx.shadowBlur = 0;
    }
  }
  ctx.globalAlpha = 1;
  return true;
}
export interface LiquidLyricsLineProps {
  text: string;
  isCurrent: boolean;
  isPast: boolean;
  dist: number;
  closed?: boolean;
  reserve?: number;
  followedByBacking?: boolean;
  smoothTimeValue: MotionValue<number>;
  lineStartTime: number;
  lineEndTime: number;
  words?: Word[];
  isFullscreen?: boolean;
  isMobile?: boolean;
  isSidebar?: boolean;
  lineIndex?: number;
  isInterlude?: boolean;
  isUnsynced?: boolean;
  isUserScrolling?: boolean;
  inWindow?: boolean;
  reduced: boolean;
  isBacking?: boolean;
  isWarm?: boolean;
  alignment?: string;
  translation?: string;
  rowRef?: (el: HTMLDivElement | null) => void;
  onClick?: (e: React.MouseEvent) => void;
}
export const LiquidLyricsLine = React.memo(function LiquidLyricsLine(p: LiquidLyricsLineProps) {
  const {
    text,
    isCurrent,
    isPast,
    dist,
    smoothTimeValue,
    lineStartTime,
    lineEndTime,
    words,
    isFullscreen,
    isMobile,
    isSidebar,
    isInterlude,
    isUnsynced,
    isUserScrolling,
    inWindow,
    rowRef,
    onClick,
    isWarm,
    translation,
  } = p;
  const backing = !!p.isBacking || /^\s*[(\[].*[)\]]\s*$/.test(text),
    interlude = !!isInterlude || text === "• • •";
  const cleaned = React.useMemo(
    () =>
      stripTagsAndBrackets(text)
        .replace(/\s+/g, " ")
        .trim(),
    [text],
  );
  const tokens = React.useMemo(
    () => tokensFor(cleaned, words, lineStartTime, Math.max(lineStartTime + 0.05, lineEndTime)),
    [cleaned, words, lineStartTime, lineEndTime],
  );
  const refs = React.useRef<
    {
      wrap: HTMLSpanElement | null;
      base: HTMLSpanElement | null;
      fill: HTMLSpanElement | null;
      canvas: HTMLCanvasElement | null;
    }[]
  >([]);
  const dots = React.useRef<(HTMLSpanElement | null)[]>([]);
  const textures = React.useRef(new Map<number, Texture>());
  const reduced = p.reduced;
  React.useLayoutEffect(() => {
    textures.current.clear();
  }, [tokens, isMobile, isSidebar, isFullscreen]);
  React.useLayoutEffect(() => {
    if (inWindow === false) {
      textures.current.clear();
      for (const ref of refs.current) {
        if (ref?.wrap) ref.wrap.style.removeProperty("transform");
        if (ref?.base) ref.base.style.removeProperty("visibility");
      }
      return;
    }
    const live = isCurrent || isWarm;
    const widths = live ? refs.current.map((r) => r?.wrap?.offsetWidth || 1) : [];
    const phases: number[] = [];
    const updateWidths = () => {
      textures.current.clear();
      refs.current.forEach((r, i) => {
        widths[i] = r?.wrap?.offsetWidth || 1;
      });
      phases.length = 0;
      draw(smoothTimeValue.get());
    };
    const draw = (t: number) => {
      if (interlude) {
        dots.current.forEach((el, i) => {
          if (!el) return;
          const d = dotFrame(t, lineStartTime, lineEndTime, i, reduced);
          el.style.opacity = String(d.alpha);
          el.style.transform = `translate3d(${d.x}px,${d.y}px,0) scale(${d.scale})`;
          el.style.boxShadow = d.glow > 0.01 ? `0 0 7px rgba(255,255,255,${d.glow})` : "none";
        });
        return;
      }
      for (let i = 0; i < tokens.length; i++) {
        const tok = tokens[i],
          r = refs.current[i];
        if (!r?.wrap || !r.base || !r.fill) continue;

        const age = t - tok.s,
          span = Math.max(0.001, tok.e - tok.s),
          q = isUnsynced || isPast ? 1 : clamp(age / span),
          wave =
            !reduced && !backing && tok.accent >= 0.18 && age >= 0 && age < span + WAVE_RELEASE && !!r.canvas;
        // Only touch a word while its bend, fill or held note is changing.
        const phase = age < -0.11 ? -1 : age >= Math.max(0.285, span + (wave ? WAVE_RELEASE : 0)) ? 1 : 0;
        if (phase && phases[i] === phase) continue;
        phases[i] = phase;
        let rendered = false;
        if (wave && r.canvas) {
          let texture = textures.current.get(i);
          if (!texture) {
            texture = bake(r.base, tok.text) ?? undefined;
            if (texture) textures.current.set(i, texture);
          }
          if (texture) rendered = drawWave(r.canvas, texture, q, age, span, tok.accent);
        }
        if (r.canvas) r.canvas.style.visibility = rendered ? "visible" : "hidden";
        r.base.style.visibility = rendered ? "hidden" : "visible";
        if (rendered) {
          r.fill.style.opacity = "0";
          r.wrap.style.transform = "none";
          continue;
        }
        const m = normalMotion(isPast ? 999 : tok.accent >= 0.18 && r.canvas && age < 0 ? -1 : age),
          lead = reduced || backing || isUnsynced ? 0 : m.leading * LIFT,
          trail = reduced || backing || isUnsynced ? 0 : m.trailing * LIFT;
        const rtl = /^[\u0590-\u08ff]/u.test(tok.text),
          shear = Math.atan2((lead - trail) * (rtl ? -1 : 1), Math.max(1, widths[i] || tok.text.length * 12));
        r.wrap.style.transform =
          lead || trail ? `translate3d(0,${-(lead + trail) / 2}px,0) skewY(${shear}rad)` : "none";
        r.fill.style.opacity = q > 0 ? "1" : "0";
        const feather = clamp((widths[i] || 12) * 0.26, 3, 24);
        const frontStart = (q - 1) * feather,
          frontEnd = q * feather;
        const mask =
          q <= 0 || q >= 1
            ? "none"
            : `linear-gradient(${rtl ? "to left" : "to right"},#000 calc(${q * 100}% - ${-frontStart}px),transparent calc(${q * 100}% + ${frontEnd}px))`;
        r.fill.style.maskImage = mask;
        r.fill.style.webkitMaskImage = mask;
      }
    };
    if (!isCurrent && !isWarm) textures.current.clear();
    draw(isCurrent || isWarm ? smoothTimeValue.get() : isPast ? lineEndTime + 1 : lineStartTime - 2);
    if (live) {
      const off = smoothTimeValue.on("change", draw);
      window.addEventListener("resize", updateWidths);
      return () => {
        off();
        window.removeEventListener("resize", updateWidths);
      };
    }
  }, [
    tokens,
    isCurrent,
    isWarm,
    isPast,
    isUnsynced,
    inWindow,
    interlude,
    backing,
    reduced,
    lineStartTime,
    lineEndTime,
    smoothTimeValue,
  ]);
  const center =
      p.alignment === "center" ||
      (!backing &&
        /^(?:yeah|oh yeah|yeah yeah|ooh|ooh yeah|woah|whoa|hey|hey hey|la la|la la la|na na|na na na|oh oh|oh oh oh|woo|ay|yo)[!?,.]*$/i.test(
          cleaned,
        )),
    right = !center && (backing || p.alignment === "right");
  const dStep = Math.min(5, Math.max(0, dist - 1));
  const opacity =
    isCurrent || isUnsynced
      ? 1
      : isUserScrolling
        ? isPast
          ? 0.62
          : 0.9
        : isPast
          ? (isSidebar ? 0.55 : 0.24)
          : isSidebar
            ? (backing ? 0.9 : 1) * [0.88, 0.80, 0.72, 0.65, 0.58, 0.52][dStep]
            : (backing ? 0.85 : 1) * [0.56, 0.46, 0.38, 0.32, 0.27, 0.23][dStep];
  const blurPx =
    isSidebar || isCurrent || isUnsynced || isUserScrolling || reduced
      ? 0
      : isPast
        ? 1.2
        : [0.7, 1.3, 1.9, 2.5, 3.0, 3.5][dStep];
  const fontSize = backing
    ? (isSidebar ? 17 : 18)
    : isFullscreen
      ? (isMobile ? 32 : "clamp(30px, 2.1vw, 40px)")
      : isSidebar
        ? 23
        : 26;
  const fold = interlude || backing;
  return (
    <div
      ref={rowRef}
      data-closed={!!p.closed}
      aria-hidden={p.closed || undefined}
      data-lyrics-line="true"
      data-lyrics-active={isCurrent}
      data-lyrics-interlude={interlude}
      style={{ fontSize, padding: isSidebar ? "0 4px" : "0 12px", minHeight: p.reserve }}
      onClick={onClick}
      className={cn(
        "ly-row relative w-full",
        fold && "ly-fold",
        isPast && inWindow === false && "ly-static-past",
        interlude || isUnsynced ? "ly-nohover cursor-default" : "cursor-pointer",
        backing && "ly-backing",
      )}
    >
      <div>
        <div
          className="ly-press"
          style={{
            padding: interlude
              ? "18px 16px"
              : backing
                ? "0 16px 12px"
                : p.followedByBacking
                  ? "5px 16px 8px"
                  : translation
                    ? "5px 16px 28px"
                    : "5px 16px 24px",
          }}
        >
          <div
            className="ly-in"
            style={{
              fontFamily:
                '"SF Pro", var(--font-display), "Tamil Sangam MN", "Noto Sans Tamil", Catamaran, sans-serif',
              fontWeight: backing ? 700 : 800,
              fontVariationSettings: backing ? undefined : '"wght" 780',
              lineHeight: 1.2,
              letterSpacing: "-.55px",
              opacity,
              filter: blurPx > 0 ? `blur(${blurPx}px)` : undefined,
              transition: isCurrent ? "opacity 180ms ease" : "opacity 280ms ease, filter 280ms ease",
              transformOrigin: center ? "center" : right ? "right center" : "left center",
              textAlign: center ? "center" : right ? "right" : "left",
              unicodeBidi: "plaintext",
            }}
          >
            {interlude ? (
              <div style={{ position: "relative", width: 74, height: 16, marginInline: "auto" }}>
                {[0, 1, 2].map((i) => (
                  <span
                    key={i}
                    ref={(el) => {
                      dots.current[i] = el;
                    }}
                    className="ly-dot"
                    style={{ left: 37 + (i - 1) * 17.36 - 5.46 }}
                  />
                ))}
              </div>
            ) : (
              <div>
                {tokens.map((tok, i) => (
                  <React.Fragment key={i}>
                    {tok.space === "\n" ? <br /> : tok.space}
                    <span
                      dir="auto"
                      className="ly-word"
                      ref={(el) => {
                        (refs.current[i] ??= { wrap: null, base: null, fill: null, canvas: null }).wrap = el;
                      }}
                    >
                      <span
                        className="ly-base"
                        ref={(el) => {
                          (refs.current[i] ??= { wrap: null, base: null, fill: null, canvas: null }).base = el;
                        }}
                      >
                        {lyricRuns(tok.text)}
                      </span>
                      {inWindow !== false && (
                        <>
                          <span
                            aria-hidden="true"
                            className="ly-fill"
                            ref={(el) => {
                              (refs.current[i] ??= { wrap: null, base: null, fill: null, canvas: null }).fill =
                                el;
                            }}
                          >
                            {lyricRuns(tok.text)}
                          </span>
                          {tok.accent >= 0.18 && /^[A-Za-z0-9’'\-]+[,.!?]?$/.test(tok.text) && (
                            <canvas
                              aria-hidden="true"
                              className="ly-wave"
                              ref={(el) => {
                                (refs.current[i] ??= {
                                  wrap: null,
                                  base: null,
                                  fill: null,
                                  canvas: null,
                                }).canvas = el;
                              }}
                            />
                          )}
                        </>
                      )}
                    </span>
                  </React.Fragment>
                ))}
              </div>
            )}
            {translation && (
              <div
                style={{
                  fontSize: 15,
                  fontWeight: 500,
                  letterSpacing: ".15px",
                  marginTop: 4,
                  color: isCurrent ? "#ffffffc2" : "#ffffff7a",
                }}
              >
                {translation}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
});
