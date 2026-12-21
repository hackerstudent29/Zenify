"use client";

import React, { useEffect, useState } from "react";
import Link from "next/link";
import QRCode from "qrcode";
import { motion, MotionConfig } from "framer-motion";
import discoveryMetadata from "@/lib/discoveryMetadata.json";
import { APP_UPDATE_POSTS } from "@/data/androidUpdates";
import { SEO } from "@/components/shared/SEO";
import { PageHeader, Section, stagger, rise } from "@/components/shared/PageChrome";
import {
  Download,
  Smartphone,
  QrCode,
  ShieldCheck,
  CheckCircle2,
  Sparkles,
  Headphones,
  Music,
  Radio,
  Sliders,
  Mic2,
  HardDrive,
  Apple,
  Monitor,
  Copy,
  Check,
  Users
} from "lucide-react";

export default function DownloadPage() {
  const [activeTab, setActiveTab] = useState<"android" | "ios" | "desktop">("android");
  const [copied, setCopied] = useState(false);
  const [absoluteDownloadUrl, setAbsoluteDownloadUrl] = useState(
    "https://listenzenify.vercel.app/downloads/zenify.apk"
  );
  const [qrDataUrl, setQrDataUrl] = useState<string>("");

  const latestRelease = APP_UPDATE_POSTS[0];
  const apkDownloadUrl = latestRelease.apkUrl;
  const universalApkDownloadUrl =
    latestRelease.universalApkUrl ?? latestRelease.apkUrl;

  useEffect(() => {
    const resolved = apkDownloadUrl;
    setAbsoluteDownloadUrl(resolved);
    let cancelled = false;
    QRCode.toDataURL(resolved, {
      width: 240,
      margin: 1,
      errorCorrectionLevel: "M",
      color: {
        dark: "#ffffff",
        light: "#18181b",
      },
    })
      .then((url) => {
        if (!cancelled) setQrDataUrl(url);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, []);

  const copyLink = () => {
    if (navigator?.clipboard) {
      navigator.clipboard.writeText(absoluteDownloadUrl);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    }
  };

  return (
    <MotionConfig reducedMotion="user">
      <div className="min-h-screen w-full bg-[#030303] pt-24 sm:pt-28 md:pt-32 pb-40 font-sans text-[#F2F2F3] selection:bg-white/15">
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
                featureList: [
                  "Pristine 320kbps Clean CDN Audio",
                  "2026 Top Charts, Daily Top 100 & City Charts with Crisp Artwork",
                  "Sound Atlas Interactive Map (177 Countries, 76 Cities, 11 Live Country Charts)",
                  "16:9 4K Music Video Theater with Background Play & Offline .mp4 Downloads",
                  "20 DJ Crossfade Styles (1s-12s Configurable)",
                  "Word-by-Word Synced & Stationary Plain Lyrics in 50+ Languages",
                  "Explicit (E) Content Labels Across Player, Queue, Search & Library",
                  "Native Studio FX 3-Band EQ & 8D Spatial Audio",
                  "Room Together Live Synced Listening (Up to 100 Listeners)",
                  "Replay & Insights (27 Metrics), 16 Story Templates, Song Credits & Pure OLED Mode",
                ],
                description:
                  "Free ad-free Android music and 4K video player (v1.11.26, Build 2040) with 320kbps streaming, 2026 & City Charts, Explicit (E) song badges, Room Together V2 & LiveKit voice chat, selectable synced lyrics providers, Sound Atlas (177 countries), 22+ adaptive crossfades, Offline local media tab, and native Studio FX DSP.",
              },
              {
                "@type": "HowTo",
                "@id": "https://listenzenify.vercel.app/download#install-android",
                name: "How to Install Zenify v1.11.26 on Android",
                totalTime: "PT2M",
                step: [
                  { "@type": "HowToStep", position: 1, name: "Download the Zenify APK", text: "Download zenify-v1.11.26.apk or the Universal APK from listenzenify.vercel.app/download." },
                  { "@type": "HowToStep", position: 2, name: "Open APK in Chrome or Files", text: "Tap the completed APK file in your Android notification shade or Downloads folder." },
                  { "@type": "HowToStep", position: 3, name: "Allow Unknown Apps for Installer", text: "Grant Allow from this source if Android prompts during your first sideload installation." },
                  { "@type": "HowToStep", position: 4, name: "Install and Launch Zenify", text: "Tap Install and open Zenify (com.zenify.mobile) to stream ad-free music globally." },
                ],
              },
              {
                "@type": "BreadcrumbList",
                itemListElement: [
                  { "@type": "ListItem", position: 1, name: "Home", item: "https://listenzenify.vercel.app/" },
                  { "@type": "ListItem", position: 2, name: "Download", item: "https://listenzenify.vercel.app/download" },
                ],
              },
            ],
          }}
        />

        <PageHeader title="Download Zenify for Android" />

        <motion.main
          variants={stagger}
          initial="hidden"
          animate="show"
          className="mx-auto max-w-4xl px-5 pt-4 md:pt-8"
        >
          {/* Top Badge & Hero */}
          <motion.div variants={rise} className="space-y-4">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-brand/10 border border-brand/20 text-brand text-[11px] font-bold uppercase tracking-wider">
              <Sparkles size={13} className="text-brand" />
              <span>Mobile Release v1.11.26 Available</span>
            </div>

            <h1 className="text-3xl sm:text-4xl md:text-5xl font-black font-sans uppercase tracking-tight text-white leading-tight">
              Get Zenify on Your Phone
            </h1>

            <p className="text-base sm:text-lg text-zinc-400 font-medium leading-relaxed max-w-2xl">
              Experience ad-free, studio-grade music streaming anywhere. Listen to pristine 320kbps Akamai CDN audio, sing along with live syllable-synced lyrics, and sculpt your sound with hardware-accelerated studio FX.
            </p>
          </motion.div>

          {/* Primary Action Hero Block */}
          <motion.div
            variants={rise}
            className="mt-10 rounded-2xl bg-zinc-900/60 border border-white/10 p-6 sm:p-8 backdrop-blur-xl relative overflow-hidden shadow-2xl"
          >
            <div className="absolute -right-20 -bottom-20 w-80 h-80 rounded-full bg-brand/10 blur-3xl pointer-events-none" />

            <div className="grid grid-cols-1 md:grid-cols-12 gap-8 items-center">
              {/* Left Column: Download Controls */}
              <div className="md:col-span-7 space-y-6">
                <div className="space-y-2">
                  <div className="flex items-center gap-2 text-brand text-xs font-bold uppercase tracking-widest">
                    <Smartphone size={16} />
                    <span>Android Application Package (APK)</span>
                  </div>
                  <h2 className="text-2xl font-bold text-white tracking-tight">
                    Zenify for Android
                  </h2>
                  <p className="text-zinc-400 text-sm leading-relaxed">
                    Direct installation package. No app store account required, no trackers, and zero audio advertisements.
                  </p>
                </div>

                {/* Primary Download Buttons */}
                <div className="flex flex-wrap items-stretch sm:items-center gap-3 pt-2">
                  <a
                    href={apkDownloadUrl}
                    target="_blank"
                    rel="noreferrer"
                    className="h-12 px-6 rounded-xl bg-zinc-900 hover:bg-zinc-800 border border-white/10 text-brand text-xs font-bold uppercase tracking-widest transition-all active:scale-95 flex items-center justify-center gap-3 cursor-pointer shadow-lg hover:border-brand/40"
                  >
                    <Download size={18} className="text-brand shrink-0" />
                    <span>Download APK ({latestRelease.arm64Size || "32.0 MB"})</span>
                  </a>

                  <a
                    href={universalApkDownloadUrl}
                    target="_blank"
                    rel="noreferrer"
                    className="h-12 px-5 rounded-xl bg-white/5 hover:bg-white/10 border border-white/10 text-white/90 text-xs font-semibold tracking-wider transition-all active:scale-95 flex items-center justify-center gap-2 cursor-pointer"
                  >
                    <Download size={15} className="text-zinc-400" />
                    <span>Universal ({latestRelease.universalSize || "70.3 MB"})</span>
                  </a>

                  <Link
                    href="/updates"
                    className="h-12 px-5 rounded-xl bg-white/5 hover:bg-white/10 border border-white/10 text-white/90 text-xs font-semibold tracking-wider transition-all active:scale-95 flex items-center justify-center gap-2 cursor-pointer"
                  >
                    <Sparkles size={15} className="text-brand" />
                    <span>Updates &amp; Gallery</span>
                  </Link>
                </div>

                {/* Package Quick Specs */}
                <div className="grid grid-cols-2 sm:grid-cols-3 gap-3 pt-2 text-[11px] text-zinc-400">
                  <div className="flex flex-col">
                    <span className="text-zinc-500 uppercase font-bold tracking-wider text-[9px]">Version</span>
                    <span className="text-white font-medium">v1.11.26 (Build 2040)</span>
                  </div>
                  <div className="flex flex-col">
                    <span className="text-zinc-500 uppercase font-bold tracking-wider text-[9px]">Package Size</span>
                    <span className="text-white font-medium">32.0 MB (ARM64)</span>
                  </div>
                  <div className="flex flex-col">
                    <span className="text-zinc-500 uppercase font-bold tracking-wider text-[9px]">Compatibility</span>
                    <span className="text-white font-medium">Android 8.0+</span>
                  </div>
                </div>

                <div className="flex items-center gap-2 text-xs text-zinc-500">
                  <ShieldCheck size={16} className="text-emerald-400 shrink-0" />
                  <span>Clean package: Verified ad-free, spyware-free & open-source</span>
                </div>
              </div>

              {/* Right Column: Scan to Download QR Code */}
              <div className="md:col-span-5 flex flex-col items-center justify-center text-center p-6 rounded-xl bg-black/40 border border-white/5">
                <div className="relative group">
                  <div className="w-48 h-48 rounded-xl bg-zinc-900 border border-white/10 flex items-center justify-center p-3 shadow-inner overflow-hidden">
                    {qrDataUrl ? (
                      <img
                        src={qrDataUrl}
                        alt="Scan QR code with phone camera to download Zenify APK"
                        className="w-full h-full object-contain rounded-lg"
                      />
                    ) : (
                      <QrCode size={48} className="text-zinc-600 animate-pulse" />
                    )}
                  </div>
                  <div className="absolute inset-0 rounded-xl ring-1 ring-inset ring-brand/30 pointer-events-none" />
                </div>

                <div className="mt-4 space-y-1">
                  <div className="flex items-center justify-center gap-1.5 text-xs font-bold text-white uppercase tracking-wider">
                    <QrCode size={14} className="text-brand" />
                    <span>Scan with Phone Camera</span>
                  </div>
                  <p className="text-[11px] text-zinc-400 max-w-[200px] leading-tight">
                    Point your camera at this QR code to download the APK directly to your phone.
                  </p>
                </div>

                <button
                  type="button"
                  onClick={copyLink}
                  className="mt-3 inline-flex items-center gap-1.5 px-3 py-1 rounded-lg bg-white/5 hover:bg-white/10 border border-white/10 text-[11px] text-zinc-300 transition-colors cursor-pointer"
                >
                  {copied ? <Check size={12} className="text-emerald-400" /> : <Copy size={12} />}
                  <span>{copied ? "Link Copied!" : "Copy APK Link"}</span>
                </button>
              </div>
            </div>
          </motion.div>

          {/* Installation Guides by Platform */}
          <Section title="Installation Instructions">
            {/* Platform Selector Tabs */}
            <div className="flex items-center gap-2 py-4 border-b border-white/[0.08]">
              <button
                type="button"
                onClick={() => setActiveTab("android")}
                className={`h-9 px-4 rounded-xl text-xs font-bold uppercase tracking-wider transition-all flex items-center gap-2 cursor-pointer ${activeTab === "android"
                  ? "bg-brand text-white shadow-md shadow-brand/20"
                  : "bg-white/5 hover:bg-white/10 text-zinc-400 hover:text-white border border-white/5"
                  }`}
              >
                <Smartphone size={14} />
                <span>Android (APK)</span>
              </button>

              <button
                type="button"
                onClick={() => setActiveTab("ios")}
                className={`h-9 px-4 rounded-xl text-xs font-bold uppercase tracking-wider transition-all flex items-center gap-2 cursor-pointer ${activeTab === "ios"
                  ? "bg-brand text-white shadow-md shadow-brand/20"
                  : "bg-white/5 hover:bg-white/10 text-zinc-400 hover:text-white border border-white/5"
                  }`}
              >
                <Apple size={14} />
                <span>iPhone / iPad (PWA)</span>
              </button>

              <button
                type="button"
                onClick={() => setActiveTab("desktop")}
                className={`h-9 px-4 rounded-xl text-xs font-bold uppercase tracking-wider transition-all flex items-center gap-2 cursor-pointer ${activeTab === "desktop"
                  ? "bg-brand text-white shadow-md shadow-brand/20"
                  : "bg-white/5 hover:bg-white/10 text-zinc-400 hover:text-white border border-white/5"
                  }`}
              >
                <Monitor size={14} />
                <span>Desktop App</span>
              </button>
            </div>

            {/* Tab 1: Android APK Step-by-Step */}
            {activeTab === "android" && (
              <div className="divide-y divide-white/[0.08]">
                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">1</span>
                      <span>Download APK</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Save Package</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Tap <strong className="text-white">Download APK</strong> or scan the QR code with your phone camera. If Google Chrome displays a message stating <em className="text-zinc-300">"File might be harmful"</em>, tap <strong className="text-white">Download anyway</strong>. This is standard Android security verification for apps installed outside the Google Play Store.
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">2</span>
                      <span>Open File</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Notification or Files</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Once the 32.0 MB download completes, tap <strong className="text-white">Open</strong> from your notification drawer, or launch your phone&apos;s <strong className="text-white">Files</strong> / <strong className="text-white">Downloads</strong> application and tap <code className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">zenify.apk</code>.
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">3</span>
                      <span>Permission</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Allow Unknown Apps</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    If prompted with <em className="text-zinc-300">"For your security, your phone is not allowed to install unknown apps from this source"</em>, tap <strong className="text-white">Settings</strong> and toggle on <strong className="text-white">Allow from this source</strong> for your browser or file manager.
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">4</span>
                      <span>Install & Enjoy</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Launch Zenify</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Tap <strong className="text-white">Install</strong>. In a few seconds, installation will complete. Tap <strong className="text-white">Open</strong> to begin streaming high-fidelity audio with synced lyrics, background playback, and studio EQ!
                  </p>
                </div>
              </div>
            )}

            {/* Tab 2: iPhone / iPad PWA */}
            {activeTab === "ios" && (
              <div className="divide-y divide-white/[0.08]">
                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">1</span>
                      <span>Open Safari</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Visit Zenify</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Open <strong className="text-white">Safari</strong> on your iPhone or iPad and navigate to <code className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">listenzenify.vercel.app</code>.
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">2</span>
                      <span>Share Menu</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Tap Share</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Tap the <strong className="text-white">Share</strong> icon at the bottom of the Safari toolbar (the square with an arrow pointing upward).
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">3</span>
                      <span>Add to Home Screen</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Install Icon</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Scroll down the share sheet and tap <strong className="text-white">Add to Home Screen</strong>, then tap <strong className="text-white">Add</strong> in the top right corner. Zenify is now installed on your home screen with a standalone app frame and lock-screen playback controls!
                  </p>
                </div>
              </div>
            )}

            {/* Tab 3: Desktop PWA */}
            {activeTab === "desktop" && (
              <div className="divide-y divide-white/[0.08]">
                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">1</span>
                      <span>Browser Prompt</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Address Bar Icon</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Open Zenify in Google Chrome, Microsoft Edge, or Brave on Windows, macOS, or Linux. Look for the <strong className="text-white">Install</strong> button (computer screen with a down arrow) on the right side of the URL bar.
                  </p>
                </div>

                <div className="grid gap-2 py-5 sm:grid-cols-[13rem_1fr] sm:gap-8 items-start">
                  <div>
                    <div className="flex items-center gap-2 text-brand font-bold text-xs uppercase tracking-wider">
                      <span className="w-5 h-5 rounded-full bg-brand/20 flex items-center justify-center text-[10px]">2</span>
                      <span>Install App</span>
                    </div>
                    <h3 className="text-base font-semibold text-white mt-1">Native Window</h3>
                  </div>
                  <p className="text-[14px] leading-relaxed text-zinc-400">
                    Click <strong className="text-white">Install</strong>. Zenify opens immediately in its own borderless window, fully integrated with your operating system's media keys (<kbd className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">Play/Pause</kbd>, <kbd className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">Next</kbd>, <kbd className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">Previous</kbd>) and spotlight search (<kbd className="px-1.5 py-0.5 rounded bg-white/10 text-white text-xs">Ctrl + K</kbd>).
                  </p>
                </div>
              </div>
            )}
          </Section>

          {/* Core Mobile Features */}
          <Section title="Why Listen with Zenify Mobile">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-6 py-4">
              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <Users size={18} />
                  <span>Room Together V2 &amp; Live Voice</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Full 8-screen social listening experience with crystal-clear Hi-Fi voice chat, smart voice ducking, Pass the AUX, DJ Battle, Group Blend, and Room Wrapped.
                </p>
              </div>

              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <Mic2 size={18} />
                  <span>Selectable Synced Lyrics (50+ Languages)</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Word-by-word karaoke highlighting with 7 selectable lyrics sources right from the player menu, plus crisp Tamil Sangam, Arabic, and SF Pro typography.
                </p>
              </div>

              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <Sparkles size={18} />
                  <span>Liquid Glass &amp; Animated Banners</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Animated Apple Music motion video banners on Artist pages, Ambient Color default backdrops, custom Liquid Glass presets, and Cloud Settings Sync across logins.
                </p>
              </div>

              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <Sliders size={18} />
                  <span>Studio FX &amp; 22+ Adaptive Crossfades</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Real-time 3-band EQ, 8D spatial audio, Night Mode, and 22+ DJ transition curves with live curve previews in Settings.
                </p>
              </div>

              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <HardDrive size={18} />
                  <span>Radio &amp; Offline Device Library</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Play your local phone songs and videos with automatic cover artwork extraction, isolated Offline Favourites, and zero internet usage.
                </p>
              </div>

              <div className="p-5 rounded-xl bg-white/[0.03] border border-white/[0.06] space-y-2">
                <div className="flex items-center gap-2.5 text-brand font-bold text-sm">
                  <Radio size={18} />
                  <span>Sound Atlas &amp; 4K Video Theater</span>
                </div>
                <p className="text-xs text-zinc-400 leading-relaxed">
                  Explore trending music across 177 countries and 76 global cities, and switch effortlessly between 320kbps audio and 16:9 music videos.
                </p>
              </div>
            </div>
          </Section>

          {/* v1.11.25 Showcase Video & Screenshots */}
          <div id="showcase-video" className="scroll-mt-24">
            <Section title="Zenify v1.11.26 in Action">
              <div className="space-y-6 pt-4">
                <div className="rounded-2xl overflow-hidden border border-white/10 bg-black/80 shadow-2xl p-2 sm:p-4 flex justify-center">
                  <video
                    src="/videos/zenify-showcase.mp4"
                    controls
                    autoPlay
                    muted
                    loop
                    playsInline
                    poster="/images/app/v11125_player_hurricane.jpg"
                    className="w-auto max-w-full max-h-[82vh] rounded-xl object-contain bg-black"
                  />
                </div>

                <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                  {[
                    { src: "/images/app/v11125_home.jpg", label: "Redesigned Home" },
                    { src: "/images/app/v11125_player_hurricane.jpg", label: "Now Playing" },
                    { src: "/images/app/v11125_lyrics_peaches.jpg", label: "Synced Lyrics" },
                    { src: "/images/app/v11125_artist_olivia.jpg", label: "Artist View" },
                    { src: "/images/app/v11125_chart_usa.jpg", label: "Top Charts" },
                    { src: "/images/app/v11125_liquid_glass.jpg", label: "Liquid Glass" },
                    { src: "/images/app/v11125_studio_fx.jpg", label: "Studio FX" },
                    { src: "/images/app/v11125_sound_atlas.jpg", label: "Sound Atlas" },
                  ].map((shot) => (
                    <Link
                      key={shot.src}
                      href="/updates#screenshots"
                      className="group rounded-xl overflow-hidden border border-white/10 bg-zinc-900/50 hover:border-brand/40 transition-colors"
                    >
                      <img
                        src={shot.src}
                        alt={shot.label}
                        loading="lazy"
                        className="w-full h-auto object-cover"
                      />
                      <div className="px-2.5 py-2 text-[11px] font-medium text-zinc-300 group-hover:text-white truncate">
                        {shot.label}
                      </div>
                    </Link>
                  ))}
                </div>

                <div className="flex justify-center pt-1">
                  <Link
                    href="/updates#screenshots"
                    className="h-10 px-5 rounded-xl bg-zinc-900 hover:bg-zinc-800 border border-white/10 text-brand text-[11px] font-bold uppercase tracking-widest transition-all active:scale-95 inline-flex items-center justify-center gap-2"
                  >
                    <span>See All 21 Screenshots</span>
                  </Link>
                </div>
              </div>
            </Section>
          </div>

          {/* Technical Specifications Table */}
          <Section title="Technical Package Information">
            <div className="divide-y divide-white/[0.08] text-xs">
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Application Identifier</span>
                <span className="text-white font-mono">com.zenify.mobile</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Release Version</span>
                <span className="text-white">v1.11.26 (Build 2040) — December 21, 2026</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Package Format</span>
                <span className="text-white">Optimized ARM64 APK (.apk) • Universal Multi-ABI Fallback</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">File Size</span>
                <span className="text-white">32.0 MB (ARM64) • 70.3 MB (Universal)</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">ARM64 Package</span>
                <span className="text-white font-mono text-[11px] break-all">zenify-v1.11.26.apk</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Universal Package</span>
                <span className="text-white font-mono text-[11px] break-all">zenify-v1.11.26-universal.apk</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Minimum Operating System</span>
                <span className="text-white">Android 8.0 (API Level 26) or later</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">Engine & Architecture</span>
                <span className="text-white">Flutter 3.44.2 • Dart 3.12.2 • Kotlin • AndroidX Media3 ExoPlayer 1.9.2</span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">What&apos;s Included in v1.11.26</span>
                <span className="text-zinc-300 leading-relaxed">
                  Room Together V2 (8-screen social listening experience) with crystal-clear Live Voice Chat, animated Artist video banners, redesigned Home, Charts, Library, Radio &amp; Playlists, selectable synced lyrics sources, Ambient Color default backgrounds, smoother Liquid Glass, Cloud Settings Sync across logins, and a clean cache reset.
                </span>
              </div>
              <div className="grid py-3 sm:grid-cols-[13rem_1fr] sm:gap-8">
                <span className="text-zinc-500 font-medium">License</span>
                <span className="text-white">MIT Open Source License</span>
              </div>
            </div>
          </Section>

          {/* Solo Student Developer & Sponsor Callout */}
          <motion.div
            variants={rise}
            className="mt-16 text-center space-y-4 p-8 rounded-2xl bg-zinc-900/40 border border-white/5"
          >
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-rose-500/10 border border-rose-500/25 text-rose-300 text-[11px] font-bold uppercase tracking-wider">
              <span>Built by One Student · 10+ Months (Feb–Dec 2026)</span>
            </div>
            <h2 className="text-xl sm:text-2xl font-bold text-white tracking-tight">
              Help Keep Zenify Alive &amp; Ad-Free
            </h2>
            <p className="text-xs sm:text-sm text-zinc-400 max-w-xl mx-auto leading-relaxed">
              Zenify is solo-developed by one student (Ramanathan S) balancing college studies and late-night engineering for over 10 months. If Zenify brings you joy, even the smallest sponsorship genuinely helps keep Zenify running, covers server maintenance, supports my education, and helps me buy a better laptop.
            </p>
            <div className="pt-2 flex flex-wrap justify-center gap-3">
              <a
                href={apkDownloadUrl}
                target="_blank"
                rel="noreferrer"
                className="h-11 px-6 rounded-xl bg-zinc-900 hover:bg-zinc-800 border border-white/10 text-brand text-xs font-bold uppercase tracking-widest transition-all active:scale-95 flex items-center justify-center gap-2 cursor-pointer shadow-md"
              >
                <Download size={16} className="text-brand" />
                <span>Download Zenify APK ({latestRelease.version})</span>
              </a>
              <a
                href="https://github.com/sponsors/hackerstudent29"
                target="_blank"
                rel="noreferrer"
                className="h-11 px-6 rounded-xl bg-rose-500/15 hover:bg-rose-500/25 border border-rose-500/40 text-rose-200 text-xs font-bold uppercase tracking-widest transition-all active:scale-95 flex items-center justify-center gap-2 cursor-pointer"
              >
                <Sparkles size={15} className="text-rose-400" />
                <span>Sponsor Me on GitHub</span>
              </a>
            </div>
          </motion.div>
        </motion.main>
      </div>
    </MotionConfig>
  );
}

