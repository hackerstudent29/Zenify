"use client";

import React, { useEffect, useMemo, useState } from "react";

import Link from "next/link";
import { ZenifyLogo } from "@/components/shared/ZenifyLogo";
import discoveryMetadata from "@/lib/discoveryMetadata.json";
import { SEO } from "@/components/shared/SEO";
import {
  APP_SCREENSHOTS,
  APP_UPDATE_POSTS,
  type AppScreenshot,
  type ScreenshotCategory,
} from "@/data/androidUpdates";

// Version-specific derivatives. New releases automatically use their originals.
function preview(src: string, thumb = false) {
  return src.replace(
    /^\/images\/app\/(v11125_[a-z0-9_]+)\.jpg$/,
    (_, name) => `/images/app/previews/${name}${thumb ? "-thumb" : ""}.webp`,
  );
}
function fallback(e: React.SyntheticEvent<HTMLImageElement>, src: string) {
  const el = e.currentTarget;
  if (el.getAttribute("src") === src && !el.hasAttribute("srcset")) return;
  el.removeAttribute("srcset");
  el.src = src;
}
const CATEGORIES: ScreenshotCategory[] = [
  "All",
  "Player & Lyrics",
  "Video & Landscape",
  "Sound Atlas & FX",
  "Room Together",
];
const CHAPTERS: { cat: ScreenshotCategory; title: string; text: string }[] = [
  {
    cat: "Player & Lyrics",
    title: "Synced Lyrics",
    text: "Word-by-word and line-synced lyrics in 50+ languages, highlighted right on beat.",
  },
  {
    cat: "Player & Lyrics",
    title: "ArtMesh Player",
    text: "Dynamic album-art mesh gradients and motion covers that breathe with every track.",
  },
  {
    cat: "All",
    title: "320kbps Streams",
    text: "Ad-free full-length playback with instant multi-source resolution and zero previews.",
  },
  {
    cat: "Video & Landscape",
    title: "4K Theater",
    text: "Seamless audio-to-video switching with landscape theater mode and gesture controls.",
  },
  {
    cat: "Player & Lyrics",
    title: "Auto Crossfade",
    text: "Smooth gapless transitions between tracks with smart fade timing across your queue.",
  },
  {
    cat: "Sound Atlas & FX",
    title: "Sound Atlas",
    text: "Interactive 3D globe to explore trending music, artists, and scenes by country.",
  },
  {
    cat: "Sound Atlas & FX",
    title: "Studio FX",
    text: "Real-time equalizer, bass boost, and spatializer presets built right into the player.",
  },
  {
    cat: "Room Together",
    title: "Room Together",
    text: "Shared listening rooms with live song requests, reactions, and synchronized playback.",
  },
  {
    cat: "All",
    title: "Zenify Replay",
    text: "Detailed listening insights, top artists, and shareable monthly and yearly recaps.",
  },
  {
    cat: "All",
    title: "Offline & Local",
    text: "Download tracks for offline listening and play local device audio in one library.",
  },
];
import {
  Download,
  Menu,
  X,
  ChevronLeft,
  ChevronRight,
  Search,
  Plus,
  ArrowUpRight,
  Play,
  Pause,
  Volume2,
  VolumeX,
} from "lucide-react";
import { MeltGradientBackground } from "./MeltGradientBackground";
import "./updates.css";

