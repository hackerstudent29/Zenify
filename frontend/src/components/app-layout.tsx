"use client";

import { getTrackCover } from "@/lib/utils";
import { SleepTimerSheet } from "@/components/player/SleepTimerSheet";
import { CarModeView } from "@/components/player/CarModeView";
import { ToastCapsule } from "@/components/ui/ToastCapsule";
import { ShareSheet } from "@/components/shared/ShareSheet";

import { useReactiveBgStore } from "@/store/reactiveBgStore";
import { usePathname, useRouter } from "next/navigation";
import { useLocation, useNavigationType } from "react-router-dom";
import { useQueryClient } from "@tanstack/react-query";
import { Sidebar } from "@/components/sidebar";
import { Glass } from "@/components/ui/glass";
import { PlayerBar } from "@/components/player-bar";
import { TopBar } from "@/components/top-bar";
import { MobileHeader } from "./MobileHeader";
import { MobileNav } from "@/components/mobile-nav";
import { PremiumMobilePlayer } from "@/components/mobile/PremiumMobilePlayer";
import { FullScreenPlayer } from "@/components/player/full-screen-player";
import { GlobalAudio } from "@/components/player/global-audio";
import { QueuePanel } from "@/components/player/queue-panel";
import { NotificationsPanel } from "@/components/shared/NotificationsPanel";
import { cn, getMediaUrl } from "@/lib/utils";
import { Maximize2, Check, X, AlertCircle } from "lucide-react";
import { motion, AnimatePresence, useTransform } from "framer-motion";
import { mobileSheetProgress } from "@/components/mobile/NativeMobileGeometry";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { useShortcutStore } from "@/store/shortcuts";
import React, { useEffect, useCallback, useState } from "react";
import { audioEngine } from "@/lib/audio-engine";
import { useIsMobile } from "@/hooks/useIsMobile";
import { useAuthStore } from "@/store/authStore";
import { GlobalLyricsSidebar } from "@/components/shared/GlobalLyricsSidebar";

// Safe lazy-loader that catches chunk loading failures gracefully
function safeLazy<T extends React.ComponentType<any>>(
  importer: () => Promise<{ default: T }>
) {
  return React.lazy(async () => {
    try {
      return await importer();
    } catch (err: any) {
      console.warn("[AppLayout] Dynamic import error, retrying...", err?.message);
      try {
        await new Promise((r) => setTimeout(r, 1500));
        return await importer();
      } catch (retryErr) {
        console.error("[AppLayout] Dynamic chunk failed to load:", retryErr);
        return { default: (() => null) as unknown as T };
      }
    }
  });
}

// Lazy-loaded auxiliary modals to minimize critical initial chunk size
const DownloadModal = safeLazy(() => import("@/components/shared/DownloadModal").then(m => ({ default: m.DownloadModal })));
const AddTrackToPlaylistModal = safeLazy(() => import("@/components/shared/AddTrackToPlaylistModal").then(m => ({ default: m.AddTrackToPlaylistModal })));
const AudioFxModal = safeLazy(() => import("@/components/player/audio-fx-modal").then(m => ({ default: m.AudioFxModal })));
const ShortcutHelpModal = safeLazy(() => import("@/components/shared/shortcut-help-modal").then(m => ({ default: m.ShortcutHelpModal })));
const UserOnboardingTour = safeLazy(() => import("@/components/shared/UserOnboardingTour").then(m => ({ default: m.UserOnboardingTour })));
const CloudSyncSidePopup = safeLazy(() => import("@/components/shared/CloudSyncSidePopup").then(m => ({ default: m.CloudSyncSidePopup })));
const BatchImportToast = safeLazy(() => import("@/components/shared/batch-import-toast").then(m => ({ default: m.BatchImportToast })));
const SettingsModal = safeLazy(() => import("@/components/settings/SettingsModal").then(m => ({ default: m.SettingsModal })));

/* ------------------------------------------------------------------ */
/*  Apple-style tokens                                                 */
/* ------------------------------------------------------------------ */
const SPRING = { type: "spring", stiffness: 420, damping: 34, mass: 0.6 } as const;
const SPRING_SOFT = { type: "spring", stiffness: 340, damping: 32, mass: 0.85 } as const;
// Apple's standard "ease out" curve for CSS transitions (valid Tailwind arbitrary value below)
const APPLE_EASE = "ease-[cubic-bezier(0.32,0.72,0,1)]";
const FONT_STACK =
  'var(--font-ui)';
