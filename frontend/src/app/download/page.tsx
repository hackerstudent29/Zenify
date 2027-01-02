"use client";

import React, { useEffect, useState } from "react";
import Link from "next/link";
import QRCode from "qrcode";
import { motion, MotionConfig } from "framer-motion";
import discoveryMetadata from "@/lib/discoveryMetadata.json";
import { APP_UPDATE_POSTS } from "@/data/androidUpdates";
import { SEO } from "@/components/shared/SEO";
import { cn } from "@/lib/utils";
import {
  Download,
  Smartphone,
  QrCode,
  ShieldCheck,
  Copy,
  Check,
  ChevronRight,
  Apple,
  Monitor,
  Users,
  Mic2,
  Sparkles,
  Sliders,
} from "lucide-react";

const SPRING = { type: "spring", stiffness: 420, damping: 36, mass: 0.7 } as const;

const GALLERY = [
  { src: "/images/app/previews/v11125_home.webp", label: "Home" },
  { src: "/images/app/previews/v11125_player_hurricane.webp", label: "Now Playing" },
  { src: "/images/app/previews/v11125_lyrics_peaches.webp", label: "Synced Lyrics" },
  { src: "/images/app/previews/v11125_artist_olivia.webp", label: "Artist Page" },
  { src: "/images/app/previews/v11125_chart_usa.webp", label: "Top Charts" },
  { src: "/images/app/previews/v11125_liquid_glass.webp", label: "Liquid Glass" },
  { src: "/images/app/previews/v11125_studio_fx.webp", label: "Studio FX" },
  { src: "/images/app/previews/v11125_sound_atlas.webp", label: "Sound Atlas" },
];

const HIGHLIGHTS = [
  {
    icon: Users,
    title: "Room Together & Live Voice",
    body: "Listen in real-time sync with up to 100 listeners, built-in voice chat, smart ducking, and shared queues.",
  },
  {
    icon: Mic2,
    title: "Synced Lyrics in 50+ Languages",
    body: "Word-by-word karaoke timing across selectable providers with native Tamil, Arabic, and SF Pro typography.",
  },
  {
    icon: Sliders,
    title: "Studio FX & Crossfade",
    body: "Native 3-band EQ, 8D spatial audio, and 20 adaptive DJ crossfade curves backed by Media3 ExoPlayer.",
  },
  {
    icon: Sparkles,
    title: "Liquid Glass Design",
    body: "Calm translucent surfaces, animated ArtMesh backdrops, and smooth 120Hz spring transitions in portrait and landscape.",
  },
];

const SPECS = [
  ["Identifier", "com.zenify.mobile"],
  ["Version", "1.11.26 (Build 2040) — December 21, 2026"],
  ["Package Format", "ARM64 APK (.apk) · Universal Multi-ABI Fallback"],
  ["File Size", "32.0 MB (ARM64) · 70.3 MB (Universal)"],
  ["ARM64 Filename", "zenify-v1.11.26.apk"],
  ["Universal Filename", "zenify-v1.11.26-universal.apk"],
  ["Compatibility", "Android 8.0 (API 26) or later"],
  ["Stack", "Flutter 3.44.2 · Dart 3.12.2 · Kotlin · Media3 ExoPlayer 1.9.2"],
  ["License", "MIT Open Source"],
];