function Masthead() {
  const latest = APP_UPDATE_POSTS[0];
  const [menu, setMenu] = useState(false);
  const [scrolled, setScrolled] = useState(false);
  const [heroVisible, setHeroVisible] = useState(true);
  const sentinelRef = React.useRef<HTMLDivElement>(null);
  const artRef = React.useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = sentinelRef.current;
    const art = artRef.current;
    let observer: IntersectionObserver | null = null;
    let artObserver: IntersectionObserver | null = null;
    if (el && typeof IntersectionObserver !== "undefined") {
      observer = new IntersectionObserver(
        ([entry]) => setScrolled(!entry.isIntersecting),
        { threshold: 0 },
      );
      observer.observe(el);
    }
    if (art && typeof IntersectionObserver !== "undefined") {
      artObserver = new IntersectionObserver(
        ([entry]) => setHeroVisible(entry.isIntersecting),
        { threshold: 0 },
      );
      artObserver.observe(art);
    }
    return () => {
      observer?.disconnect();
      artObserver?.disconnect();
    };
  }, []);

  return (
    <>
      <div
        id="zu-top"
        ref={sentinelRef}
        aria-hidden="true"
        style={{
          position: "absolute",
          top: 0,
          left: 0,
          width: 1,
          height: 12,
          pointerEvents: "none",
        }}
      />
      <header
        data-scrolled={scrolled}
        onKeyDown={(e) => {
          if (e.key === "Escape") setMenu(false);
        }}
      >
        <div className="zu-bar">
          <Link className="zu-brand" href="/updates" aria-label="Zenify">
            <ZenifyLogo size={36} />
          </Link>
          <nav id="zu-links" data-open={menu} onClick={() => setMenu(false)}>
            <a href="#story">Features</a>
            <a href="#screenshots">Screenshots</a>
            <a href="#releases">Releases</a>
            <a href="#faq">FAQ</a>
          </nav>
          <a className="zu-pill" href={latest.apkUrl}>
            <Download size={16} />
            Download
          </a>
          <button
            className="zu-menu"
            aria-controls="zu-links"
            aria-expanded={menu}
            aria-label="Navigation"
            onClick={() => setMenu(!menu)}
          >
            {menu ? <X /> : <Menu />}
          </button>
        </div>
      </header>
      <section className="zu-hero" onClick={() => setMenu(false)}>
        <div className="zu-hero-copy">
          <h1>
            Pure sound.
            <br />
            Every word in sync.
          </h1>
          <p>
            Stream ad-free in 320 kbps, follow word-by-word lyrics in 50+
            languages, play your local files, or listen live with friends in
            Room Together.
          </p>
          <a className="zu-pill" href={latest.apkUrl}>
            <Download size={18} />
            Download for Android
          </a>
        </div>
        <div ref={artRef} className="zu-art" data-animate={heroVisible}>
          <svg
            aria-hidden="true"
            viewBox="0 0 1440 320"
            preserveAspectRatio="none"
          >
            <defs>
              <linearGradient id="zuAurora">
                <stop stopColor="#ff9cb6" stopOpacity=".22" />
                <stop offset=".23" stopColor="#ffe7be" />
                <stop offset=".5" stopColor="#ff7ea4" />
                <stop offset=".79" stopColor="#e4daff" />
                <stop offset="1" stopColor="#ffbeca" stopOpacity=".25" />
              </linearGradient>
            </defs>
            {[0, 1].map((layer) => (
              <g key={layer} className="zu-ribbon" stroke="url(#zuAurora)">
                {Array.from({ length: 16 }, (_, i) => {
                  const y = i + layer * 16;
                  return (
                    <path
                      key={i}
                      opacity={0.19 + 0.47 * Math.sin((y * Math.PI) / 31)}
                      strokeWidth={i === 0 ? 1.7 : 0.9}
                      d={`M-50 ${162 + y * 3} C195 ${-86 + y * 7} 308 ${339 - y * 8} 546 ${177 - y * 2} S889 ${30 + y * 8} 1085 ${173 + y * 2} S1345 ${245 - y * 7} 1490 ${32 + y * 4}`}
                    />
                  );
                })}
              </g>
            ))}
          </svg>
          <img
            fetchPriority="high"
            src="/zenify/listener.webp"
            alt="A listener enjoying music on headphones"
            width="1254"
            height="1254"
          />
        </div>
        <Link
          href="/download"
          className="zu-qr"
          aria-label="Scan to download Zenify for Android"
        >
          <div className="zu-qr-box">
            <img
              src="/zenify/download.svg"
              width="138"
              height="138"
              alt="Zenify Android download QR code"
            />
          </div>
          <span>Scan to download</span>
        </Link>
      </section>
    </>
  );
}

