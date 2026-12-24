"use client";

import { useEffect, useRef, type CSSProperties } from "react";

/**
 * Soft, gently animated "Snow crimson · Sunrise" (BOKASHI) background.
 * Uses OKLab color interpolation, Gaussian LUT blending, low-grain paper texture,
 * and smooth off-thread-friendly upscaling at up to 12fps (pauses when offscreen or hidden).
 */

const STOPS = [
  "#DBEAF4", // MOONWASH BLUE
  "#E5EDF3", // MISTED SKY
  "#CADCE4", // MOONWASH BLUE
  "#354050", // DEEP HANADA
  "#392932", // ORCHID GREY
  "#7F1727", // SMOKED BENI
  "#8E0A1F", // SMOKED BENI
];

const PARAMS = {
  blend: 96,
  hand: 34,
  tooth: 4,
};

const LUT_SIZE = 1024;
const FRAME_MS = 1000 / 12;

function clamp01(v: number) {
  return Math.max(0, Math.min(1, v));
}

function fract(x: number) {
  return x - Math.floor(x);
}

function hash21(e: number, t: number) {
  let n = fract(e * 0.3183099) + 0.1;
  let a = fract(t * 0.3678794) + 0.1;
  const o = n * (n + 19.19) + a * (a + 19.19);
  n += o;
  a += o;
  return fract(n * a);
}

function valueNoise(e: number, t: number) {
  const n = Math.floor(e);
  const a = Math.floor(t);
  const o = e - n;
  const r = t - a;
  const s = hash21(n, a);
  const i = hash21(n + 1, a);
  const l = hash21(n, a + 1);
  const d = hash21(n + 1, a + 1);
  const c = o * o * (3 - 2 * o);
  const u = r * r * (3 - 2 * r);
  const p = s + (i - s) * c;
  const m = l + (d - l) * c;
  return p + (m - p) * u;
}