export default function DownloadPage() {
  const [activeTab, setActiveTab] = useState<"android" | "ios" | "desktop">("android");
  const [copied, setCopied] = useState(false);
  const [absoluteDownloadUrl, setAbsoluteDownloadUrl] = useState(
    "https://listenzenify.vercel.app/downloads/zenify.apk"
  );
  const [qrDataUrl, setQrDataUrl] = useState<string>("");

  const latestRelease = APP_UPDATE_POSTS[0];
  const apkDownloadUrl = latestRelease.apkUrl;
  const universalApkDownloadUrl = latestRelease.universalApkUrl ?? latestRelease.apkUrl;

  useEffect(() => {
    setAbsoluteDownloadUrl(apkDownloadUrl);
    let cancelled = false;
    QRCode.toDataURL(apkDownloadUrl, {
      width: 240,
      margin: 1,
      errorCorrectionLevel: "M",
      color: { dark: "#ffffff", light: "#18181b" },
    })
      .then((url) => {
        if (!cancelled) setQrDataUrl(url);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [apkDownloadUrl]);

  const copyLink = () => {
    if (navigator?.clipboard) {
      navigator.clipboard.writeText(absoluteDownloadUrl);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    }
  };

  return (
    <MotionConfig reducedMotion="user">
      <div
        className="mx-auto min-h-screen w-full max-w-[1040px] px-5 pb-36 pt-20 text-[#F2F2F3] sm:px-8 md:pt-28"
        style={{ fontFamily: "var(--font-ui)", WebkitFontSmoothing: "antialiased" }}
      >
        <SEO
          {...discoveryMetadata["/download"]}
          path="/download"
          jsonLd={{
            "@context": "https://schema.org",
            "@graph": [
              {
                "@type": "MobileApplication",
                "@id": "https://listenzenify.vercel.app/download#mobile-app",
                name: "Zenify Music Player",
                operatingSystem: "Android",
                softwareVersion: "1.11.26",
                datePublished: "2026-12-21",
                dateModified: "2026-12-21",
                fileSize: "32.0 MB",
                applicationCategory: "MultimediaApplication",
                applicationSubCategory: "Music & Audio",
                downloadUrl: "https://listenzenify.vercel.app/downloads/zenify.apk",
                installUrl: "https://listenzenify.vercel.app/download",
                screenshot: "https://listenzenify.vercel.app/og-image.png",
                offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
                publisher: { "@id": "https://listenzenify.vercel.app/#organization" },
                releaseNotes:
                  "v1.11.26 (Build 2040): 2026, Daily Top 100 & City Charts with crisp square artwork and animated hero headers, Explicit (E) song badges across the app, redesigned dark glass Sign-In with stronger security, language-matched Home page, faster song switching, and smoother performance.",
                description:
                  "Free ad-free Android music and 4K video player (v1.11.26, Build 2040) with 320kbps streaming, 2026 & City Charts, Explicit (E) song badges, Room Together V2 & LiveKit voice chat, selectable synced lyrics providers, Sound Atlas (177 countries), 22+ adaptive crossfades, Offline local media tab, and native Studio FX DSP.",
              },
            ],
          }}
        />

        {/* ============================ Apple Developer Hero ============================ */}
        <header className="border-b border-white/[0.08] pb-12">
          <div className="grid grid-cols-1 items-center gap-10 md:grid-cols-12">
            <div className="space-y-5 md:col-span-8">
              <p className="text-[13px] font-medium text-white/50">Downloads</p>
              <h1 className="text-[36px] font-bold leading-[1.06] tracking-[-0.035em] text-white sm:text-[46px]">
                Zenify for Android
              </h1>
              <p className="max-w-xl text-[16px] leading-[1.5] text-white/60 sm:text-[17px]">
                Free, ad-free music and 4K video streaming with synced lyrics, Studio FX, and Room Together. Direct APK install — no store account required.
              </p>

              <div className="flex flex-wrap items-center gap-3 pt-2">
                <Link
                  href="/updates"
                  className="inline-flex h-11 cursor-pointer items-center gap-2 rounded-full bg-white px-6 text-[14px] font-semibold text-black transition-opacity hover:bg-white/90 active:scale-[0.98]"
                >
                  <Download className="h-4 w-4" strokeWidth={2.2} />
                  <span>Download APK</span>
                </Link>
                <Link
                  href="/updates"
                  className="inline-flex h-11 items-center gap-1 px-3 text-[14px] font-medium text-white/80 transition-colors hover:text-white"
                >
                  <span>View Release Notes</span>
                  <ChevronRight className="h-4 w-4 text-white/45" />
                </Link>
              </div>

              <div className="flex flex-wrap items-center gap-x-4 gap-y-1.5 pt-2 text-[12.5px] text-white/45">
                <span className="inline-flex items-center gap-1.5 text-[#30d158]">
                  <ShieldCheck className="h-4 w-4" />
                  <span>Ad-free &amp; open source</span>
                </span>
                <span className="text-white/20">·</span>
                <span>v1.11.26 (Build 2040)</span>
                <span className="text-white/20">·</span>
                <span>Android 8.0+</span>
              </div>
            </div>

            {/* Minimal QR Panel */}
            <div className="flex flex-col items-start md:col-span-4 md:items-end">
              <div className="flex flex-col items-center rounded-2xl border border-white/[0.08] bg-white/[0.03] p-5">
                <div className="flex h-36 w-36 items-center justify-center overflow-hidden rounded-xl bg-[#18181b] p-2.5 ring-1 ring-inset ring-white/[0.08]">
                  {qrDataUrl ? (
                    <img
                      src={qrDataUrl}
                      alt="Scan QR code to download Zenify APK"
                      className="h-full w-full rounded-md object-contain"
                    />
                  ) : (
                    <QrCode className="h-10 w-10 animate-pulse text-white/30" />
                  )}
                </div>
                <p className="mt-3 text-[12px] font-medium text-white/75">Scan to download</p>
                <button
                  type="button"
                  onClick={copyLink}
                  className="mt-2 inline-flex cursor-pointer items-center gap-1.5 rounded-full bg-white/[0.07] px-3 py-1 text-[11.5px] font-medium text-white/75 transition-colors hover:bg-white/[0.12] hover:text-white"
                >
                  {copied ? <Check className="h-3 w-3 text-[#30d158]" /> : <Copy className="h-3 w-3" />}
                  <span>{copied ? "Copied" : "Copy link"}</span>
                </button>
              </div>
            </div>
          </div>
        </header>

        {/* ============================ Available Builds Ledger ============================ */}
        <section className="py-12">
          <h2 className="mb-4 text-[21px] font-semibold tracking-[-0.025em] text-white">
            Available Builds
          </h2>
          <div className="divide-y divide-white/[0.08] border-y border-white/[0.08]">
            {[
              {
                name: "Zenify for Android (ARM64)",
                tag: "Recommended",
                meta: "v1.11.26 · Build 2040 · Android 8.0 or later",
                size: latestRelease.arm64Size || "32.0 MB",
                href: apkDownloadUrl,
              },
              {
                name: "Zenify for Android (Universal)",
                tag: "All ABIs",
                meta: "Multi-architecture fallback for older or 32-bit devices",
                size: latestRelease.universalSize || "70.3 MB",
                href: universalApkDownloadUrl,
              },
            ].map((build) => (
              <div
                key={build.name}
                className="flex flex-col justify-between gap-4 py-5 sm:flex-row sm:items-center"
              >
                <div className="min-w-0">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-[15px] font-semibold text-white">{build.name}</span>
                    <span className="rounded-full bg-white/[0.07] px-2 py-0.5 text-[11px] font-medium text-white/70">
                      {build.tag}
                    </span>
                  </div>
                  <p className="mt-1 text-[13px] text-white/45">{build.meta}</p>
                </div>

                <div className="flex shrink-0 items-center gap-4">
                  <span className="text-[13px] tabular-nums text-white/55">{build.size}</span>
                  <Link
                    href="/updates"
                    className="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-full bg-white/[0.09] px-4 text-[12.5px] font-medium text-white ring-1 ring-inset ring-white/[0.08] transition-colors hover:bg-white hover:text-black"
                  >
                    <Download className="h-3.5 w-3.5" />
                    <span>Download</span>
                  </Link>
                </div>
              </div>
            ))}
          </div>
        </section>

        {/* ============================ Installation Guide ============================ */}
        <section className="py-12">
          <div className="flex flex-col gap-4 border-b border-white/[0.08] pb-0 sm:flex-row sm:items-end sm:justify-between">
            <h2 className="pb-3 text-[21px] font-semibold tracking-[-0.025em] text-white">
              Installation
            </h2>
            <nav aria-label="Platform instructions" className="flex items-center gap-1">
              {[
                { id: "android" as const, label: "Android", icon: Smartphone },
                { id: "ios" as const, label: "iPhone & iPad", icon: Apple },
                { id: "desktop" as const, label: "Desktop", icon: Monitor },
              ].map((t) => {
                const active = activeTab === t.id;
                const Icon = t.icon;
                return (
                  <button
                    key={t.id}
                    type="button"
                    onClick={() => setActiveTab(t.id)}
                    className={cn(
                      "relative flex cursor-pointer items-center gap-1.5 px-3.5 py-3 text-[13px] font-medium transition-colors",
                      active ? "text-white" : "text-white/45 hover:text-white/80"
                    )}
                  >
                    <Icon className="h-3.5 w-3.5" strokeWidth={1.85} />
                    <span>{t.label}</span>
                    {active && (
                      <motion.span
                        layoutId="download-tab-underline"
                        transition={SPRING}
                        className="absolute inset-x-2 -bottom-px h-[2px] rounded-full bg-white"
                      />
                    )}
                  </button>
                );
              })}
            </nav>
          </div>

          <div className="divide-y divide-white/[0.07]">
            {(activeTab === "android"
              ? [
                  ["01", "Download APK", "Tap Download APK above to save zenify-v1.11.26.apk directly to your device."],
                  ["02", "Allow Installation", "Open the file. If prompted, enable Install unknown apps for your browser in Android Settings."],
                  ["03", "Open Zenify", "Tap Install and launch Zenify from your home screen. Future updates notify you inside the app."],
                ]
              : activeTab === "ios"
              ? [
                  ["01", "Open in Safari", "Navigate to listenzenify.vercel.app using Safari on your iPhone or iPad."],
                  ["02", "Tap Share", "Tap the Share icon at the bottom of Safari's toolbar."],
                  ["03", "Add to Home Screen", "Select Add to Home Screen, then tap Add to run Zenify as a standalone web app."],
                ]
              : [
                  ["01", "Open in Chrome, Edge, or Brave", "Visit listenzenify.vercel.app on Windows, macOS, or Linux."],
                  ["02", "Install Web App", "Click the install icon on the right side of the address bar to launch Zenify in its own window with media-key support."],
                ]
            ).map(([num, title, desc]) => (
              <div key={num} className="grid grid-cols-1 gap-2 py-5 sm:grid-cols-12 sm:items-baseline sm:gap-6">
                <div className="flex items-baseline gap-3 sm:col-span-4">
                  <span className="font-mono text-[12px] text-white/35">{num}</span>
                  <h3 className="text-[14.5px] font-semibold text-white">{title}</h3>
                </div>
                <p className="text-[13.5px] leading-relaxed text-white/55 sm:col-span-8">{desc}</p>
              </div>
            ))}
          </div>
        </section>

        {/* ============================ Highlights ============================ */}
        <section className="py-12">
          <h2 className="mb-6 text-[21px] font-semibold tracking-[-0.025em] text-white">
            Highlights
          </h2>
          <div className="grid grid-cols-1 gap-x-10 gap-y-8 border-t border-white/[0.08] pt-8 sm:grid-cols-2">
            {HIGHLIGHTS.map((h) => (
              <div key={h.title} className="space-y-2">
                <div className="flex items-center gap-2 text-white">
                  <h.icon className="h-4 w-4 text-[#fa233b]" strokeWidth={1.8} />
                  <h3 className="text-[15px] font-semibold tracking-[-0.015em]">{h.title}</h3>
                </div>
                <p className="text-[13.5px] leading-relaxed text-white/55">{h.body}</p>
              </div>
            ))}
          </div>
        </section>

        {/* ============================ Showcase & Gallery ============================ */}
        <section id="showcase-video" className="scroll-mt-24 py-12">
          <div className="mb-6 flex items-baseline justify-between gap-4">
            <h2 className="text-[21px] font-semibold tracking-[-0.025em] text-white">
              Preview
            </h2>
            <Link
              href="/updates#screenshots"
              className="inline-flex items-center gap-1 text-[13px] font-medium text-white/65 transition-colors hover:text-white"
            >
              <span>All 21 screenshots</span>
              <ChevronRight className="h-3.5 w-3.5" />
            </Link>
          </div>

          <div className="flex justify-center overflow-hidden rounded-2xl border border-white/[0.08] bg-black p-2 sm:p-4">
            <video
              src="/videos/zenify-showcase.mp4"
              controls
              preload="none"
              muted
              loop
              playsInline
              poster="/images/app/previews/v11125_player_hurricane.webp"
              className="max-h-[78vh] w-auto max-w-full rounded-xl bg-black object-contain"
            />
          </div>

          <div className="mt-6 grid grid-cols-2 gap-3 sm:grid-cols-4">
            {GALLERY.map((shot) => (
              <Link
                key={shot.src}
                href="/updates#screenshots"
                className="group overflow-hidden rounded-xl border border-white/[0.07] bg-white/[0.02] transition-colors hover:border-white/[0.18]"
              >
                <img
                  src={shot.src}
                  alt={shot.label}
                  loading="lazy"
                  decoding="async"
                  className="h-auto w-full object-cover"
                />
                <div className="truncate px-3 py-2 text-[12px] font-medium text-white/65 transition-colors group-hover:text-white">
                  {shot.label}
                </div>
              </Link>
            ))}
          </div>
        </section>

        {/* ============================ Technical Specifications ============================ */}
        <section className="py-12">
          <h2 className="mb-4 text-[21px] font-semibold tracking-[-0.025em] text-white">
            Specifications
          </h2>
          <dl className="divide-y divide-white/[0.07] border-y border-white/[0.08]">
            {SPECS.map(([label, value]) => (
              <div
                key={label}
                className="grid grid-cols-1 gap-1 py-3.5 sm:grid-cols-12 sm:gap-6"
              >
                <dt className="text-[13px] font-medium text-white/45 sm:col-span-4">{label}</dt>
                <dd className="text-[13px] text-white/85 sm:col-span-8">{value}</dd>
              </div>
            ))}
          </dl>
        </section>

        {/* ============================ Footer Callout ============================ */}
        <footer className="mt-6 flex flex-col items-start justify-between gap-5 border-t border-white/[0.08] pt-10 sm:flex-row sm:items-center">
          <div className="space-y-1">
            <h2 className="text-[16px] font-semibold text-white">
              Built independently by one student
            </h2>
            <p className="max-w-lg text-[13px] leading-relaxed text-white/50">
              Zenify is solo-built and ad-free. Sponsorships help cover servers, development, and college studies.
            </p>
          </div>
          <a
            href="https://github.com/sponsors/hackerstudent29"
            target="_blank"
            rel="noreferrer"
            className="inline-flex h-9 shrink-0 cursor-pointer items-center gap-2 rounded-full bg-white/[0.08] px-5 text-[13px] font-medium text-white ring-1 ring-inset ring-white/[0.1] transition-colors hover:bg-white/[0.14]"
          >
            <span>Sponsor on GitHub</span>
            <ChevronRight className="h-3.5 w-3.5 text-white/45" />
          </a>
        </footer>
      </div>
    </MotionConfig>
  );
}