function ShowcaseVideo({ blocked }: { blocked: boolean }) {
  const [playing, setPlaying] = useState(false);
  const [muted, setMuted] = useState(false);
  const [failed, setFailed] = useState(false);
  const [currentTime, setCurrentTime] = useState(0);
  const [duration, setDuration] = useState(0);
  const videoRef = React.useRef<HTMLVideoElement>(null);
  const intent = React.useRef<"auto" | "play" | "pause">("auto");
  const userMutedRef = React.useRef(false);
  const fadeRafRef = React.useRef<number>(0);
  const visible = React.useRef(false);

  const startVolumeFadeIn = React.useCallback((durationMs = 10000) => {
    const v = videoRef.current;
    if (!v) return;
    if (fadeRafRef.current) cancelAnimationFrame(fadeRafRef.current);
    v.volume = 0;
    const start = performance.now();
    const step = (now: number) => {
      if (!videoRef.current || userMutedRef.current) {
        fadeRafRef.current = 0;
        return;
      }
      const progress = Math.min(1, (now - start) / durationMs);
      // Gentle ease-in curve from silent to full volume over 10 seconds
      videoRef.current.volume = Math.pow(progress, 1.6);
      if (progress < 1) {
        fadeRafRef.current = requestAnimationFrame(step);
      } else {
        fadeRafRef.current = 0;
      }
    };
    fadeRafRef.current = requestAnimationFrame(step);
  }, []);

  const play = React.useCallback(async () => {
    const video = videoRef.current;
    if (!video || blocked) return;
    if (!video.hasAttribute("src")) video.src = "/videos/zenify-showcase.mp4";
    video.loop = !document.hidden;
    if (!userMutedRef.current) {
      video.muted = false;
      video.volume = 0;
      try {
        await video.play();
        setMuted(false);
        setPlaying(true);
        startVolumeFadeIn(10000);
        return;
      } catch {
        // Autoplay with sound blocked until user gesture: play muted and fade in on first interaction.
      }
    }
    video.muted = true;
    setMuted(true);
    try {
      await video.play();
      setPlaying(true);
    } catch {
      if (video.paused) setPlaying(false);
    }
  }, [blocked, startVolumeFadeIn]);

  const togglePlay = React.useCallback(() => {
    const v = videoRef.current;
    if (!v) return;
    if (v.paused) {
      intent.current = "play";
      void play();
    } else {
      intent.current = "pause";
      v.pause();
    }
  }, [play]);

  function toggleMute() {
    const v = videoRef.current;
    if (!v) return;
    const next = !muted;
    userMutedRef.current = next;
    if (fadeRafRef.current) {
      cancelAnimationFrame(fadeRafRef.current);
      fadeRafRef.current = 0;
    }
    v.muted = next;
    if (!next) {
      v.volume = 1;
    }
    setMuted(next);
  }

  useEffect(() => {
    const v = videoRef.current;
    if (!v) return;
    const reduce = matchMedia("(prefers-reduced-motion: reduce)");
    const network = (
      navigator as Navigator & {
        connection?: { saveData?: boolean; effectiveType?: string };
      }
    ).connection;
    const unlockAudio = () => {
      if (!videoRef.current || userMutedRef.current || blocked || failed) return;
      videoRef.current.muted = false;
      setMuted(false);
      if (videoRef.current.paused && intent.current !== "pause") {
        void videoRef.current.play().catch(() => {});
      }
      startVolumeFadeIn(10000);
      window.removeEventListener("pointerdown", unlockAudio);
      window.removeEventListener("keydown", unlockAudio);
    };
    const sync = () => {
      const defer =
        reduce.matches ||
        network?.saveData ||
        network?.effectiveType?.includes("2g");
      v.loop = !document.hidden;
      if (
        blocked ||
        intent.current === "pause" ||
        (intent.current === "auto" && defer)
      ) {
        v.pause();
      } else if (!document.hidden && !failed && (v.paused || v.ended)) {
        if (v.ended) v.currentTime = 0;
        void play();
      } else if (!failed && v.paused && !v.ended && intent.current === "auto" && !defer) {
        void play();
      }
    };
    const handleHash = () => {
      if (window.location.hash !== "#showcase-video") return;
      intent.current = "play";
      const target = document.getElementById("showcase-video");
      if (target) {
        requestAnimationFrame(() =>
          target.scrollIntoView({ behavior: "smooth", block: "center" })
        );
      }
      void play();
    };
    handleHash();
    window.addEventListener("hashchange", handleHash);
    const observer = new IntersectionObserver(
      ([entry]) => {
        visible.current =
          entry.isIntersecting && entry.intersectionRatio >= 0.15;
      },
      { threshold: [0, 0.15] },
    );
    observer.observe(v);
    const key = (e: KeyboardEvent) => {
      if (
        !visible.current ||
        blocked ||
        failed ||
        e.defaultPrevented ||
        e.code !== "Space" ||
        e.altKey ||
        e.ctrlKey ||
        e.metaKey ||
        e.shiftKey
      )
        return;
      const node = e.target;
      if (
        node instanceof HTMLElement &&
        (node.isContentEditable ||
          node.closest(
            "input,textarea,select,button,a,summary,dialog,[role=button],[role=slider]",
          ))
      )
        return;
      e.preventDefault();
      if (!e.repeat) togglePlay();
    };
    sync();
    window.addEventListener("pointerdown", unlockAudio, { once: true, passive: true });
    window.addEventListener("keydown", unlockAudio, { once: true });
    window.addEventListener("keydown", key);
    window.addEventListener("focus", sync);
    window.addEventListener("pageshow", sync);
    document.addEventListener("visibilitychange", sync);
    reduce.addEventListener("change", sync);
    return () => {
      window.removeEventListener("hashchange", handleHash);
      if (fadeRafRef.current) cancelAnimationFrame(fadeRafRef.current);
      observer.disconnect();
      window.removeEventListener("pointerdown", unlockAudio);
      window.removeEventListener("keydown", unlockAudio);
      window.removeEventListener("keydown", key);
      window.removeEventListener("focus", sync);
      window.removeEventListener("pageshow", sync);
      document.removeEventListener("visibilitychange", sync);
      reduce.removeEventListener("change", sync);
    };
  }, [blocked, failed, play, startVolumeFadeIn, togglePlay]);
  const scrubVideo = (clientX: number, el: HTMLDivElement) => {
    const v = videoRef.current;
    const rect = el.getBoundingClientRect();
    if (!rect.width) return;
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / rect.width));
    const total =
      v && Number.isFinite(v.duration) && v.duration > 0
        ? v.duration
        : duration;
    if (total > 0) {
      const nextTime = ratio * total;
      setCurrentTime(nextTime);
      if (v) v.currentTime = nextTime;
    }
  };

  const seekPct =
    duration > 0 ? Math.min(100, (currentTime / duration) * 100) : 0;

  return (
    <div id="showcase-video" className="zu-video-stage scroll-mt-24">
      <div className="zu-video-frame">
        <video
          ref={videoRef}
          aria-label="Zenify feature showcase"
          onClick={togglePlay}
          onError={() => setFailed(true)}
          loop
          muted={muted}
          playsInline
          preload="auto"
          onPlay={() => setPlaying(true)}
          onPause={() => setPlaying(false)}
          onLoadedMetadata={(e) => {
            const d = e.currentTarget.duration;
            if (Number.isFinite(d)) setDuration(d);
          }}
          onDurationChange={(e) => {
            const d = e.currentTarget.duration;
            if (Number.isFinite(d)) setDuration(d);
          }}
          onTimeUpdate={(e) => {
            setCurrentTime(e.currentTarget.currentTime);
          }}
        />
        {failed ? (
          <div className="zu-unavailable" role="status">
            <ZenifyLogo size={36} />
            <span>Video unavailable</span>
            <button
              onClick={() => {
                setFailed(false);
                videoRef.current?.load();
                play();
              }}
            >
              Try again
            </button>
          </div>
        ) : (
          <div className="zu-video-controls">
            <button
              type="button"
              aria-label={
                playing ? "Pause showcase video" : "Play showcase video"
              }
              onClick={togglePlay}
            >
              {playing ? <Pause size={14} /> : <Play size={14} />}
            </button>
            <div
              className="zu-video-seek"
              role="slider"
              tabIndex={0}
              aria-label="Seek showcase video"
              aria-valuemin={0}
              aria-valuemax={Math.round(duration || 100)}
              aria-valuenow={Math.round(currentTime)}
              onPointerDown={(e) => {
                e.currentTarget.setPointerCapture(e.pointerId);
                scrubVideo(e.clientX, e.currentTarget);
              }}
              onPointerMove={(e) => {
                if (e.buttons === 1) scrubVideo(e.clientX, e.currentTarget);
              }}
              onKeyDown={(e) => {
                const v = videoRef.current;
                if (!v || !Number.isFinite(v.duration)) return;
                if (e.key === "ArrowRight" || e.key === "ArrowLeft")
                  e.preventDefault();
                if (e.key === "ArrowRight")
                  v.currentTime = Math.min(v.duration || 0, v.currentTime + 5);
                if (e.key === "ArrowLeft")
                  v.currentTime = Math.max(0, v.currentTime - 5);
              }}
            >
              <div className="zu-video-seek-track">
                <div
                  className="zu-video-seek-fill"
                  style={{ width: `${seekPct}%` }}
                />
              </div>
            </div>
            <button
              type="button"
              aria-label={
                muted ? "Unmute showcase video" : "Mute showcase video"
              }
              onClick={toggleMute}
            >
              {muted ? <VolumeX size={14} /> : <Volume2 size={14} />}
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
function Showcase({
  open,
  blocked,
}: {
  open: (s: AppScreenshot, shots: AppScreenshot[]) => void;
  blocked: boolean;
}) {
  const shotsFor = (category: ScreenshotCategory) =>
    APP_SCREENSHOTS.filter(
      (s) => category === "All" || s.category === category,
    );
  const [chapter, setChapter] = useState(0);
  const [cat, setCat] = useState<ScreenshotCategory>("All");
  const switcherRef = React.useRef<HTMLDivElement>(null);
  const tabRefs = React.useRef<(HTMLButtonElement | null)[]>([]);
  const shots = shotsFor(cat);
  const [pill, setPill] = useState({ top: 0, height: 0, left: 0, width: 0 });

  React.useLayoutEffect(() => {
    const updatePill = () => {
      const idx = CATEGORIES.indexOf(cat);
      const btn = tabRefs.current[idx];
      if (!btn) return;
      const top = btn.offsetTop,
        height = btn.offsetHeight,
        left = btn.offsetLeft,
        width = btn.offsetWidth;
      setPill((old) =>
        old.left === left &&
        old.width === width &&
        old.height === height &&
        old.top === top
          ? old
          : { left, width, top, height },
      );
      const rail = switcherRef.current;
      if (
        rail &&
        (left < rail.scrollLeft ||
          left + width > rail.scrollLeft + rail.clientWidth)
      )
        rail.scrollTo({
          left: left + (width - rail.clientWidth) / 2,
          behavior: matchMedia("(prefers-reduced-motion: reduce)").matches
            ? "instant"
            : "smooth",
        });
    };
    updatePill();
    const ro =
      typeof ResizeObserver === "undefined"
        ? null
        : new ResizeObserver(updatePill);
    if (switcherRef.current) ro?.observe(switcherRef.current);
    tabRefs.current.forEach((btn) => {
      if (btn) ro?.observe(btn);
    });
    return () => ro?.disconnect();
  }, [cat]);

  return (
    <>
      <section id="story" className="zu-story-section">
        <h2>Features</h2>
        <div className="zu-story">
          <div className="zu-story-side">
            {CHAPTERS.slice(0, 5).map((item, i) => (
              <button
                key={item.title}
                aria-expanded={chapter === i}
                onClick={() => setChapter(i)}
              >
                <strong>{item.title}</strong>
                {chapter === i && <span>{item.text}</span>}
              </button>
            ))}
          </div>
          <ShowcaseVideo blocked={blocked} />
          <div className="zu-story-side">
            {CHAPTERS.slice(5, 10).map((item, idx) => {
              const i = idx + 5;
              return (
                <button
                  key={item.title}
                  aria-expanded={chapter === i}
                  onClick={() => setChapter(i)}
                >
                  <strong>{item.title}</strong>
                  {chapter === i && <span>{item.text}</span>}
                </button>
              );
            })}
          </div>
        </div>
      </section>
      <section id="screenshots">
        <h2 className="zu-inside" aria-label="Inside Zenify">
          Inside <img src="/logo.png" alt="Zenify" width="844" height="256" />
        </h2>
        <div
          ref={switcherRef}
          className="zu-switcher"
          role="tablist"
          aria-label="Screenshot categories"
        >
          <span
            aria-hidden="true"
            className="zu-switcher-pill"
            style={{
              width: pill.width,
              height: pill.height,
              transform: `translate3d(${pill.left}px, ${pill.top}px, 0)`,
              opacity: pill.width > 0 ? 1 : 0,
            }}
          />
          {CATEGORIES.map((c, idx) => (
            <button
              key={c}
              ref={(el) => {
                tabRefs.current[idx] = el;
              }}
              role="tab"
              aria-selected={cat === c}
              id={"zu-tab-" + idx}
              aria-controls="zu-panel"
              tabIndex={cat === c ? 0 : -1}
              onKeyDown={(e) => {
                const n = CATEGORIES.length;
                const next = (
                  {
                    ArrowRight: (idx + 1) % n,
                    ArrowLeft: (idx + n - 1) % n,
                    Home: 0,
                    End: n - 1,
                  } as Record<string, number>
                )[e.key];
                if (next === undefined) return;
                e.preventDefault();
                setCat(CATEGORIES[next]);
                tabRefs.current[next]?.focus({ preventScroll: true });
              }}
              onClick={() => setCat(c)}
            >
              <span>{c}</span>
              <sup aria-hidden="true">0{idx + 1}</sup>
            </button>
          ))}
        </div>
        <div
          id="zu-panel"
          role="tabpanel"
          aria-labelledby={"zu-tab-" + CATEGORIES.indexOf(cat)}
        >
          {!shots.length && (
            <div className="zu-empty">
              <strong>{cat}</strong>
              <p>There are no screenshots for this category yet.</p>
              <button
                className="zu-pill"
                onClick={() => {
                  setCat("All");
                  tabRefs.current[0]?.focus({ preventScroll: true });
                }}
              >
                View all screenshots
              </button>
            </div>
          )}
          <div className="zu-grid" data-category={cat} key={cat}>
            {shots.map((s) => (
              <button
                key={s.id}
                className={s.landscape ? "wide" : ""}
                onClick={() => open(s, shots)}
              >
                <div className="zu-shot-frame">
                  <img
                    decoding="async"
                    loading="lazy"
                    src={s.src}
                    srcSet={
                      preview(s.src) === s.src
                        ? undefined
                        : `${preview(s.src)} ${s.landscape ? 1120 : 640}w, ${s.src} ${s.landscape ? 2374 : 1080}w`
                    }
                    onError={(e) => fallback(e, s.src)}
                    alt={s.caption}
                    width={s.landscape ? 2374 : 1080}
                    height={s.landscape ? 1080 : 2374}
                    sizes={
                      s.landscape
                        ? "(max-width:760px) 89vw, (max-width:1270px) 44vw, 548px"
                        : "(max-width:760px) 44vw, (max-width:1270px) 22vw, 262px"
                    }
                  />
                </div>
                {s.title}
              </button>
            ))}
          </div>
        </div>
      </section>
    </>
  );
}

function Releases({ show }: { show: (src: string) => void }) {
  const [query, setQuery] = useState("");
  const filteredPosts = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return APP_UPDATE_POSTS;
    return APP_UPDATE_POSTS.filter(
      (p) =>
        p.version.toLowerCase().includes(q) ||
        p.title.toLowerCase().includes(q) ||
        p.summary.toLowerCase().includes(q) ||
        p.highlights.some((h) => h.toLowerCase().includes(q)) ||
        p.fixes.some((f) => f.toLowerCase().includes(q)),
    );
  }, [query]);
  return (
    <section id="releases">
      <div className="zu-heading">
        <h2>Releases &amp; Changelog</h2>
        <label>
          <Search size={18} />
          <input
            type="search"
            aria-label="Search updates"
            placeholder="Search updates"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </label>
      </div>
      {!filteredPosts.length && (
        <p>
          No updates found.{" "}
          <button onClick={() => setQuery("")}>Clear search</button>
        </p>
      )}
      {filteredPosts.map((post) => (
        <article key={post.id}>
          <div>
            {post.date}
            <small>
              {post.version} {post.build}
            </small>
          </div>
          <div>
            <b>{post.tag}</b>
            <h3>{post.title}</h3>
            <p>{post.summary}</p>
            <details open={post.isLatest || !!query}>
              <summary>
                Release notes <Plus size={18} />
              </summary>
              <h4>What’s new</h4>
              <ul>
                {post.highlights.map((h) => (
                  <li key={h}>{h}</li>
                ))}
              </ul>
              {!!post.fixes.length && (
                <>
                  <h4>Fixes</h4>
                  <ul>
                    {post.fixes.map((h) => (
                      <li key={h}>{h}</li>
                    ))}
                  </ul>
                </>
              )}
              <div className="zu-thumbs">
                {post.screenshots?.map((src) => (
                  <button key={src} onClick={() => show(src)}>
                    <img
                      decoding="async"
                      width={
                        APP_SCREENSHOTS.find((s) => s.src === src)?.landscape
                          ? 264
                          : 55
                      }
                      height={120}
                      loading="lazy"
                      src={preview(src, true)}
                      onError={(e) => fallback(e, src)}
                      alt={post.version + " preview"}
                    />
                  </button>
                ))}
              </div>
            </details>
            <div className="zu-row">
              <a className="zu-pill" href={post.apkUrl}>
                <Download size={16} /> APK {post.arm64Size}
              </a>
              {post.universalApkUrl && (
                <a className="zu-pill soft" href={post.universalApkUrl}>
                  Universal APK {post.universalSize}
                </a>
              )}
            </div>
          </div>
        </article>
      ))}
    </section>
  );
}

function Viewer({
  shots,
  src,
  close,
  show,
}: {
  shots: AppScreenshot[];
  src: string;
  close: () => void;
  show: (src: string) => void;
}) {
  const ref = React.useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current;
    dialog?.showModal();
    const old = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      dialog?.close();
      document.body.style.overflow = old;
    };
  }, []);
  const touch = React.useRef<[number, number] | null>(null);
  useEffect(() => {
    const strip = ref.current?.querySelector<HTMLElement>(".zu-viewer-thumbs");
    const selected = strip?.querySelector<HTMLElement>("[aria-current=true]");
    if (strip && selected)
      strip.scrollLeft =
        selected.offsetLeft - (strip.clientWidth - selected.offsetWidth) / 2;
  }, [src]);
  const i = shots.findIndex((s) => s.src === src),
    n = shots.length;
  const current = i >= 0 ? shots[i] : null;
  function move(d: number) {
    if (i >= 0) show(shots[(i + d + n) % n].src);
  }
  return (
    <dialog
      ref={ref}
      className="zu-viewer"
      aria-label="Screenshot preview"
      onCancel={close}
      onClick={(e) => {
        if (
          e.target === e.currentTarget ||
          (e.target instanceof Element &&
            e.target.matches(".zu-viewer-main,.zu-viewer-stage"))
        )
          close();
      }}
      onKeyDown={(e) => {
        if (e.key === "ArrowLeft") move(-1);
        if (e.key === "ArrowRight") move(1);
      }}
    >
      <button
        type="button"
        className="zu-viewer-close"
        aria-label="Close"
        onClick={close}
      >
        <X size={18} />
      </button>

      <div className="zu-viewer-main">
        <div
          className="zu-viewer-stage"
          onTouchStart={(e) => {
            const t = e.touches[0];
            touch.current =
              e.touches.length === 1 ? [t.clientX, t.clientY] : null;
          }}
          onTouchEnd={(e) => {
            const start = touch.current;
            touch.current = null;
            if (!start) return;
            const dx = e.changedTouches[0].clientX - start[0],
              dy = e.changedTouches[0].clientY - start[1];
            if (Math.abs(dx) > 48 && Math.abs(dx) > Math.abs(dy) * 1.5)
              move(dx < 0 ? 1 : -1);
          }}
        >
          {i >= 0 && (
            <button
              type="button"
              className="zu-viewer-nav"
              aria-label="Previous screenshot"
              onClick={() => move(-1)}
            >
              <ChevronLeft size={20} />
            </button>
          )}
          <div
            className={
              current?.landscape ? "zu-viewer-frame wide" : "zu-viewer-frame"
            }
          >
            <img
              key={src}
              decoding="async"
              src={src}
              alt={current?.title ?? "Release preview"}
            />
          </div>
          {i >= 0 && (
            <button
              type="button"
              className="zu-viewer-nav"
              aria-label="Next screenshot"
              onClick={() => move(1)}
            >
              <ChevronRight size={20} />
            </button>
          )}
        </div>

        <aside aria-live="polite" className="zu-viewer-info">
          <div className="zu-viewer-meta">
            {current && (
              <span className="zu-viewer-cat">{current.category}</span>
            )}
            {i >= 0 && (
              <span className="zu-viewer-count">
                {i + 1} / {n}
              </span>
            )}
          </div>
          <h3>{current?.title ?? "Release preview"}</h3>
          {current && <p className="zu-viewer-caption">{current.caption}</p>}
        </aside>
      </div>

      {i >= 0 && (
        <div
          className="zu-viewer-thumbs"
          role="group"
          aria-label="Switch screenshot"
        >
          {shots.map((shot, idx) => (
            <button
              key={shot.src}
              type="button"

              aria-current={idx === i}
              aria-label={shot.title}
              onClick={() => show(shot.src)}
            >
              <img
                decoding="async"
                loading="lazy"
                width={shot.landscape ? 97 : 20}
                height={44}
                src={preview(shot.src, true)}
                onError={(e) => fallback(e, shot.src)}
                alt=""
              />
            </button>
          ))}
        </div>
      )}
    </dialog>
  );
}