const SIDEBAR_EXPANDED = 260;
const SIDEBAR_COLLAPSED = 72;

// GlobalNotification is persistently mounted at RootLayout

export default function AppLayout({ children }: { children: React.ReactNode }) {
 const pathname = usePathname();
 const location = useLocation();
 const navigationType = useNavigationType();
 const shelfKey = new URLSearchParams(location.search).get("shelf");
 const isShelfPage = shelfKey !== null || pathname.startsWith("/section/") || pathname.startsWith("/explore/");
 const scrollRoute = pathname + (shelfKey !== null ? `?shelf=${shelfKey}` : "");
 const router = useRouter();
 const isMobile = useIsMobile();
 const playerScrim = useTransform(mobileSheetProgress, p => Math.max(0, Math.min(1,p)) * .6);
 const currentTrack = usePlayerStore(state => state.currentTrack);
 const { user, isAuthenticated } = useAuthStore();
 const queryClient = useQueryClient();

 useEffect(() => {
   const EPOCH = "2026-12-14-fresh";
   try {
     if (localStorage.getItem("zenify_cache_epoch") === EPOCH) return;
     queryClient.clear();
     for (const k of Object.keys(localStorage)) {
       if (/^(zenify_lyrics|zenify_track|zenify_artist|zenify_home|REACT_QUERY|rq_)/i.test(k)) {
         localStorage.removeItem(k);
       }
     }
     if (typeof caches !== "undefined") {
       caches.keys().then((names) => names.forEach((n) => caches.delete(n))).catch(() => {});
     }
     localStorage.setItem("zenify_cache_epoch", EPOCH);
   } catch {}
 }, [queryClient]);
 
 // Use page cover if available, fallback to playing track cover
 const pageCoverUrl = useUIStore(state => state.pageCoverUrl);
 const isMusicContentPage = pathname?.startsWith("/track/") || pathname?.startsWith("/album/") || pathname?.startsWith("/playlist/");
 const isPlaylistPage = pathname?.startsWith("/playlist/");
 const playingCover = currentTrack ? getTrackCover(currentTrack) : null;
 const activeCoverUrl = isMusicContentPage ? (pageCoverUrl || playingCover) : (playingCover || pageCoverUrl);

 // removed unused subscription (isPlaying): it re-rendered the whole layout on every change
 // removed unused subscription (togglePlay): it re-rendered the whole layout on every change
 // removed unused subscription (playNext): it re-rendered the whole layout on every change
 // removed unused subscription (playPrev): it re-rendered the whole layout on every change
 // removed unused subscription (volume): it re-rendered the whole layout on every change
 // removed unused subscription (toggleShuffle): it re-rendered the whole layout on every change
 // removed unused subscription (toggleRepeat): it re-rendered the whole layout on every change

 const isLyricsOpen = useUIStore(state => state.isLyricsOpen);
 const isQueueOpen = useUIStore(state => state.isQueueOpen);
 const isNotificationsOpen = useUIStore(state => state.isNotificationsOpen);
 const isSidebarCollapsed = useUIStore(state => state.isSidebarCollapsed);
 const isPlayerMinimized = useUIStore(state => state.isPlayerMinimized);
 const setPlayerMinimized = useUIStore(state => state.setPlayerMinimized);
 const setFullScreenPlayerOpen = useUIStore(state => state.setFullScreenPlayerOpen);
 const isFullScreenPlayerOpen = useUIStore(state => state.isFullScreenPlayerOpen);
 const isAudioFxOpen = useUIStore(state => state.isAudioFxOpen);
 const setAudioFxOpen = useUIStore(state => state.setAudioFxOpen);

 const shortcuts = useShortcutStore(state => state.shortcuts);
 const [isHelpOpen, setIsHelpOpen] = useState(false);

 // Keyboard Shortcuts
 useEffect(() => {
 const handleKeyDown = (e: KeyboardEvent) => {
 const target = e.target as HTMLElement;
 if (
 target.tagName === 'INPUT' ||
 target.tagName === 'TEXTAREA' ||
 (e.code !== "Escape" && target.closest('[role="slider"], button')) ||
 target.isContentEditable ||
 target.closest('[data-no-shortcuts]')
 ) {
 return;
 }

 // Normalize
 const pressed = [];
 if (e.ctrlKey) pressed.push('Ctrl');
 if (e.metaKey) pressed.push('Meta');
 if (e.shiftKey) pressed.push('Shift');
 if (e.altKey) pressed.push('Alt');

 // Exclude modifier keys themselves from being the main key
 if (!['ControlLeft', 'ControlRight', 'ShiftLeft', 'ShiftRight', 'AltLeft', 'AltRight', 'MetaLeft', 'MetaRight'].includes(e.code)) {
 // Use e.code directly without slicing 'Key' prefix
 pressed.push(e.code);
 }

 const combo = pressed.join('+');
 const mapping = shortcuts.find(s => s.key === combo);

 if (mapping) {
 e.preventDefault();
 audioEngine.resume();

 switch (mapping.action) {
 case 'play_pause': usePlayerStore.getState().togglePlay(); break;
 case 'next_track': usePlayerStore.getState().playNext(); break;
 case 'prev_track': usePlayerStore.getState().playPrev(); break;
 case 'toggle_shuffle': usePlayerStore.getState().toggleShuffle(); break;
 case 'toggle_repeat': usePlayerStore.getState().toggleRepeat(); break;

 case 'seek_forward_5': {
 const { currentTime, duration, setCurrentTime } = usePlayerStore.getState();
 const next = Math.min(currentTime + 5, duration);
 const active = audioEngine.getActiveAudioElement();
 if (active) active.currentTime = next;
 setCurrentTime(next);
 break;
 }
 case 'seek_backward_5': {
 const { currentTime, setCurrentTime } = usePlayerStore.getState();
 const prev = Math.max(currentTime - 5, 0);
 const active = audioEngine.getActiveAudioElement();
 if (active) active.currentTime = prev;
 setCurrentTime(prev);
 break;
 }
 case 'seek_forward_10': {
 const { currentTime, duration, setCurrentTime } = usePlayerStore.getState();
 const next = Math.min(currentTime + 10, duration);
 const active = audioEngine.getActiveAudioElement();
 if (active) active.currentTime = next;
 setCurrentTime(next);
 break;
 }
 case 'seek_backward_10': {
 const { currentTime, setCurrentTime } = usePlayerStore.getState();
 const prev = Math.max(currentTime - 10, 0);
 const active = audioEngine.getActiveAudioElement();
 if (active) active.currentTime = prev;
 setCurrentTime(prev);
 break;
 }

 case 'volume_up':
 usePlayerStore.getState().setVolume(Math.min(usePlayerStore.getState().volume + 0.1, 1));
 break;
 case 'volume_down':
 usePlayerStore.getState().setVolume(Math.max(usePlayerStore.getState().volume - 0.1, 0));
 break;
 case 'mute_toggle':
 usePlayerStore.getState().setVolume(usePlayerStore.getState().volume === 0 ? 0.8 : 0);
 break;

 case 'open_queue':
 useUIStore.getState().setIsQueueOpen(!useUIStore.getState().isQueueOpen);
 break;
 case 'toggle_mini_player':
 useUIStore.getState().setPlayerMinimized(!useUIStore.getState().isPlayerMinimized);
 break;
 case 'fullscreen_player':
 useUIStore.getState().setFullScreenPlayerOpen(!useUIStore.getState().isFullScreenPlayerOpen);
 break;
 case 'focus_search':
 const searchInput = document.querySelector('input[type="text"], input[type="search"]') as HTMLElement;
 if (searchInput) {
 searchInput.focus();
 } else {
 router.push('/search');
 }
 break;
 case 'open_settings':
					useUIStore.getState().toggleSettings();
					break;
				case 'show_help':
 setIsHelpOpen(true);
 break;
 case 'toggle_audio_fx':
 }
 } else if (e.code === 'Escape') {
 if (isHelpOpen) {
 setIsHelpOpen(false);
 } else if (useUIStore.getState().isAudioFxOpen) {
 useUIStore.getState().setAudioFxOpen(false);
 } else if (useUIStore.getState().isQueueOpen) {
 useUIStore.getState().setIsQueueOpen(false);
 } else if (useUIStore.getState().isFullScreenPlayerOpen) {
 useUIStore.getState().setFullScreenPlayerOpen(false);
 } else if (!useUIStore.getState().isPlayerMinimized) {
 useUIStore.getState().setPlayerMinimized(true);
 }
 }
 };

 const unlockAudio = () => {
 audioEngine.resume();
 window.removeEventListener('click', unlockAudio);
 window.removeEventListener('touchstart', unlockAudio);
 window.removeEventListener('keydown', unlockAudio);
 };
 window.addEventListener('click', unlockAudio);
 window.addEventListener('touchstart', unlockAudio);
 window.addEventListener('keydown', unlockAudio);

 window.addEventListener('keydown', handleKeyDown);
 return () => {
 window.removeEventListener('keydown', handleKeyDown);
 window.removeEventListener('click', unlockAudio);
 window.removeEventListener('touchstart', unlockAudio);
 window.removeEventListener('keydown', unlockAudio);
 };
 }, [shortcuts, isHelpOpen, router]);

 // removed unused useReactiveBgStore() subscription: it re-rendered the whole layout on every background update
  const isAuthPage = pathname?.startsWith("/login") || pathname?.startsWith("/register");
  const isOnboardingPage = pathname?.startsWith("/onboarding");
  const isStandaloneLanding = pathname?.startsWith("/updates") || pathname?.startsWith("/android");
  const isOnboardingIncomplete = Boolean(
    user && user.preferences && user.preferences.onboardingCompleted === false
  );

  React.useEffect(() => {
    if (isOnboardingIncomplete && !isOnboardingPage && !isAuthPage) {
      router.replace('/onboarding');
    }
  }, [isOnboardingIncomplete, isOnboardingPage, isAuthPage, router]);
  const isAlbumPage = pathname?.startsWith("/album/");
  const isInfoPage = pathname?.startsWith("/terms") || pathname?.startsWith("/privacy") || pathname?.startsWith("/about") || pathname?.startsWith("/creator") || pathname?.startsWith("/faq") || pathname?.startsWith("/features");
  const isLyricSyncPage = pathname?.includes("/admin/lyric-sync");
  const hasSidebar = !isMobile && isAuthenticated;
  const isLibraryView = /^\/(library(?:\/|$)|playlists\/?$|liked\/?$|history\/?$)/.test(pathname);
  const isDesktopLanding = !isMobile && (pathname === "/" || pathname === "/new" || isLibraryView);
  const isDesktopDetail = !isMobile && /^\/(artist|album|track|playlist)\//.test(pathname || "");
  const rightPanelOpen = !isMobile && (isLyricsOpen || isQueueOpen || isAudioFxOpen || isNotificationsOpen);
  const layoutVars = {
    "--sb-w": hasSidebar ? `${SIDEBAR_EXPANDED}px` : "0px",
    "--rp-w": rightPanelOpen ? "280px" : "0px",
  } as React.CSSProperties;
  // One source of truth for the sidebar width (aside, content padding, header, player footer)
  const sidebarWidth = isSidebarCollapsed ? SIDEBAR_COLLAPSED : SIDEBAR_EXPANDED;

 // Pause global player automatically when entering Lyric Sync Studio
 React.useEffect(() => {
 if (isLyricSyncPage) {
 const player = usePlayerStore.getState();
 if (player.isPlaying) {
 player.togglePlay();
 }
 }
 }, [pathname, isLyricSyncPage]);

 const showHeader = !isMobile && !isShelfPage && !isLyricSyncPage && !isDesktopLanding && !(isDesktopDetail && hasSidebar) && pathname !== "/search";
  const [isScrolled, setIsScrolled] = useState(false);

  const scrollRef = React.useRef<HTMLElement>(null);
  const scrollPositions = React.useRef(new Map<string, number>());
  React.useLayoutEffect(() => {
    const element = scrollRef.current;
    if (!element) return;
    const previous = scrollPositions.current.get(scrollRoute) || 0;
    const target = navigationType === "POP" ? previous : 0;
    const remember = () => {
      const positions = scrollPositions.current;
      positions.delete(scrollRoute);
      positions.set(scrollRoute, element.scrollTop);
      if (positions.size > 64) positions.delete(positions.keys().next().value!);
    };
    const resetScroll = () => {
      setIsScrolled(false);
      if (scrollRef.current) {
        const originalScrollBehavior = scrollRef.current.style.scrollBehavior;
        scrollRef.current.style.scrollBehavior = 'auto';
        scrollRef.current.scrollTop = target;
        setTimeout(() => {
          if (scrollRef.current) {
            scrollRef.current.style.scrollBehavior = originalScrollBehavior;
          }
        }, 0);
      }
      window.scrollTo(0, 0);
    };

    resetScroll();
    const handle = requestAnimationFrame(resetScroll);
    element.addEventListener("scroll", remember, { passive: true });
    return () => { cancelAnimationFrame(handle); element.removeEventListener("scroll", remember); };
  }, [scrollRoute, navigationType]);

  // Track scroll position to frosted-glass the top bar on desktop when content scrolls under it
  useEffect(() => {
    const scrollEl = scrollRef.current;
    if (!scrollEl) return;

    const handleScroll = () => {
      const scrolled = scrollEl.scrollTop > 20;
      setIsScrolled((prev) => (prev !== scrolled ? scrolled : prev));
    };

    handleScroll();
    scrollEl.addEventListener('scroll', handleScroll, { passive: true });
    return () => scrollEl.removeEventListener('scroll', handleScroll);
  }, [pathname]);

  // Prevent accidental clicks on buttons/links while scrolling on mobile
  useEffect(() => {
    if (!isMobile) {
      document.body.classList.remove('is-scrolling');
      return;
    }
    const scrollEl = scrollRef.current;
    if (!scrollEl) return;

    let scrollTimeout: any;
    const handleScroll = () => {
      document.body.classList.add('is-scrolling');
      clearTimeout(scrollTimeout);
      scrollTimeout = setTimeout(() => {
        document.body.classList.remove('is-scrolling');
      }, 150);
    };

    scrollEl.addEventListener('scroll', handleScroll, { capture: true, passive: true });
    return () => {
      scrollEl.removeEventListener('scroll', handleScroll, { capture: true });
      clearTimeout(scrollTimeout);
      document.body.classList.remove('is-scrolling');
    };
  }, [isMobile]);

   if (isStandaloneLanding) {
    return <div className="min-h-screen w-full overflow-y-auto bg-[#030303]">{children}</div>;
  }

  if (isAuthPage || isOnboardingPage) {
    return <div className="h-full w-full bg-[#121214]">{children}</div>;
  }

 return (
 <div
 style={{ fontFamily: FONT_STACK, WebkitFontSmoothing: "antialiased", ...layoutVars }}
 className={cn("flex flex-col w-full text-foreground h-[100dvh] overflow-hidden relative z-0 transition-colors duration-700 ease-out bg-[var(--page,#121214)]", isMobile && !isInfoPage && !isLyricSyncPage && "zen-mobile-shell", pathname === "/" && "zen-home-layout", isShelfPage && "zen-shelf-shell")}
 >
  
 <FullScreenPlayer />
 {isMobile && !isInfoPage && !isLyricSyncPage && <MobileHeader />}
 {isMobile && <motion.div className="fixed inset-0 bg-black pointer-events-none z-[250]" style={{opacity:playerScrim}} />}
 {/* Main Wrapper */}
 <div 
 className={cn(
 "flex-1 flex flex-row relative overflow-hidden"
 )}
 >
 {/* Content Area - spans full width so cards bleed behind sidebar and queue/lyrics */}
 <div className="flex-1 flex flex-col relative w-full h-full overflow-hidden">
 <AnimatePresence>
 {showHeader && (
    <header 
    className={cn(
    "z-[100] pointer-events-none am-layout-transition absolute top-0 safe-area-top transition-colors duration-300 ease-out",
    isScrolled
        ? "bg-[#121214]/85 backdrop-blur-xl border-b border-white/10 shadow-lg"
        : (pathname?.startsWith("/track/") || pathname?.startsWith("/album/") || pathname?.startsWith("/playlist/") || pathname?.startsWith("/artist/"))
          ? "bg-transparent"
          : "bg-gradient-to-b from-[#121214]/80 to-transparent",
    )}
  style={{
    left: "var(--sb-w)",
    right: "var(--rp-w)",
    width: "auto",
    height: "auto",
    paddingLeft: 0,
  }}
 >
 <div className="w-full pointer-events-auto h-[var(--header-height)]">
 <TopBar />
 </div>
 </header>
 )}
 </AnimatePresence>

 <main 
   ref={scrollRef} 
   className="flex-1 overflow-x-hidden relative overflow-y-auto scroll-smooth w-full h-full zen-scroll-content" 
   style={isMobile ? { paddingTop: "var(--mobile-top,0px)", WebkitOverflowScrolling: 'touch' } : { overscrollBehaviorY: 'auto' }}
 >
 <div 
 className={cn(
 "w-full min-h-full am-layout-transition",
 (currentTrack && !isLyricSyncPage) 
 ? (isMobile ? "pb-[calc(132px+env(safe-area-inset-bottom,0px))]" : (isPlayerMinimized ? "pb-8" : "pb-28")) 
 : "pb-20 sm:pb-0"
 )}
 style={{ paddingLeft: "var(--sb-w)", paddingRight: "var(--rp-w)", paddingBottom: isMobile ? "calc(144px + env(safe-area-inset-bottom, 0px))" : undefined }}
 >
 {children}
 </div>
 </main>
 </div>

 {/* Sidebar (Desktop): painted after content area so backdrop-filter samples main */}
 {hasSidebar && (
 <aside
 style={{ width: "var(--sb-w)" }}
 className="am-glass am-glass-left hidden md:flex flex-col h-full absolute left-0 top-0 bottom-0 z-[120] pointer-events-auto overflow-hidden"
 >
 <Sidebar />
 </aside>
 )}

 {/* Right-side Lyrics Panel: inside the same stacking context as main & aside */}
 {!isMobile && <GlobalLyricsSidebar />}
 </div>

 {/* Desktop Player: hidden on mobile, visible sm+ only */}
 {!isMobile && isMobile !== null && (
 <footer className={cn(
 "fixed z-[800] transition-[left,right,transform,opacity] duration-500",
 APPLE_EASE,
 "bottom-0 pointer-events-none",
 (!currentTrack || isLyricSyncPage) && "translate-y-full opacity-0"
 )}
 style={{
   left: "var(--sb-w)",
   right: "var(--rp-w)"
 }}
 >
 <AnimatePresence>
 {!isFullScreenPlayerOpen && (
 <motion.div 
 initial={{ y: 60, opacity: 0 }}
 animate={isPlayerMinimized ? { y: 60, opacity: 0 } : { y: 0, opacity: 1 }}
 exit={{ y: 60, opacity: 0 }}
 transition={SPRING}
    id="tour-player"
    data-tour="player"
    className="zenify-mini-shell pointer-events-auto relative mx-auto"
    >
      <div
        className="absolute inset-0 pointer-events-none rounded-full overflow-hidden backdrop-blur-lg bg-black/10 border border-white/10"
        style={{
          boxShadow: "0 12px 28px -10px rgba(0,0,0,0.45)",
        }}
      >
        <div className="absolute -inset-1">
          <Glass className="w-full h-full" />
        </div>
      </div>

      <div className="relative z-10 w-full h-full">
        <PlayerBar />
      </div>
    </motion.div>
 )}
 </AnimatePresence>

 {/* Restore Trigger when minimized */}
 {isPlayerMinimized && (
 <motion.div
 initial={{ y: 20, opacity: 0, scale: 0.94 }}
 animate={{ y: 0, opacity: 1, scale: 1 }}
 transition={SPRING}
 className="absolute bottom-4 right-8 pointer-events-auto"
 >
 <motion.button
 whileHover={{ scale: 1.04 }}
 whileTap={{ scale: 0.94 }}
 transition={SPRING}
 onClick={() => useUIStore.getState().setPlayerMinimized(false)}
 className="flex items-center gap-2 px-4 py-2 bg-white/10 border border-white/20 hover:bg-white text-white hover:text-black rounded-full text-[12px] font-semibold tracking-[-0.01em] shadow-[0_0_20px_rgba(255,255,255,0.08)] backdrop-blur-xl transition-colors duration-200 group outline-none"
 >
 <Maximize2 size={13} className="group-hover:rotate-12 transition-transform duration-300" />
 Restore Player
 </motion.button>
 </motion.div>
 )}
 </footer>
 )}

 {/* Mobile Bottom Bar: uses CSS for visibility to avoid hydration gaps */}
 <div className={cn("fixed bottom-0 left-0 right-0 z-[200] pointer-events-none", (!isMobile || isAuthPage || isInfoPage) && "hidden")}>
 <MobileNav />
 </div>

 {/* Mobile Player: also root level for better z-depth */}
 {!isAuthPage && !isInfoPage && isMobile && (
 <PremiumMobilePlayer hidePlayer={isLyricSyncPage} />
 )}

 <React.Suspense fallback={null}>
   <DownloadModal />
   <AddTrackToPlaylistModal />
 </React.Suspense>
 <GlobalAudio />
 <React.Suspense fallback={null}>
   <AudioFxModal />
 </React.Suspense>
 <QueuePanel />
 <NotificationsPanel />
 <React.Suspense fallback={null}>
   <BatchImportToast />
   <CloudSyncSidePopup />
 </React.Suspense>
 <React.Suspense fallback={null}>
   <ShortcutHelpModal isOpen={isHelpOpen} onClose={() => setIsHelpOpen(false)} />
   <UserOnboardingTour />
    <SettingsModal />
    <SleepTimerSheet />
    <CarModeView />
    <ToastCapsule />
    <ShareSheet />
 </React.Suspense>
 </div>
 );
}