function hexToOklab(hex: string): [number, number, number] {
  const clean = hex.replace("#", "");
  const full =
    clean.length === 3
      ? clean
          .split("")
          .map((c) => c + c)
          .join("")
      : clean;
  const [r, g, b] = [0, 2, 4].map((i) => {
    const c = (parseInt(full.slice(i, i + 2), 16) || 0) / 255;
    return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  });
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

function oklabToSrgb(
  L: number,
  a: number,
  b: number,
): [number, number, number] {
  const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3);
  const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3);
  const s = Math.pow(L - 0.0894841775 * a - 1.291485548 * b, 3);
  const toByte = (v: number) => {
    const c = clamp01(v);
    return (
      255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1 / 2.4) - 0.055)
    );
  };
  return [
    toByte(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    toByte(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    toByte(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s),
  ];
}

function lerp3(
  a: [number, number, number],
  b: [number, number, number],
  t: number,
): [number, number, number] {
  return [
    a[0] + (b[0] - a[0]) * t,
    a[1] + (b[1] - a[1]) * t,
    a[2] + (b[2] - a[2]) * t,
  ];
}

function buildBokashiLut(stops: string[]) {
  const labs = stops.map(hexToOklab);
  const n = labs.length;
  const centers = labs.map((_, i) => (i + 0.5) / n);
  const blend = clamp01(PARAMS.blend / 100);
  const d = 9 * Math.pow(1 - blend, 1.6);

  const curve = (u: number) =>
    d < 0.05 ? u : 0.5 + (0.5 * Math.tanh(d * (u - 0.5))) / Math.tanh(d / 2);

  const raw: [number, number, number][] = [];
  for (let i = 0; i < LUT_SIZE; i++) {
    const y = (i + 0.5) / LUT_SIZE;
    if (y <= centers[0]) {
      raw.push(labs[0]);
      continue;
    }
    if (y >= centers[n - 1]) {
      raw.push(labs[n - 1]);
      continue;
    }
    let idx = 0;
    while (idx < n - 2 && y >= centers[idx + 1]) idx++;
    const t =
      (y - centers[idx]) / Math.max(1e-4, centers[idx + 1] - centers[idx]);
    raw.push(lerp3(labs[idx], labs[idx + 1], curve(t)));
  }

  const sigma = LUT_SIZE * 0.042 * blend;
  const radius = Math.ceil(sigma * 3);
  const kernel: number[] = [];
  let sum = 0;
  for (let k = -radius; k <= radius; k++) {
    const w = Math.exp(-(k * k) / (2 * sigma * sigma));
    kernel.push(w);
    sum += w;
  }

  const lut = new Uint8ClampedArray(LUT_SIZE * 3);
  const dark = new Float32Array(LUT_SIZE);
  for (let i = 0; i < LUT_SIZE; i++) {
    let L = 0;
    let a = 0;
    let b = 0;
    for (let k = -radius; k <= radius; k++) {
      const src = raw[Math.min(LUT_SIZE - 1, Math.max(0, i + k))];
      const w = kernel[k + radius] / sum;
      L += src[0] * w;
      a += src[1] * w;
      b += src[2] * w;
    }
    const [r, g, bl] = oklabToSrgb(L, a, b);
    lut[i * 3] = r;
    lut[i * 3 + 1] = g;
    lut[i * 3 + 2] = bl;
    dark[i] = 1 - clamp01(L);
  }
  return { lut, dark };
}

function renderBokashiFrame(
  offCtx: CanvasRenderingContext2D,
  img: ImageData,
  w: number,
  h: number,
  lut: Uint8ClampedArray,
  dark: Float32Array,
  phase: number,
) {
  const data = img.data;
  const hand = PARAMS.hand / 100;
  const tooth = PARAMS.tooth / 100;
  const drift = new Float32Array(w);
  for (let x = 0; x < w; x++) {
    drift[x] =
      (valueNoise(
        ((x + 0.5) / w) * 2.5 + 7 + phase * 0.45,
        0.3 + phase * 0.15,
      ) -
        0.5) *
      2 *
      hand *
      0.06;
  }

  const toIdx = (v: number) =>
    Math.min(LUT_SIZE - 1, Math.max(0, Math.round(v * LUT_SIZE - 0.5)));

  for (let y = 0; y < h; y++) {
    const sy = (y + 0.5) / h;
    for (let x = 0; x < w; x++) {
      const sx = (x + 0.5) / w;
      const sampleY =
        sy +
        drift[x] +
        (valueNoise(sx * 4 + 3 - phase * 0.35, sy * 5 + 11 + phase * 0.25) -
          0.5) *
          2 *
          hand *
          0.028;
      const idx = toIdx(sampleY);
      const base = idx * 3;
      let r = lut[base];
      let g = lut[base + 1];
      let b = lut[base + 2];
      if (tooth > 0) {
        const amp = tooth * (0.04 + 0.11 * dark[idx]) * 255;
        const grain = (hash21(x + 0.5, y + 0.5) - 0.5) * 2 * amp;
        r += grain;
        g += grain;
        b += grain;
      }
      const p = (y * w + x) * 4;
      data[p] = r;
      data[p + 1] = g;
      data[p + 2] = b;
      data[p + 3] = 255;
    }
  }
  offCtx.putImageData(img, 0, 0);
}

export function MeltGradientBackground({
  className,
  style,
}: {
  className?: string;
  style?: CSSProperties;
  speed?: number;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d", { alpha: false });
    if (!ctx) return;

    const motion = window.matchMedia("(prefers-reduced-motion: reduce)");
    const { lut, dark } = buildBokashiLut(STOPS);

    const off = document.createElement("canvas");
    const ow = 128;
    const oh = 90;
    off.width = ow;
    off.height = oh;
    const offCtx = off.getContext("2d", { alpha: false });
    if (!offCtx) return;
    const img = offCtx.createImageData(ow, oh);

    // Keep the display canvas compact so GPU bilinear upscaling softens it
    // without running a full-viewport CSS blur pass every frame.
    canvas.width = 192;
    canvas.height = 135;

    let visible = true;
    let frame = 0;
    let last = 0;
    let phase = 0;

    const paint = () => {
      renderBokashiFrame(offCtx, img, ow, oh, lut, dark, phase);
      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = "high";
      ctx.filter = "blur(4px)";
      ctx.drawImage(
        off,
        0,
        0,
        ow,
        oh,
        -8,
        -8,
        canvas.width + 16,
        canvas.height + 16,
      );
      ctx.filter = "none";
    };

    // Keep the same gradient while avoiding per-refresh callbacks at 60–120 Hz.
    let timer = 0;
    const lowPower =
      (navigator as Navigator & { connection?: { saveData?: boolean } })
        .connection?.saveData || navigator.hardwareConcurrency <= 4;
    const active = () => visible && !document.hidden && !motion.matches;
    const tick = (now: number) => {
      frame = 0;
      if (!active()) return;
      phase += Math.min(0.3, (now - last) / 1000) * 0.42;
      last = now;
      paint();
      const interval = canvas.closest(".zu")?.querySelector("dialog[open]")
        ? 500
        : lowPower
          ? 200
          : FRAME_MS;
      timer = window.setTimeout(() => {
        timer = 0;
        frame = requestAnimationFrame(tick);
      }, interval - 8);
    };
    const sync = () => {
      if (!active()) {
        clearTimeout(timer);
        cancelAnimationFrame(frame);
        frame = timer = 0;
      } else if (!frame && !timer) {
        last = performance.now();
        frame = requestAnimationFrame(tick);
      }
    };
    const onSeen = (entries: IntersectionObserverEntry[]) => {
      visible = entries[entries.length - 1]?.isIntersecting ?? true;
      sync();
    };

    paint();
    sync();
    const seen =
      typeof IntersectionObserver === "undefined"
        ? null
        : new IntersectionObserver(onSeen);
    seen?.observe(canvas);
    document.addEventListener("visibilitychange", sync);
    motion.addEventListener("change", sync);

    return () => {
      if (frame) cancelAnimationFrame(frame);
      clearTimeout(timer);
      seen?.disconnect();
      document.removeEventListener("visibilitychange", sync);
      motion.removeEventListener("change", sync);
    };
  }, []);

  return (
    <div
      className={className}
      aria-hidden="true"
      style={{
        position: "absolute",
        inset: 0,
        zIndex: -2,
        overflow: "hidden",
        background:
          "linear-gradient(180deg, #dbeaf4 0%, #e5edf3 14%, #cadce4 28%, #354050 48%, #392932 64%, #7f1727 82%, #8e0a1f 100%)",
        ...style,
      }}
    >
      <canvas
        ref={canvasRef}
        style={{
          position: "absolute",
          inset: 0,
          display: "block",
          width: "100%",
          height: "100%",
          transform: "scale(1.06)",
        }}
      />
    </div>
  );
}