export default function AndroidUpdatesPage() {
  const latest = APP_UPDATE_POSTS[0];
  const [src, setSrc] = useState<string | null>(null);
  const [deepDim, setDeepDim] = useState(false);
  const [intro, setIntro] = useState(true);
  const collection = React.useRef<AppScreenshot[]>(APP_SCREENSHOTS);
  useEffect(() => {
    const releases = document.getElementById("releases");
    if (!releases) return;
    const dim = new IntersectionObserver(
      ([entry]) =>
        setDeepDim(entry.isIntersecting || entry.boundingClientRect.bottom < 0),
      { rootMargin: "0px 0px -35% 0px" },
    );
    dim.observe(releases);
    const reveal = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        reveal.unobserve(entry.target);
        if (
          entry.target.animate &&
          !matchMedia("(prefers-reduced-motion: reduce)").matches
        )
          entry.target.animate(
            [
              { opacity: 0.25, transform: "translateY(18px)" },
              { opacity: 1, transform: "translateY(0)" },
            ],
            { duration: 520, easing: "cubic-bezier(.2,.82,.25,1)" },
          );
      });
    });
    document
      .querySelectorAll(
        ".zu-content h2,.zu article,.zu #faq details,.zu footer",
      )
      .forEach((el) => reveal.observe(el));
    return () => {
      dim.disconnect();
      reveal.disconnect();
    };
  }, []);
  return (
    <div className="zu">
      {intro && (
        <div
          aria-hidden="true"
          className="zu-intro"
          onAnimationEnd={(e) => {
            if (e.target === e.currentTarget) setIntro(false);
          }}
        >
          <div>
            {[7.82, 24.171, 40.521, 57.227, 61.493, 77.962].map((left, i) => (
              <img
                key={i}
                alt=""
                src={`/assets/letters/letter_${i}.png`}
                style={{
                  left: left + "%",
                  top:
                    [24.609, 24.219, 23.828, 23.828, 24.609, 23.828][i] + "%",
                  width:
                    [15.166, 15.047, 14.81, 2.844, 15.047, 13.981][i] + "%",
                  animationDelay: i * 55 + "ms",
                }}
              />
            ))}
          </div>
        </div>
      )}
      <MeltGradientBackground className="zu-page-bg" />
      <SEO
        {...discoveryMetadata["/updates"]}
        keywords={[
          "zenify android app",
          "zenify updates",
          `zenify ${latest.version}`,
          "zenify apk changelog",
          "zenify screenshots",
          "ad-free music player android",
        ]}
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
      <Masthead />
      <div className="zu-below" data-deep-dim={deepDim}>
        <div className="zu-content">
          <Showcase
            blocked={!!src}
            open={(s, shots) => {
              collection.current = shots;
              setSrc(s.src);
            }}
          />
          <Releases
            show={(url) => {
              collection.current = APP_SCREENSHOTS;
              setSrc(url);
            }}
          />
          <section id="faq">
            <h2>FAQ</h2>
            <details>
              <summary>
                Which APK should I download?
                <Plus />
              </summary>
              <p>
                Download the ARM64 version for a 64-bit ARM phone. If you’re
                unsure, choose the universal APK in Updates.
              </p>
            </details>
            <details>
              <summary>
                How do I install Zenify?
                <Plus />
              </summary>
              <p>
                Open the{" "}
                <Link href="/download">Android installation guide</Link> for
                instructions and a QR code for your phone.
              </p>
            </details>
            <details>
              <summary>
                Do friends need an account to join a room?
                <Plus />
              </summary>
              <p>
                No. Share your Room Together code so friends can join and listen
                in sync.
              </p>
            </details>
          </section>
          <footer>
            <a
              className="zu-foot-logo"
              href="#zu-top"
              aria-label="Zenify, back to top"
            >
              <ZenifyLogo size={38} />
            </a>
            <Link href="/download">Download</Link>
            <Link href="/privacy">Privacy</Link>
            <Link href="/terms">Terms</Link>
            <a href="https://github.com/sponsors/hackerstudent29">
              Sponsor <ArrowUpRight size={15} />
            </a>
          </footer>
        </div>
      </div>
      {src && (
        <Viewer
          shots={collection.current}
          src={src}
          close={() => setSrc(null)}
          show={setSrc}
        />
      )}
    </div>
  );
}
