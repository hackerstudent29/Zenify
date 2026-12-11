"use client";

import React, { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import {
  motion,
  AnimatePresence,
  MotionConfig,
  useScroll,
  useSpring,
  useTransform,
  useMotionValue,
  useMotionTemplate,
  useMotionValueEvent,
} from "framer-motion";
import {
  Download, Smartphone, Search, X, ChevronLeft,
  ChevronRight, Calendar, ArrowRight, CheckCircle2, Wrench, MousePointer2,
} from "lucide-react";
import { ZenifyLogo } from "@/components/shared/ZenifyLogo";
import discoveryMetadata from "@/lib/discoveryMetadata.json";
import { SEO } from "@/components/shared/SEO";
import {
  APP_SCREENSHOTS,
  APP_UPDATE_POSTS,
  type AppScreenshot,
  type ScreenshotCategory,
} from "@/data/androidUpdates";

const D = "[font-family:'Bricolage_Grotesque',sans-serif]";
const CATEGORIES: ScreenshotCategory[] = ["All", "Player & Lyrics", "Video & Landscape", "Sound Atlas & FX", "Room Together"];

/* Story chapters shown in the pinned scrollytelling section */
const CHAPTERS: { cat: ScreenshotCategory; title: string; text: string }[] = [
  { cat: "Player & Lyrics", title: "Every word, right on beat.", text: "Synced lyrics in 50+ languages, a Now Playing screen that breathes with the album art, and 320kbps audio from the Clean CDN." },
  { cat: "Video & Landscape", title: "Turn the phone, get a theater.", text: "Rotate into a 16:9 player with 4K video, gesture controls and the same queue you were already listening to." },
  { cat: "Sound Atlas & FX", title: "Shape the sound, then explore it.", text: "Sound Atlas maps your library by mood. Studio effects let you tune bass, space and clarity without leaving the player." },
  { cat: "Room Together", title: "Same song, same second.", text: "Start a room, share the code, and everyone hears the same track in sync. No account needed to join." },
];

const BTN_BASE = "h-11 px-6 rounded-full text-sm font-semibold transition-all active:scale-95 inline-flex items-center justify-center gap-2 cursor-pointer focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rose-400";
const PRIMARY = `${BTN_BASE} bg-rose-500 hover:bg-rose-400 text-white shadow-[0_0_40px_-8px_rgba(244,63,94,0.9)]`;
const GHOST = `${BTN_BASE} bg-white/[0.05] hover:bg-white/[0.1] border border-white/12 text-zinc-100`;

/* ── Vertical marquee column used behind the hero ── */
function MarqueeColumn({ shots, reverse, duration }: { shots: AppScreenshot[]; reverse?: boolean; duration: number }) {
  const list = [...shots, ...shots];
  return (
    <div className="w-40 sm:w-52 shrink-0 overflow-hidden">
      <motion.div
        className="flex flex-col gap-4"
        animate={{ y: reverse ? ["-50%", "0%"] : ["0%", "-50%"] }}
        transition={{ duration, ease: "linear", repeat: Infinity }}
      >
        {list.map((s, i) => (
          <img key={`${s.id}-${i}`} src={s.src} alt="" aria-hidden loading="lazy" className="w-full h-auto rounded-2xl border border-white/10" />
        ))}
      </motion.div>
    </div>
  );
}

/* ── Interactive Scrollytelling Chapter Stage ── */
function Story({ onOpen }: { onOpen: (id: string) => void }) {
  const ref = useRef<HTMLDivElement>(null);
  const { scrollYProgress } = useScroll({ target: ref, offset: ["start start", "end end"] });
  const [chapter, setChapter] = useState(0);
  const [frame, setFrame] = useState(0);

  const shotsByChapter = useMemo(
    () => CHAPTERS.map((c) => {
      const list = APP_SCREENSHOTS.filter((s) => s.category === c.cat);
      return list.length ? list : APP_SCREENSHOTS.slice(0, 1);
    }),
    []
  );

  useMotionValueEvent(scrollYProgress, "change", (v) => {
    const n = CHAPTERS.length;
    const p = Math.min(0.999, Math.max(0, v)) * n;
    const ch = Math.floor(p);
    setChapter(ch);
    setFrame(Math.floor((p - ch) * shotsByChapter[ch].length));
  });

  const phoneY = useTransform(scrollYProgress, [0, 1], [18, -18]);
  const phoneScale = useTransform(scrollYProgress, [0, 0.5, 1], [0.96, 1.02, 0.98]);
  const shot = shotsByChapter[chapter][frame] ?? shotsByChapter[chapter][0];
  const chapterGlows = [
    "rgba(244,63,94,0.30)",
    "rgba(168,85,247,0.26)",
    "rgba(249,115,22,0.24)",
    "rgba(56,189,248,0.24)",
  ];

  return (
    <section ref={ref} id="story" className="relative" style={{ height: `${CHAPTERS.length * 105}vh` }}>
      <div className="sticky top-0 h-screen flex items-center overflow-hidden">
        <motion.div
          aria-hidden
          animate={{
            background: `radial-gradient(640px circle at 70% 50%, ${chapterGlows[chapter]}, transparent 70%)`,
          }}
          transition={{ duration: 0.7 }}
          className="absolute inset-0 pointer-events-none"
        />

        <div className="relative mx-auto max-w-6xl w-full px-5 grid lg:grid-cols-12 gap-10 items-center">
          <div className="lg:col-span-6 space-y-6">
            <div className="flex items-center gap-3">
              <span className="text-xs font-bold uppercase tracking-[0.22em] text-rose-400">
                Chapter 0{chapter + 1} / 0{CHAPTERS.length}
              </span>
              <div className="flex items-end gap-0.5 h-3.5" aria-hidden>
                {[0.5, 1, 0.7, 0.9, 0.6].map((h, idx) => (
                  <motion.span
                    key={idx}
                    className="w-0.5 rounded-full bg-rose-500"
                    animate={{ height: [`${h * 6}px`, `${h * 14}px`, `${h * 6}px`] }}
                    transition={{ duration: 0.9 + idx * 0.15, repeat: Infinity, ease: "easeInOut" }}
                  />
                ))}
              </div>
            </div>

            <div className="min-h-[210px] sm:min-h-[230px]">
              <AnimatePresence mode="wait">
                <motion.div
                  key={chapter}
                  initial={{ opacity: 0, y: 24, filter: "blur(6px)" }}
                  animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                  exit={{ opacity: 0, y: -20, filter: "blur(6px)" }}
                  transition={{ duration: 0.4, ease: [0.22, 1, 0.36, 1] }}
                >
                  <p className="text-xs font-semibold uppercase tracking-widest text-zinc-400">
                    {CHAPTERS[chapter].cat}
                  </p>
                  <h2 className={`${D} mt-2.5 text-4xl sm:text-5xl lg:text-6xl font-extrabold tracking-tight leading-[1.02] text-white`}>
                    {CHAPTERS[chapter].title}
                  </h2>
                  <p className="mt-4 max-w-md text-sm sm:text-base text-zinc-400 leading-relaxed">
                    {CHAPTERS[chapter].text}
                  </p>
                </motion.div>
              </AnimatePresence>
            </div>

            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2 pt-2">
              {CHAPTERS.map((c, i) => {
                const active = i === chapter;
                return (
                  <button
                    key={c.cat}
                    type="button"
                    onClick={() => {
                      setChapter(i);
                      setFrame(0);
                    }}
                    className={`text-left rounded-xl px-3 py-2.5 border transition-all cursor-pointer ${
                      active
                        ? "bg-rose-500/15 border-rose-500/50 text-white"
                        : "bg-white/[0.03] border-white/10 text-zinc-500 hover:text-zinc-200 hover:bg-white/[0.06]"
                    }`}
                  >
                    <span className="block text-[10px] font-bold uppercase tracking-widest text-rose-400">
                      0{i + 1}
                    </span>
                    <span className="block mt-0.5 text-xs font-semibold truncate">{c.cat}</span>
                  </button>
                );
              })}
            </div>
          </div>

          <div className="lg:col-span-6 flex justify-center">
            <motion.button
              type="button"
              onClick={() => onOpen(shot.id)}
              style={{ y: phoneY, scale: phoneScale }}
              whileHover={{ scale: 1.03 }}
              transition={{ type: "spring", stiffness: 120, damping: 18 }}
              className="group relative cursor-pointer focus:outline-none"
            >
              <div className="relative rounded-[2.2rem] border border-white/15 bg-zinc-950/90 p-2.5 shadow-[0_40px_120px_-30px_rgba(244,63,94,0.45)]">
                <AnimatePresence mode="wait">
                  <motion.img
                    key={shot.id}
                    src={shot.src}
                    alt={shot.title}
                    initial={{ opacity: 0, scale: 0.96 }}
                    animate={{ opacity: 1, scale: 1 }}
                    exit={{ opacity: 0, scale: 0.96 }}
                    transition={{ duration: 0.35 }}
                    className="max-h-[60vh] w-auto h-auto rounded-[1.7rem] block"
                  />
                </AnimatePresence>
                <div className="mt-2.5 flex items-center justify-between gap-3 px-2 pb-1 text-left">
                  <div className="min-w-0">
                    <p className="text-xs font-semibold text-white truncate group-hover:text-rose-400 transition-colors">
                      {shot.title}
                    </p>
                    <p className="text-[11px] text-zinc-500 truncate">{shot.category}</p>
                  </div>
                  <span className="shrink-0 rounded-full bg-white/10 px-2.5 py-1 text-[10px] font-semibold text-zinc-200">
                    Expand
                  </span>
                </div>
              </div>
            </motion.button>
          </div>
        </div>
      </div>
    </section>
  );
}

/* ── 3-Lane Parallax Uncropped Screenshot Stage ── */
function Gallery({ onOpen }: { onOpen: (id: string) => void }) {
  const ref = useRef<HTMLDivElement>(null);
  const [cat, setCat] = useState<ScreenshotCategory>("All");
  const shots = useMemo(() => (cat === "All" ? APP_SCREENSHOTS : APP_SCREENSHOTS.filter((s) => s.category === cat)), [cat]);

  const { scrollYProgress } = useScroll({ target: ref, offset: ["start end", "end start"] });
  const leftY = useTransform(scrollYProgress, [0, 1], [40, -40]);
  const midY = useTransform(scrollYProgress, [0, 1], [-25, 25]);
  const rightY = useTransform(scrollYProgress, [0, 1], [55, -55]);

  const landscapeShots = useMemo(() => shots.filter((s) => s.landscape), [shots]);
  const portraitShots = useMemo(() => shots.filter((s) => !s.landscape), [shots]);

  const lanes = useMemo(() => {
    const l: AppScreenshot[][] = [[], [], []];
    portraitShots.forEach((s, i) => l[i % 3].push(s));
    return l;
  }, [portraitShots]);

  const laneMotion = [leftY, midY, rightY];

  return (
    <section ref={ref} id="screenshots" className="relative mx-auto max-w-6xl px-5 py-24 scroll-mt-16">
      <div className="flex flex-col md:flex-row md:items-end justify-between gap-6 mb-12">
        <div>
          <p className="text-xs font-bold uppercase tracking-[0.22em] text-rose-400">Visual Tour</p>
          <h2 className={`${D} mt-2 text-4xl sm:text-5xl font-extrabold tracking-tight text-white`}>
            Every screen, uncropped
          </h2>
        </div>

        <div className="flex flex-wrap gap-2">
          {CATEGORIES.map((c) => {
            const active = cat === c;
            return (
              <button
                key={c}
                type="button"
                onClick={() => setCat(c)}
                className="relative h-9 px-4 rounded-full text-xs font-semibold cursor-pointer transition-colors"
              >
                {active && (
                  <motion.span
                    layoutId="gallery-cat-pill"
                    transition={{ type: "spring", stiffness: 360, damping: 28 }}
                    className="absolute inset-0 rounded-full bg-rose-500"
                  />
                )}
                <span className={`relative z-10 ${active ? "text-white" : "text-zinc-400 hover:text-white"}`}>
                  {c}
                </span>
              </button>
            );
          })}
        </div>
      </div>

      {landscapeShots.length > 0 && (
        <div className="space-y-6 mb-10">
          {landscapeShots.map((s) => (
            <motion.button
              key={s.id}
              type="button"
              onClick={() => onOpen(s.id)}
              initial={{ opacity: 0, y: 24 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-60px" }}
              whileHover={{ y: -4 }}
              transition={{ duration: 0.45 }}
              className="group block w-full text-left rounded-2xl border border-white/10 bg-white/[0.02] p-3 hover:border-rose-500/50 transition-colors cursor-pointer"
            >
              <div className="relative overflow-hidden rounded-xl bg-zinc-950">
                <img src={s.src} alt={s.title} loading="lazy" className="w-full h-auto block" />
                <span className="absolute top-3 left-3 rounded-full bg-black/75 backdrop-blur px-3 py-1 text-[11px] font-semibold text-zinc-200 border border-white/10">
                  {s.category}
                </span>
              </div>
              <p className="mt-3 text-base font-bold text-white group-hover:text-rose-400 transition-colors">
                {s.title}
              </p>
              <p className="mt-1 text-xs text-zinc-400 leading-relaxed">{s.caption}</p>
            </motion.button>
          ))}
        </div>
      )}

      <div className="grid grid-cols-1 md:grid-cols-3 gap-6 items-start">
        {lanes.map((lane, laneIdx) => (
          <motion.div
            key={laneIdx}
            style={{ y: laneMotion[laneIdx] }}
            className={`space-y-6 ${laneIdx === 1 ? "md:mt-10" : ""}`}
          >
            {lane.map((s) => (
              <motion.button
                key={s.id}
                type="button"
                onClick={() => onOpen(s.id)}
                initial={{ opacity: 0, y: 24 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true, margin: "-60px" }}
                whileHover={{ y: -6 }}
                transition={{ duration: 0.45 }}
                className="group block w-full text-left rounded-2xl border border-white/10 bg-white/[0.02] p-3 hover:border-rose-500/50 transition-colors cursor-pointer"
              >
                <div className="relative overflow-hidden rounded-xl bg-zinc-950">
                  <img src={s.src} alt={s.title} loading="lazy" className="w-full h-auto block" />
                  <span className="absolute top-2.5 left-2.5 rounded-full bg-black/75 backdrop-blur px-2.5 py-0.5 text-[10px] font-semibold text-zinc-200 border border-white/10">
                    {s.category}
                  </span>
                </div>
                <p className="mt-3 text-sm font-bold text-white group-hover:text-rose-400 transition-colors">
                  {s.title}
                </p>
                <p className="mt-1 text-xs text-zinc-500 leading-relaxed">{s.caption}</p>
              </motion.button>
            ))}
          </motion.div>
        ))}
      </div>
    </section>
  );
}

export default function AndroidUpdatesPage() {
  const [query, setQuery] = useState("");
  const [selectedPostId, setSelectedPostId] = useState<string>(APP_UPDATE_POSTS[0].id);
  const [releaseTab, setReleaseTab] = useState<"new" | "fixes">("new");
  const [lightboxIndex, setLightboxIndex] = useState<number | null>(null);
  const latest = APP_UPDATE_POSTS[0];

  const heroRef = useRef<HTMLElement>(null);
  const mx = useMotionValue(50);
  const my = useMotionValue(40);
  const spot = useMotionTemplate`radial-gradient(500px circle at ${mx}% ${my}%, rgba(244,63,94,0.22), transparent 65%)`;

  const { scrollYProgress: page } = useScroll();
  const bar = useSpring(page, { stiffness: 140, damping: 28 });
  const { scrollYProgress: heroP } = useScroll({ target: heroRef, offset: ["start start", "end start"] });
  const heroY = useTransform(heroP, [0, 1], [0, 160]);
  const heroFade = useTransform(heroP, [0, 0.8], [1, 0]);

  const cols = useMemo(() => {
    const c: AppScreenshot[][] = [[], [], []];
    APP_SCREENSHOTS.forEach((s, i) => c[i % 3].push(s));
    return c.map((l) => (l.length ? l : APP_SCREENSHOTS));
  }, []);

  const filteredPosts = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return APP_UPDATE_POSTS;
    return APP_UPDATE_POSTS.filter(
      (p) =>
        p.version.toLowerCase().includes(q) || p.title.toLowerCase().includes(q) || p.summary.toLowerCase().includes(q) ||
        p.highlights.some((h) => h.toLowerCase().includes(q)) || p.fixes.some((f) => f.toLowerCase().includes(q))
    );
  }, [query]);

  const openBySrc = (src: string) => { const i = APP_SCREENSHOTS.findIndex((s) => s.src === src); if (i >= 0) setLightboxIndex(i); };
  const openById = (id: string) => { const i = APP_SCREENSHOTS.findIndex((s) => s.id === id); if (i >= 0) setLightboxIndex(i); };
  const active = lightboxIndex !== null ? APP_SCREENSHOTS[lightboxIndex] : null;

  useEffect(() => {
    if (lightboxIndex === null) return;
    const n = APP_SCREENSHOTS.length;
    const h = (e: KeyboardEvent) => {
      if (e.key === "Escape") setLightboxIndex(null);
      if (e.key === "ArrowRight") setLightboxIndex((i) => (i === null ? i : (i + 1) % n));
      if (e.key === "ArrowLeft") setLightboxIndex((i) => (i === null ? i : (i - 1 + n) % n));
    };
    window.addEventListener("keydown", h);
    return () => window.removeEventListener("keydown", h);
  }, [lightboxIndex]);

  const ticker = ["320kbps Clean CDN", "Zero ads", "Zero trackers", "50+ lyric languages", "4K video", "Room Together", "Sound Atlas"];

  return (
    <MotionConfig reducedMotion="user">
      <div className="[font-family:'Figtree',sans-serif] min-h-screen w-full bg-[#060507] text-zinc-100 selection:bg-rose-500/40">
        <style>{`@import url('https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:wght@500;700;800&family=Figtree:wght@400;500;600;700&display=swap');`}</style>
        <SEO
          {...discoveryMetadata["/updates"]}
          keywords={["zenify android app", "zenify updates", `zenify ${latest.version}`, "zenify apk changelog", "zenify screenshots", "ad-free music player android"]}
          path="/updates"
          jsonLd={{
            "@context": "https://schema.org",
            "@type": "WebPage",
            "@id": "https://listenzenify.vercel.app/updates#page",
            url: "https://listenzenify.vercel.app/updates",
            name: `Zenify Android App Updates (${latest.version})`,
            description: latest.summary,
          }}
        />

        <motion.div style={{ scaleX: bar }} className="fixed top-0 inset-x-0 z-[60] h-[3px] origin-left bg-rose-500" />

        <header className="fixed top-3 inset-x-0 z-50 px-3">
          <div className="mx-auto max-w-4xl h-14 rounded-full border border-white/10 bg-black/50 backdrop-blur-xl px-4 flex items-center justify-between">
            <Link href="/updates" className="flex items-center gap-2.5">
              <ZenifyLogo size={26} />
              <span className="rounded-full bg-rose-500/15 border border-rose-500/40 px-2 py-0.5 text-[11px] font-semibold text-rose-400">Android</span>
            </Link>
            <nav className="hidden sm:flex items-center gap-6 text-sm text-zinc-400">
              <a href="#story" className="hover:text-white transition-colors">Features</a>
              <a href="#screenshots" className="hover:text-white transition-colors">Screenshots</a>
              <a href="#releases" className="hover:text-white transition-colors">Releases</a>
            </nav>
            <a href={latest.apkUrl} target="_blank" rel="noreferrer" className={`${PRIMARY} !h-9 !px-4`}>
              <Download size={14} /> Get APK
            </a>
          </div>
        </header>

        {/* ── HERO ── */}
        <section
          ref={heroRef}
          onMouseMove={(e) => {
            const r = e.currentTarget.getBoundingClientRect();
            mx.set(((e.clientX - r.left) / r.width) * 100);
            my.set(((e.clientY - r.top) / r.height) * 100);
          }}
          className="relative min-h-screen overflow-hidden flex items-center"
        >
          <div aria-hidden className="absolute inset-0 flex justify-center gap-4 opacity-40 [mask-image:radial-gradient(70%_70%_at_50%_50%,transparent_20%,black_90%)]" style={{ transform: "rotate(-12deg) scale(1.35)" }}>
            <MarqueeColumn shots={cols[0]} duration={60} />
            <MarqueeColumn shots={cols[1]} duration={75} reverse />
            <MarqueeColumn shots={cols[2]} duration={65} />
            <div className="hidden md:block"><MarqueeColumn shots={cols[1]} duration={70} /></div>
            <div className="hidden lg:block"><MarqueeColumn shots={cols[0]} duration={80} reverse /></div>
          </div>
          <motion.div aria-hidden style={{ background: spot }} className="absolute inset-0 pointer-events-none" />
          <div aria-hidden className="absolute inset-0 bg-gradient-to-b from-[#060507]/60 via-transparent to-[#060507]" />

          <motion.div style={{ y: heroY, opacity: heroFade }} className="relative mx-auto max-w-4xl px-5 pt-28 pb-20 text-center">
            <motion.p
              initial={{ opacity: 0, y: 12 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ delay: 0.1 }}
              className="inline-flex items-center gap-2 rounded-full border border-rose-500/40 bg-rose-500/10 px-4 py-1.5 text-sm font-medium text-rose-300"
            >
              <span className="h-2 w-2 rounded-full bg-rose-500 animate-pulse" />
              {latest.version} is out, {latest.build}, {latest.date}
            </motion.p>

            <h1 className={`${D} mt-7 text-5xl sm:text-7xl md:text-8xl font-extrabold tracking-tight leading-[0.95] text-white`}>
              {["Studio sound.", "4K video."].map((line, li) => (
                <span key={line} className={`block overflow-hidden pb-2 ${li ? "text-rose-500" : ""}`}>
                  <motion.span
                    className="block"
                    initial={{ y: "110%" }}
                    animate={{ y: 0 }}
                    transition={{ duration: 0.9, delay: 0.25 + li * 0.15, ease: [0.22, 1, 0.36, 1] }}
                  >
                    {line}
                  </motion.span>
                </span>
              ))}
              <span className="block overflow-hidden pb-2">
                <motion.span className="block" initial={{ y: "110%" }} animate={{ y: 0 }} transition={{ duration: 0.9, delay: 0.55, ease: [0.22, 1, 0.36, 1] }}>
                  No ads. Ever.
                </motion.span>
              </span>
            </h1>

            <motion.p
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              transition={{ delay: 1 }}
              className="mx-auto mt-6 max-w-xl text-base sm:text-lg text-zinc-400 leading-relaxed"
            >
              Zenify for Android plays 320kbps audio with synced lyrics in 50+ languages, and nothing tracks you while it does.
            </motion.p>

            <motion.div initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: 1.15 }} className="mt-9 flex flex-wrap justify-center gap-3">
              <a href={latest.apkUrl} target="_blank" rel="noreferrer" className={PRIMARY}>
                <Download size={16} /> Download {latest.version} ({latest.arm64Size})
              </a>
              {latest.universalApkUrl && (
                <a href={latest.universalApkUrl} target="_blank" rel="noreferrer" className={GHOST}>
                  <Download size={16} /> Universal ({latest.universalSize})
                </a>
              )}
              <Link href="/download" className={GHOST}>
                <Smartphone size={16} /> Install guide &amp; QR
              </Link>
            </motion.div>

            <motion.div initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.6 }} className="mt-14 flex items-center justify-center gap-2 text-xs text-zinc-500">
              <MousePointer2 size={14} className="text-rose-400" /> Scroll to see it in motion
            </motion.div>
          </motion.div>
        </section>

        {/* ── TICKER ── */}
        <div className="border-y border-white/10 py-5 overflow-hidden">
          <motion.div className="flex w-max gap-12" animate={{ x: ["0%", "-50%"] }} transition={{ duration: 35, ease: "linear", repeat: Infinity }}>
            {[...ticker, ...ticker, ...ticker, ...ticker].map((t, i) => (
              <span key={i} className={`${D} flex items-center gap-12 text-2xl sm:text-3xl font-bold text-zinc-600 whitespace-nowrap`}>
                {t}
                <span className="h-2.5 w-2.5 rounded-full bg-rose-500" />
              </span>
            ))}
          </motion.div>
        </div>

        {/* ── SCROLLYTELLING ── */}
        <Story onOpen={openById} />

        {/* ── HORIZONTAL GALLERY ── */}
        <Gallery onOpen={openById} />

        {/* ── SHOWCASE ── */}
        <section className="mx-auto max-w-5xl px-5 py-24">
          <motion.div
            initial={{ opacity: 0, scale: 0.92, rotateX: 12 }}
            whileInView={{ opacity: 1, scale: 1, rotateX: 0 }}
            viewport={{ once: true, margin: "-120px" }}
            transition={{ duration: 0.9, ease: [0.22, 1, 0.36, 1] }}
            style={{ perspective: 1200 }}
            className="relative rounded-3xl border border-rose-500/30 bg-zinc-950 p-3 sm:p-5 shadow-[0_50px_140px_-40px_rgba(244,63,94,0.5)]"
          >
            <img src="/images/app/hero_showcase.png" alt="Zenify Android App Showcase: Now Playing, Album View, 16:9 Video Player, and Karaoke Lyrics" className="w-full h-auto rounded-2xl block" />
          </motion.div>
          <div className="mt-10 grid grid-cols-1 sm:grid-cols-3 gap-6 text-center">
            {[["320kbps", "Lossless audio quality"], ["Android 8.0+", "Works on most phones"], ["0 ads, 0 trackers", "Strictly none"]].map(([big, small], i) => (
              <motion.div key={big} initial={{ opacity: 0, y: 24 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ delay: i * 0.12 }}>
                <p className={`${D} text-3xl font-extrabold text-white`}>{big}</p>
                <p className="mt-1 text-sm text-zinc-500">{small}</p>
              </motion.div>
            ))}
          </div>
        </section>

        {/* ── INTERACTIVE RELEASE STAGE ── */}
        <section id="releases" className="mx-auto max-w-6xl px-5 py-24 scroll-mt-16">
          <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-5 mb-12">
            <div>
              <p className="text-xs font-bold uppercase tracking-[0.22em] text-rose-400">Release feed</p>
              <h2 className={`${D} mt-2 text-4xl sm:text-5xl font-extrabold tracking-tight text-white`}>
                What changed, version by version
              </h2>
            </div>
            <div className="relative w-full sm:w-72 shrink-0">
              <Search size={15} className="absolute left-4 top-1/2 -translate-y-1/2 text-zinc-500 pointer-events-none" />
              <input
                type="text"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search versions or features"
                className="h-11 w-full rounded-full bg-zinc-950 border border-white/10 pl-10 pr-9 text-sm text-white placeholder:text-zinc-500 focus:outline-none focus:border-rose-500/70"
              />
              {query && (
                <button type="button" onClick={() => setQuery("")} aria-label="Clear search" className="absolute right-3 top-1/2 -translate-y-1/2 text-zinc-500 hover:text-white cursor-pointer">
                  <X size={14} />
                </button>
              )}
            </div>
          </div>

          {filteredPosts.length === 0 ? (
            <p className="py-16 text-center text-zinc-500">No updates match &ldquo;{query}&rdquo;.</p>
          ) : (() => {
            const activePost = filteredPosts.find((p) => p.id === selectedPostId) ?? filteredPosts[0];
            return (
              <div className="grid lg:grid-cols-12 gap-8 items-start">
                {/* Left Sticky Version Rail */}
                <div className="lg:col-span-4 lg:sticky lg:top-24 space-y-2.5">
                  {filteredPosts.map((post) => {
                    const active = post.id === activePost.id;
                    return (
                      <button
                        key={post.id}
                        type="button"
                        onClick={() => {
                          setSelectedPostId(post.id);
                          setReleaseTab("new");
                        }}
                        className={`relative w-full text-left rounded-2xl p-4 border transition-all cursor-pointer ${
                          active
                            ? "bg-rose-500/12 border-rose-500/50 text-white"
                            : "bg-white/[0.02] border-white/10 text-zinc-400 hover:bg-white/[0.05] hover:text-zinc-200"
                        }`}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className={`text-xs font-bold uppercase tracking-wider ${active ? "text-rose-400" : "text-zinc-300"}`}>
                            {post.version} {post.build ? `· ${post.build}` : ""}
                          </span>
                          <span className="text-[11px] text-zinc-500">{post.date}</span>
                        </div>
                        <p className="mt-1.5 text-sm font-semibold line-clamp-1">{post.tag}</p>
                      </button>
                    );
                  })}
                </div>

                {/* Right Animated Release Spotlight */}
                <div className="lg:col-span-8">
                  <AnimatePresence mode="wait">
                    <motion.article
                      key={activePost.id}
                      initial={{ opacity: 0, y: 18, filter: "blur(4px)" }}
                      animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                      exit={{ opacity: 0, y: -14, filter: "blur(4px)" }}
                      transition={{ duration: 0.32, ease: [0.22, 1, 0.36, 1] }}
                      className="rounded-3xl border border-white/10 bg-white/[0.03] p-6 sm:p-8 space-y-6"
                    >
                      <div className="flex flex-wrap items-center justify-between gap-4">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="rounded-full bg-rose-500 px-3 py-1 text-xs font-bold text-white">{activePost.version}</span>
                          {activePost.build && (
                            <span className="rounded-full bg-white/[0.06] border border-white/10 px-3 py-1 text-xs text-zinc-300">{activePost.build}</span>
                          )}
                          <span className="inline-flex items-center gap-1.5 text-xs text-zinc-500">
                            <Calendar size={12} />
                            {activePost.date}
                          </span>
                        </div>
                        <div className="flex flex-wrap gap-2">
                          <a href={activePost.apkUrl} target="_blank" rel="noreferrer" className={`${activePost.isLatest ? PRIMARY : GHOST} !h-9 !px-4 !text-xs`}>
                            <Download size={13} /> {activePost.arm64Size ? `APK (${activePost.arm64Size})` : "Normal APK"}
                          </a>
                          {activePost.universalApkUrl && (
                            <a href={activePost.universalApkUrl} target="_blank" rel="noreferrer" className={`${GHOST} !h-9 !px-4 !text-xs`}>
                              <Download size={13} /> {activePost.universalSize ? `Universal (${activePost.universalSize})` : "Universal APK"}
                            </a>
                          )}
                        </div>
                      </div>

                      <div>
                        <h3 className={`${D} text-2xl sm:text-3xl font-bold text-white tracking-tight`}>{activePost.title}</h3>
                        <p className="mt-2 text-sm sm:text-base text-zinc-400 leading-relaxed">{activePost.summary}</p>
                      </div>

                      {/* Tab Toggle: What's New vs Fixes & Polish */}
                      <div className="inline-flex rounded-full bg-black/50 border border-white/10 p-1">
                        <button
                          type="button"
                          onClick={() => setReleaseTab("new")}
                          className={`px-4 py-1.5 rounded-full text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-colors ${
                            releaseTab === "new" ? "bg-rose-500 text-white" : "text-zinc-400 hover:text-white"
                          }`}
                        >
                          <CheckCircle2 size={13} /> What&apos;s new ({activePost.highlights.length})
                        </button>
                        {activePost.fixes.length > 0 && (
                          <button
                            type="button"
                            onClick={() => setReleaseTab("fixes")}
                            className={`px-4 py-1.5 rounded-full text-xs font-semibold flex items-center gap-1.5 cursor-pointer transition-colors ${
                              releaseTab === "fixes" ? "bg-rose-500 text-white" : "text-zinc-400 hover:text-white"
                            }`}
                          >
                            <Wrench size={13} /> Fixes &amp; polish ({activePost.fixes.length})
                          </button>
                        )}
                      </div>

                      <AnimatePresence mode="wait">
                        <motion.ul
                          key={releaseTab}
                          initial={{ opacity: 0, y: 8 }}
                          animate={{ opacity: 1, y: 0 }}
                          exit={{ opacity: 0, y: -8 }}
                          transition={{ duration: 0.2 }}
                          className="space-y-3 text-sm text-zinc-300 leading-relaxed"
                        >
                          {(releaseTab === "new" ? activePost.highlights : activePost.fixes).map((item) => (
                            <li key={item} className="flex gap-3">
                              <span className={`mt-2 h-1.5 w-1.5 rounded-full shrink-0 ${releaseTab === "new" ? "bg-rose-500" : "bg-zinc-500"}`} />
                              <span>{item}</span>
                            </li>
                          ))}
                        </motion.ul>
                      </AnimatePresence>

                      {activePost.screenshots && activePost.screenshots.length > 0 && (
                        <div className="pt-2 flex flex-wrap items-start gap-3">
                          {activePost.screenshots.map((src) => (
                            <motion.button
                              key={src}
                              type="button"
                              whileHover={{ scale: 1.03, y: -4 }}
                              onClick={() => openBySrc(src)}
                              className="rounded-xl overflow-hidden border border-white/10 hover:border-rose-500/60 cursor-pointer"
                            >
                              <img src={src} alt={`${activePost.version} preview`} loading="lazy" className="h-48 w-auto block" />
                            </motion.button>
                          ))}
                        </div>
                      )}
                    </motion.article>
                  </AnimatePresence>
                </div>
              </div>
            );
          })()}
        </section>

        {/* ── FINAL CTA ── */}
        <section className="relative overflow-hidden py-28 px-5 text-center">
          <div aria-hidden className="absolute inset-0" style={{ background: "radial-gradient(50% 60% at 50% 100%, rgba(244,63,94,0.35), transparent 70%)" }} />
          <motion.div initial={{ opacity: 0, y: 40 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ duration: 0.8 }} className="relative mx-auto max-w-3xl">
            <h2 className={`${D} text-5xl sm:text-7xl font-extrabold tracking-tight leading-none text-white`}>Install Zenify {latest.version} in two minutes</h2>
            <p className="mx-auto mt-6 max-w-lg text-zinc-400">Scan the QR code, check the SHA-256 hash, or follow the sideload guide.</p>
            <div className="mt-9 flex flex-wrap justify-center gap-3">
              <Link href="/download" className={PRIMARY}>Open download page <ArrowRight size={16} /></Link>
            </div>
          </motion.div>
        </section>

        <footer className="border-t border-white/10">
          <div className="mx-auto max-w-5xl px-5 py-8 flex flex-col sm:flex-row items-center justify-between gap-4 text-sm text-zinc-500">
            <div className="flex items-center gap-2.5">
              <ZenifyLogo size={20} />
              <span>Zenify Android, {latest.version} ({latest.build})</span>
            </div>
            <div className="flex items-center gap-6">
              <Link href="/download" className="hover:text-white transition-colors">Download</Link>
              <Link href="/privacy" className="hover:text-white transition-colors">Privacy</Link>
              <Link href="/terms" className="hover:text-white transition-colors">Terms</Link>
            </div>
          </div>
        </footer>

        {/* ── LIGHTBOX ── */}
        <AnimatePresence>
          {active && lightboxIndex !== null && (
            <motion.div
              role="dialog"
              aria-modal="true"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              onClick={() => setLightboxIndex(null)}
              className="fixed inset-0 z-[120] bg-black/90 backdrop-blur-xl flex items-center justify-center p-4 sm:p-8"
            >
              <motion.div
                initial={{ scale: 0.94, y: 20 }}
                animate={{ scale: 1, y: 0 }}
                exit={{ scale: 0.94, y: 20 }}
                onClick={(e) => e.stopPropagation()}
                className="relative max-w-4xl w-full space-y-4"
              >
                <div className="flex items-center justify-between gap-4">
                  <div>
                    <p className="text-sm font-semibold text-rose-400">{active.category}</p>
                    <h3 className={`${D} text-xl font-bold text-white`}>{active.title}</h3>
                  </div>
                  <button type="button" onClick={() => setLightboxIndex(null)} aria-label="Close preview" className="h-10 w-10 rounded-full bg-white/10 hover:bg-rose-500 text-white flex items-center justify-center cursor-pointer transition-colors">
                    <X size={18} />
                  </button>
                </div>
                <div className="relative rounded-3xl overflow-hidden border border-white/10 bg-zinc-950">
                  <AnimatePresence mode="wait">
                    <motion.img
                      key={active.id}
                      src={active.src}
                      alt={active.title}
                      initial={{ opacity: 0, x: 30 }}
                      animate={{ opacity: 1, x: 0 }}
                      exit={{ opacity: 0, x: -30 }}
                      transition={{ duration: 0.25 }}
                      className="w-full max-h-[72vh] object-contain mx-auto"
                    />
                  </AnimatePresence>
                  <button type="button" aria-label="Previous screenshot" onClick={() => setLightboxIndex((lightboxIndex - 1 + APP_SCREENSHOTS.length) % APP_SCREENSHOTS.length)} className="absolute left-3 top-1/2 -translate-y-1/2 h-11 w-11 rounded-full bg-black/70 border border-white/15 text-white hover:bg-rose-500 flex items-center justify-center cursor-pointer transition-colors">
                    <ChevronLeft size={20} />
                  </button>
                  <button type="button" aria-label="Next screenshot" onClick={() => setLightboxIndex((lightboxIndex + 1) % APP_SCREENSHOTS.length)} className="absolute right-3 top-1/2 -translate-y-1/2 h-11 w-11 rounded-full bg-black/70 border border-white/15 text-white hover:bg-rose-500 flex items-center justify-center cursor-pointer transition-colors">
                    <ChevronRight size={20} />
                  </button>
                </div>
                <p className="text-sm text-zinc-400">{active.caption}</p>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </MotionConfig>
  );
}