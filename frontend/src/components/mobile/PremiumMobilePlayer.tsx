"use client";

import React, {
  useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState,
} from "react";
import {
  AnimatePresence, MotionConfig, animate, motion, motionValue,
  useMotionValue, useMotionValueEvent,
  type PanInfo,
} from "framer-motion";
import { useRouter } from "next/navigation";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { SwiftUIForward, SwiftUIBackward, SwiftUIQueue, SFStar } from "@/components/ui/SwiftUIIcons";
import { ArtistLinks, extractArtists } from "@/components/shared/ArtistLinks";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { cn, getTrackCover } from "@/lib/utils";
import "../pc/fullscreen-player.css";
import { chromeMetrics, portraitGeometry, mobileSheetProgress } from "./NativeMobileGeometry";
import { SPRINGS, sheetTravel, sheetAlpha, bodyAlpha, miniAlpha, dragProgress, releaseTarget, flyingArt, clamp01 } from "./NativePlayerMotion";
import "./native-mobile-player.css";
import { MobileScrubber } from "./../player/PlayerProgress";
import { DynamicBackground } from "../shared/DynamicBackground";
import { LyricsView } from "../shared/LyricsView";
import {
  FONT_STACK, SPRING_SOFT,
  GlassButton, Marquee, PlateButton, PlayPauseButton, PlayerStyles, SpringButton,
  SFFx, SFLyrics, SFMore,
  useTrackLike,
} from "@/components/player/PlayerKit";

const useIsoLayoutEffect = typeof window !== "undefined" ? useLayoutEffect : useEffect;
const reduceMotion=()=>window.matchMedia("(prefers-reduced-motion: reduce)").matches||document.documentElement.classList.contains("reduce-motion");

/* ------------------------------------------------------------------ */
/*  Math helpers                                                       */
/* ------------------------------------------------------------------ */
const clamp = (v: number, a = 0, b = 1) => Math.min(b, Math.max(a, v));
/** 0 below `a`, 1 above `b`, smooth S-curve in between */
const smooth = (a: number, b: number, x: number) => {
  const t = clamp((x - a) / (b - a));
  return t * t * (3 - 2 * t);
};

/* ------------------------------------------------------------------ */
/*  Tunables                                                           */
/* ------------------------------------------------------------------ */
const PAUSED = 0.86;        // artwork scale while paused
const ART_BASE = 480;       // artwork is laid out at max size and only ever scaled DOWN (stays crisp)
const MINI_PAD = 14;         // art inset inside the pill
const HEADER_H = 68;        // compact lyrics header height (inside the middle region)
const HEAD_ART = 56;

// One normalized progress value; each release chooses the original Flutter spring.
const SHEET = { type: "spring", restDelta: 0.004, restSpeed: 0.04 } as const;
const LYRICS_SPRING = { type: "spring", ...SPRINGS.dock } as const;
const PAUSE_SPRING = { type: "spring", ...SPRINGS.pause } as const;
const HORIZONTAL_SPRING = { type: "spring", ...SPRINGS.horizontal } as const;
const NATIVE_PRESS={scale:.88,transition:{type:"spring" as const,...SPRINGS.press}};
const NATIVE_RELEASE={type:"spring" as const,...SPRINGS.release};

/* ------------------------------------------------------------------ */
/*  Cover: swap only once decoded                                      */
/* ------------------------------------------------------------------ */
const imageCache = new Set<string>();

function useShownCover(track: any) {
  const cover: string = track ? getTrackCover(track) : "";
  const [shown, setShown] = useState({ id: track?.id as string | undefined, cover });
  useEffect(() => {
    if (!track) return;
    let dead = false;
    const commit = () => !dead && setShown({ id: track.id, cover });
    if (!cover || imageCache.has(cover)) { commit(); return () => { dead = true; }; }
    const img = new Image();
    img.src = cover;
    const ok = () => { imageCache.add(cover); if (imageCache.size > 64) imageCache.delete(imageCache.values().next().value!); commit(); };
    if (img.decode) img.decode().then(ok).catch(commit);
    else { img.onload = ok; img.onerror = commit; }
    return () => { dead = true; };
  }, [track?.id, cover]);
  return shown;
}

/* ------------------------------------------------------------------ */
/*  Track menu (⋯)                                                     */
/* ------------------------------------------------------------------ */
function TrackMenu({ track }: { track: any; onLeave?: (to: string) => void }) {
  return (
    <TrackActionsDropdown
      track={track}
      align="end"
      trigger={
        <GlassButton className="h-7 w-7" title="More">
          <SFMore size={16} />
        </GlassButton>
      }
    />
  );
}

const slide = {
  enter: (d: number) => ({ opacity: 0, x: d * 56, scale: 1.04 }),
  center: { opacity: 1, x: 0, scale: 1 },
  exit: (d: number) => ({ opacity: 0, x: -d * 56, scale: 0.98 }),
};
const textSlide = {
  enter: (d: number) => ({ opacity: 0, x: d * 28 }),
  center: { opacity: 1, x: 0 },
  exit: (d: number) => ({ opacity: 0, x: -d * 28 }),
};

/* ------------------------------------------------------------------ */
/*  Geometry                                                           */
/* ------------------------------------------------------------------ */
/** One normalized spring drives the sheet and a separate flying artwork layer. */
export function PremiumMobilePlayer({ hidePlayer = false }: { hidePlayer?: boolean }) {
  const router = useRouter();
  useEffect(() => () => { mobileSheetProgress.set(0); }, []);

  const currentTrack = usePlayerStore((s) => s.currentTrack);
  const isPlaying = usePlayerStore((s) => s.isPlaying);
  const togglePlay = usePlayerStore((s) => s.togglePlay);
  const playNext = usePlayerStore((s) => s.playNext);
  const playPrev = usePlayerStore((s) => s.playPrev);
  const duration = usePlayerStore((s) => s.duration);
  

  const isOpen = useUIStore((s) => s.isFullScreenPlayerOpen);
  const setOpen = useUIStore((s) => s.setFullScreenPlayerOpen);
  // Retain the sheet for store-driven closes (Escape, shortcuts, external controls).
  const [retained,setRetained]=useState(isOpen);
  const showSheet=isOpen||retained;
  const isQueueOpen = useUIStore((s) => s.isQueueOpen);
  const setIsQueueOpen = useUIStore((s) => s.setIsQueueOpen);
  const isAudioFxOpen = useUIStore((s) => s.isAudioFxOpen);
  const setAudioFxOpen = useUIStore((s) => s.setAudioFxOpen);
  const isLyricsOpen = useUIStore((s) => s.isLyricsOpen);
  const setIsLyricsOpen = useUIStore((s) => s.setIsLyricsOpen);

  const { liked, toggle: toggleLike } = useTrackLike(currentTrack?.id);
  const shown = useShownCover(currentTrack);

  const dirRef = useRef(1);
  const [isUserScrollingLyrics, setIsUserScrollingLyrics] = useState(false);
  const [idleTimerExpired, setIdleTimerExpired] = useState(false);
  const idleTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const resetIdleTimer = useCallback(() => {
    setIdleTimerExpired(false);
    if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    if (showSheet && isLyricsOpen) {
      idleTimerRef.current = setTimeout(() => {
        setIdleTimerExpired(true);
      }, 3000);
    }
  }, [showSheet, isLyricsOpen]);

  useEffect(() => {
    resetIdleTimer();
    return () => {
      if (idleTimerRef.current) clearTimeout(idleTimerRef.current);
    };
  }, [resetIdleTimer]);

  const idle = isLyricsOpen && (idleTimerExpired || isUserScrollingLyrics);

  const [vp, setVp] = useState({ w: 0, h: 0, safeTop: 0, safeBottom: 0 });
  const chrome = chromeMetrics(vp.w || 390);
  const portrait = portraitGeometry(vp.w || 390, vp.h || 844, vp.safeTop, vp.safeBottom);

  const travel = useRef(800);
  const isOpenRef = useRef(isOpen);
  isOpenRef.current = isOpen;
  const isLyricsOpenRef = useRef(isLyricsOpen);
  isLyricsOpenRef.current = isLyricsOpen;
  const dragOpen = useRef(false);
  const skipOpenEffect = useRef(false);
  const anim = useRef<{ stop: () => void } | null>(null);
  const generation = useRef(0);
  const panBase = useRef(0);
  const progress = useMotionValue(0);
  const L = useMotionValue(isLyricsOpen ? 1 : 0);
  const pause = useMotionValue(isPlaying ? 1 : PAUSED);
  const artX = useMotionValue(0);
  const miniX = useMotionValue(0);
  const [bodyActive,setBodyActive]=useState(false);
  const bodyActiveRef=useRef(false);
  const [moving, setMoving] = useState(false);
  const movingRef = useRef(false);
  const markMoving = useCallback((v:boolean) => { if (movingRef.current !== v) {movingRef.current=v;setMoving(v);} },[]);
  const m = useMemo(() => ({
    sheetY:motionValue(0), sheetPE:motionValue("none"), meshOp:motionValue(0),
    miniOp:motionValue(1), miniY:motionValue(0), miniS:motionValue(1), miniPE:motionValue("auto"), miniVisibility:motionValue("visible"),
    grabOp:motionValue(0), grabPE:motionValue("none"),
    metaOp:motionValue(0), metaY:motionValue(0), scrubOp:motionValue(0), scrubY:motionValue(0), transOp:motionValue(0), transY:motionValue(0),
    lyricsOp:motionValue(0), lyricsY:motionValue(0), lyricsVisibility:motionValue("hidden"), headOp:motionValue(0), headY:motionValue(0),
    artX:motionValue(0), artY:motionValue(0), artS:motionValue(.1), artR:motionValue(60), artClip:motionValue("none"), controlsVisibility:motionValue("hidden"), headVisibility:motionValue("hidden"),
  }),[]);

  const apply = useCallback(() => {
    const W=vp.w||390,H=vp.h||844, p=clamp01(progress.get()), d=clamp01(L.get());
    const D=sheetTravel(H); travel.current=D;
    mobileSheetProgress.set(p);
    m.sheetY.set((1-p)*D); m.sheetPE.set(p>.02?"auto":"none");
    m.meshOp.set(sheetAlpha(p));
    const o=miniAlpha(p);
    m.miniOp.set(o);m.miniY.set(14*(1-o));m.miniS.set(1-.04*(1-o));
    m.miniPE.set(p<.14?"auto":"none");m.miniVisibility.set(o>0?"visible":"hidden");
    const grab=smooth(.5,.9,p);m.grabOp.set(grab);m.grabPE.set(p>.5?"auto":"none");
    m.controlsVisibility.set(p>.58?"visible":"hidden");
    const meta=smooth(.58,1,p),scrub=smooth(.64,1,p),trans=smooth(.70,1,p);
    m.metaOp.set(meta);m.metaY.set((1-meta)*26);m.scrubOp.set(scrub);m.scrubY.set((1-scrub)*32);m.transOp.set(trans);m.transY.set((1-trans)*40);
    const body=bodyAlpha(p)*smooth(.45,1,d);
    const active=isLyricsOpenRef.current && p>.70;
    if(bodyActiveRef.current!==active){bodyActiveRef.current=active;setBodyActive(active);}
    m.lyricsOp.set(body);m.lyricsY.set((1-body)*12);m.lyricsVisibility.set(body>0?"visible":"hidden");
    const head=smooth(.3,.7,p)*smooth(.25,.8,d);m.headOp.set(head);m.headVisibility.set(head>0?"visible":"hidden");m.headY.set((1-smooth(.25,.8,d))*8);
    const art=flyingArt(
      {left:chrome.side+MINI_PAD,top:H-vp.safeBottom-chrome.bottom-chrome.mini+6,size:chrome.art},
      {left:(W-portrait.art)/2,top:portrait.top,size:portrait.art},
      {left:24,top:vp.safeTop+33,size:HEAD_ART},p,d,pause.get(),artX.get());
    const scale=Math.max(.001,art.size/ART_BASE);
    const ax=art.left+miniX.get()*(1-p);
    m.artX.set(ax);m.artY.set(art.top);m.artS.set(scale);m.artR.set(art.radius/scale);
    // The same cover node is kept across both states. Clip its horizontal mini swipe
    // to the capsule so it cannot paint over neighbouring page content.
    const leftClip=Math.max(0,(chrome.side-ax)/scale),rightClip=Math.max(0,(ax+art.size-(W-chrome.side))/scale);
    m.artClip.set(p===0&&(leftClip>0||rightClip>0)?`inset(0 ${Math.min(ART_BASE,rightClip)}px 0 ${Math.min(ART_BASE,leftClip)}px)`:"none");
  },[vp,chrome.side,chrome.bottom,chrome.mini,chrome.art,portrait.art,portrait.top,progress,L,pause,artX,miniX,m]);
  useMotionValueEvent(progress,"change",apply);
  useMotionValueEvent(L,"change",apply);
  useMotionValueEvent(pause,"change",apply);
  useMotionValueEvent(artX,"change",apply);
  useMotionValueEvent(miniX,"change",apply);
  useIsoLayoutEffect(()=>{apply();},[apply]);
  useIsoLayoutEffect(() => {
    const probe=document.createElement("div");
    probe.style.cssText="position:fixed;visibility:hidden;pointer-events:none;padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)";
    document.body.appendChild(probe);
    let frame=0;
    const update=()=>{const cs=getComputedStyle(probe);const next={w:window.innerWidth,h:window.innerHeight,safeTop:parseFloat(cs.paddingTop)||0,safeBottom:parseFloat(cs.paddingBottom)||0};setVp(old=>old.w===next.w&&old.h===next.h&&old.safeTop===next.safeTop&&old.safeBottom===next.safeBottom?old:next);};
    const resize=()=>{cancelAnimationFrame(frame);frame=requestAnimationFrame(update);};
    update();window.addEventListener("resize",resize);window.visualViewport?.addEventListener("resize",resize);
    return()=>{cancelAnimationFrame(frame);window.removeEventListener("resize",resize);window.visualViewport?.removeEventListener("resize",resize);probe.remove();};
  },[]);
  const stopAnim=useCallback(()=>{generation.current++;anim.current?.stop();anim.current=null;},[]);
  const runTo=useCallback((to:0|1,velocity?:number,done?:()=>void)=>{
    const v=velocity ?? progress.getVelocity();stopAnim();
    const token=generation.current;
    const complete=()=>{if(token!==generation.current)return;progress.set(to);anim.current=null;markMoving(false);done?.();};
    if(reduceMotion()||Math.abs(progress.get()-to)<.0001){complete();return;}
    markMoving(true);
    anim.current=animate(progress,to,{...SHEET,...(to===0?SPRINGS.close:Math.abs(v)>.08?SPRINGS.open:SPRINGS.tap),velocity:v,onComplete:complete});
  },[progress,stopAnim,markMoving]);
  const closeSheet=useCallback((velocity?:number)=>{runTo(0,velocity,()=>{setRetained(false);setOpen(false);});},[runTo,setOpen]);
  const leaveTo=useCallback((to:string)=>{runTo(0,undefined,()=>{setRetained(false);setOpen(false);router.push(to);});},[runTo,setOpen,router]);
  useIsoLayoutEffect(()=>{
    if(!isOpen){
      dragOpen.current=false;skipOpenEffect.current=false;
      if(progress.get()>.0001){runTo(0,undefined,()=>setRetained(false));}
      else{stopAnim();progress.set(0);markMoving(false);setRetained(false);}
      return;
    }
    setRetained(true);
    if(skipOpenEffect.current){skipOpenEffect.current=false;return;}
    runTo(1);
  },[isOpen,progress,runTo,stopAnim,markMoving]);
  useEffect(()=>()=>{stopAnim();miniX.stop();artX.stop();},[stopAnim,miniX,artX]);
  useEffect(()=>{if(!currentTrack&&isOpen){stopAnim();progress.set(0);setOpen(false);}},[currentTrack,isOpen,stopAnim,progress,setOpen]);

  // Lyrics mode: artwork glides between big ⇄ compact header
  useEffect(() => {
    if (reduceMotion()) { L.set(isLyricsOpen ? 1 : 0); return; }
    const c = animate(L, isLyricsOpen ? 1 : 0, { ...LYRICS_SPRING, velocity: L.getVelocity() });
    return () => c.stop();
  }, [isLyricsOpen, L]);

  // Pause → artwork breathes
  useEffect(() => {
    if (reduceMotion()) { pause.set(isPlaying ? 1 : PAUSED); return; }
    const c = animate(pause, isPlaying ? 1 : PAUSED, { ...PAUSE_SPRING, velocity: pause.getVelocity() });
    return () => c.stop();
  }, [isPlaying, pause]);

  useEffect(() => {
    dirRef.current = 1;
  }, [currentTrack?.id]);

  // No global touchmove interception: native pan-y lyrics and sliders keep their own gestures.
  useEffect(() => {
    if (!showSheet) return;
    const html=document.documentElement,body=document.body;
    html.classList.add("fullview-player-open");body.classList.add("fullview-player-open");
    return()=>{html.classList.remove("fullview-player-open");body.classList.remove("fullview-player-open");};
  },[showSheet]);

  /* ------------------------------------------------------------------ */
  /*  Gestures                                                           */
  /* ------------------------------------------------------------------ */
  const handleNext = useCallback(() => {
    dirRef.current = 1;
    playNext(true);
  }, [playNext]);

  const handlePrev = useCallback(() => {
    dirRef.current = -1;
    playPrev();
  }, [playPrev]);

  const beginSheetDrag = () => {stopAnim();markMoving(true);panBase.current=progress.get();};
  const dragSheet = (dy:number) => progress.set(dragProgress(panBase.current,dy,travel.current));
  const settleGesture=(startedClosed:boolean,vy:number,dy=0,cancel=false)=>{
    const to=cancel?(startedClosed?0:1):releaseTarget(startedClosed,progress.get(),vy,travel.current,dy);
    const v=cancel?0:-vy/travel.current;
    if(to===0)closeSheet(v);else{if(!isOpenRef.current){skipOpenEffect.current=true;setOpen(true);}runTo(1,v);}
  };
  const gesture=useRef<"none"|"x"|"y">("none"),panned=useRef(false);
  const miniStartedClosed=useRef(true);
  const blockedMini=useRef(false);
  const miniPanStart=()=>{if(blockedMini.current)return;gesture.current="none";panned.current=false;miniX.stop();};
  const miniPan=(_:PointerEvent,i:PanInfo)=>{
    if(blockedMini.current)return;
    if(gesture.current==="none"){
      if(Math.hypot(i.offset.x,i.offset.y)<4)return;
      gesture.current=Math.abs(i.offset.x)>Math.abs(i.offset.y)?"x":"y";panned.current=true;
      if(gesture.current==="y"){
        miniStartedClosed.current=!isOpenRef.current;
        beginSheetDrag();dragOpen.current=true;
        if(!isOpenRef.current){skipOpenEffect.current=true;setOpen(true);}
      }
    }
    if(gesture.current==="x")miniX.set(i.offset.x*.8);
    else if(dragOpen.current)dragSheet(i.offset.y);
  };
  const miniPanEnd=(e:PointerEvent,i:PanInfo)=>{
    if(blockedMini.current)return;
    const cancel=e.type==="pointercancel";
    if(gesture.current==="x"){
      if(!cancel){if(i.offset.x< -56||i.velocity.x< -500)handleNext();else if(i.offset.x>56||i.velocity.x>500)handlePrev();}
      animate(miniX,0,{...HORIZONTAL_SPRING,velocity:cancel?0:i.velocity.x*.8});
    }else if(dragOpen.current){dragOpen.current=false;settleGesture(miniStartedClosed.current,i.velocity.y,i.offset.y,cancel);}
    gesture.current="none";
  };
  const sheetPanStart=()=>beginSheetDrag();
  const sheetPan=(_:PointerEvent,i:PanInfo)=>dragSheet(i.offset.y);
  const sheetPanEnd=(e:PointerEvent,i:PanInfo)=>settleGesture(false,i.velocity.y,i.offset.y,e.type==="pointercancel");
  const artPanGesture=useRef<"none"|"x"|"y">("none"),artDragging=useRef(false);
  const onArtPanStart=()=>{artPanGesture.current="none";artDragging.current=false;artX.stop();};
  const onArtPan=(_:PointerEvent,i:PanInfo)=>{
    if(isLyricsOpen)return;
    if(artPanGesture.current==="none"){
      if(Math.hypot(i.offset.x,i.offset.y)<6)return;
      artPanGesture.current=Math.abs(i.offset.x)>Math.abs(i.offset.y)?"x":"y";
      if(artPanGesture.current==="y"&&i.offset.y>0){beginSheetDrag();artDragging.current=true;}
    }
    if(artPanGesture.current==="x")artX.set(i.offset.x*.7);
    else if(artDragging.current)dragSheet(i.offset.y);
  };
  const onArtPanEnd=(e:PointerEvent,i:PanInfo)=>{
    const cancel=e.type==="pointercancel";
    if(artPanGesture.current==="x"){
      if(!cancel){if(i.offset.x< -60||i.velocity.x< -400)handleNext();else if(i.offset.x>60||i.velocity.x>400)handlePrev();}
      animate(artX,0,{...HORIZONTAL_SPRING,velocity:cancel?0:i.velocity.x*.7});
    }else if(artDragging.current){artDragging.current=false;settleGesture(false,i.velocity.y,i.offset.y,cancel);}
    else if(!cancel&&artPanGesture.current==="y"&&(i.offset.y< -35||i.velocity.y< -250))setIsLyricsOpen(true);
    setTimeout(()=>{artPanGesture.current="none";},0);
  };

  /* Idle auto-hide flags */
  const hideScrubber = isLyricsOpen && idle;
  const hideTransport = idle || (isLyricsOpen && isUserScrollingLyrics);

  const miniArtists = useMemo(() => currentTrack ? extractArtists({track: currentTrack}).slice(0, 3).map(a => a.name).join(", ") : "", [currentTrack]);
  if (!currentTrack) return null;

  const art = (
    <AnimatePresence mode="popLayout" initial={false} custom={dirRef.current}>
      <motion.img
        key={shown.id}
        src={shown.cover}
        alt=""
        draggable={false}
        custom={dirRef.current}
        variants={slide}
        initial="enter"
        animate="center"
        exit="exit"
        transition={{ x: SPRING_SOFT, scale: SPRING_SOFT, opacity: { duration: 0.24 } }}
        className="pointer-events-none absolute inset-0 h-full w-full object-cover"
      />
    </AnimatePresence>
  );


  return (
    <MotionConfig reducedMotion="user">
      <PlayerStyles />

      {/* Native capsule stays at its measured resting geometry. Only transform and opacity change. */}
      {!hidePlayer && (
        <motion.div
          key="mini-player"
          onPointerDownCapture={e=>{blockedMini.current=!!(e.target as HTMLElement)?.closest?.("button,a");}}
          onPanStart={miniPanStart}
          onPan={miniPan}
          onPanEnd={miniPanEnd}
          className="fixed z-[300] select-none overflow-hidden rounded-full zen-native-mini"
          style={{
            left: chrome.side, right: chrome.side,
            bottom: `calc(${chrome.bottom}px + env(safe-area-inset-bottom, 0px))`,
            height: chrome.mini,
            touchAction: "none",
            opacity: m.miniOp, y:m.miniY, scale:m.miniS,
            visibility:m.miniVisibility as any, pointerEvents:m.miniPE as any,
            fontFamily: FONT_STACK,
          }}
        >
          <div className="absolute inset-0 rounded-full zen-mobile-glass" />
          

          <div className="relative flex h-full items-center gap-2" style={{ paddingLeft: MINI_PAD, paddingRight: 26 }}>
            <motion.div
              style={{ x: miniX }}
              className="flex h-full min-w-0 flex-1 cursor-pointer items-center overflow-hidden"
              role="button" tabIndex={isOpen?-1:0} aria-label="Open full screen player"
              onKeyDown={e=>{if(e.target===e.currentTarget&&(e.key==="Enter"||e.key===" ")){e.preventDefault();if(isOpenRef.current)runTo(1);else setOpen(true);}}}
              onClick={() => {
                if (panned.current) {
                  panned.current = false;
                  return;
                }
                if(isOpenRef.current)runTo(1);else setOpen(true);
              }}
            >
              <div
                className="relative shrink-0"
                style={{ width: chrome.art, height: chrome.art }}
              >
              </div>

              <div className="relative h-full min-w-0 flex-1 overflow-hidden" style={{ marginLeft: 22 }}>
                <AnimatePresence mode="popLayout" initial={false} custom={dirRef.current}>
                  <motion.div
                    key={currentTrack.id}
                    custom={dirRef.current}
                    variants={textSlide}
                    initial="enter"
                    animate="center"
                    exit="exit"
                    transition={{ x: SPRING_SOFT, opacity: { duration: 0.2 } }}
                    className="absolute inset-0 flex min-w-0 flex-col justify-center"
                  >
                    <Marquee align="left">
                      <span className="pl-px text-[14px] font-medium leading-[16.8px] tracking-[-0.15px] text-white">
                        {currentTrack.title}
                      </span>
                    </Marquee>
                    <Marquee align="left">
                      <span
                        className="pl-px text-[12px] leading-[14.4px] text-white/65"
                      >
                        {miniArtists}
                      </span>
                    </Marquee>
                  </motion.div>
                </AnimatePresence>
              </div>
            </motion.div>

            <div
              className="relative z-10 flex shrink-0 items-center gap-1"
              onClick={(e) => e.stopPropagation()}
              onPointerDown={(e) => e.stopPropagation()}
            >
              <PlayPauseButton isPlaying={isPlaying} onToggle={togglePlay} size={24} className="h-11 w-8" />
              <SpringButton whileTap={NATIVE_PRESS} transition={NATIVE_RELEASE} onClick={handleNext} className="h-11 w-8 text-white" title="Next">
                <SwiftUIForward size={24} fill="currentColor" />
              </SpringButton>
            </div>
          </div>
        </motion.div>
      )}

      {/* Full-screen sheet translates as one fixed-size layer, separate from flying cover. */}
      {showSheet && (
        <motion.div
          key="sheet-shell"
          className="fixed inset-0 z-[1100] select-none zen-native-sheet"
          style={{y:m.sheetY,pointerEvents:m.sheetPE as any,fontFamily:FONT_STACK,WebkitFontSmoothing:"antialiased"}}
          onPointerDownCapture={resetIdleTimer}
          onTouchStartCapture={resetIdleTimer}
        >
          <div className="absolute inset-0 overflow-hidden">
            <div className={cn("absolute inset-0 flex flex-col overscroll-none zen-native-portrait", idle && "zen-lyrics-expanded")} style={{
              width:vp.w||"100vw",height:vp.h||"100dvh",
              "--zen-art-top":`${portrait.top}px`,"--zen-art-size":`${portrait.art}px`,"--zen-inset":`${portrait.inset}px`,"--zen-meta-top":`${portrait.metaTop}px`,"--zen-meta-h":`${portrait.metaH}px`,"--zen-seek-top":`${portrait.seekTop}px`,"--zen-transport-top":`${portrait.transportCenter-portrait.transportH/2}px`,"--zen-transport-h":`${portrait.transportH}px`,"--zen-transport-w":`${portrait.transportW}px`,"--zen-tools-bottom":`${portrait.toolsBottom}px`,"--zen-tools-w":`${portrait.toolsW}px`,overscrollBehavior:"none",touchAction:isLyricsOpen?"pan-y":"none",
            } as React.CSSProperties}>
              {/* Fluid mesh background (fixed size → never re-layouts while the shell resizes) */}
              <motion.div
                className="zenify-mobile-mesh pointer-events-none absolute inset-0 z-0 overflow-hidden bg-[#121214]"
                style={{ opacity: m.meshOp }}
              >
                <DynamicBackground surface="fullPlayer" paused={moving} coverUrl={shown.cover} palette={shown.id === currentTrack.id ? currentTrack.palette : undefined} />
                <div
                  className="absolute inset-0 bg-black transition-opacity duration-[350ms] motion-reduce:transition-none"
                  style={{ opacity: isLyricsOpen ? 0 : 0.42, transitionTimingFunction: "cubic-bezier(.215,.61,.355,1)" }}
                />
              </motion.div>

              {/* Grabber handle (drag down to close or tap) */}
              <motion.div
                onPanStart={sheetPanStart}
                onPan={sheetPan}
                onPanEnd={sheetPanEnd}
                onTap={()=>closeSheet()} role="button" tabIndex={0} aria-label="Close full screen player"
                onKeyDown={e=>{if(e.key==="Enter"||e.key===" "){e.preventDefault();closeSheet();}}}
                className="relative z-30 flex shrink-0 cursor-grab touch-none items-center justify-center pb-3 pt-[calc(env(safe-area-inset-top,0px)+12px)] active:cursor-grabbing"
                style={{ opacity: m.grabOp, pointerEvents: m.grabPE as any }}
              >
                <div className="h-[5px] w-9 rounded-full bg-white/35" />
              </motion.div>

              {/* Middle region: artwork slot / compact header / lyrics */}
              <motion.div
                className="relative z-10 flex min-h-0 flex-1 items-center justify-center px-6 zen-native-region"
                style={{ touchAction: isLyricsOpen ? "pan-y" : "none", overscrollBehavior: "none" }}
                onPanStart={!isLyricsOpen ? onArtPanStart : undefined}
                onPan={!isLyricsOpen ? onArtPan : undefined}
                onPanEnd={!isLyricsOpen ? onArtPanEnd : undefined}
                onTap={
                  !isLyricsOpen
                    ? () => {
                        if (artPanGesture.current === "none") setIsLyricsOpen(true);
                      }
                    : undefined
                }
              >
                {/* Invisible slot: defines where the big artwork lives. Always laid out. */}
                <div
                  className="pointer-events-none shrink-0 zen-native-art-slot"
                  style={{
                    width: portrait.art,
                    aspectRatio: "1",
                  }}
                />

                {/* Compact header (lyrics mode): artwork glides here, text rises in */}
                <motion.div
                  onPanStart={sheetPanStart}
                  onPan={sheetPan}
                  onPanEnd={sheetPanEnd}
                  className="absolute inset-x-0 top-0 z-20 flex touch-none items-start gap-3 px-6 pt-1"
                  style={{
                    height: HEADER_H,
                    opacity: m.headOp,
                    visibility:m.headVisibility as any,
                    y: m.headY,
                    pointerEvents: isLyricsOpen ? "auto" : "none",
                  }}
                >
                  <div
                    className="h-14 w-14 shrink-0 cursor-pointer"
                    onClick={() => setIsLyricsOpen(false)}
                    title="Back to artwork"
                  />
                  <div className="flex h-14 min-w-0 flex-1 flex-col justify-center">
                    <Marquee key={`ht-${currentTrack.id}`} align="left">
                      <span className="pl-px text-[15px] font-bold leading-[20px] tracking-[-0.25px] text-white">
                        {currentTrack.title}
                      </span>
                    </Marquee>
                    <Marquee key={`ha-${currentTrack.id}`} align="left">
                      <span className="pl-px text-[14px] leading-[19px] text-white/62">
                        <ArtistLinks track={currentTrack} maxArtists={3} onClick={()=>closeSheet()} />
                      </span>
                    </Marquee>
                  </div>
                  <div
                    className="flex h-14 shrink-0 items-center gap-2"
                    onPointerDown={(e) => e.stopPropagation()}
                  >
                    <SpringButton className={cn("h-8 w-8 rounded-full", liked ? "bg-white/80 text-black/60" : "bg-white/15 text-white/75")} title={liked ? "Remove favorite" : "Favorite"} aria-pressed={liked} onClick={toggleLike}><SFStar size={17} filled={liked}/></SpringButton>
                    <TrackMenu track={currentTrack} onLeave={leaveTo} />
                  </div>
                </motion.div>

                {/* Lyrics */}
                <motion.div
                  className="absolute inset-x-0 bottom-0"
                  style={{ top: HEADER_H, opacity: m.lyricsOp, y: m.lyricsY, visibility:m.lyricsVisibility as any, pointerEvents: isLyricsOpen ? "auto" : "none" }}
                >
                  <AnimatePresence>
                    {isLyricsOpen && (
                      <motion.div
                        key="lyrics"
                        initial={{ opacity: 1 }}
                        animate={{ opacity: 1 }}
                        exit={{ opacity: 0 }}
                        transition={{ opacity: { duration: 0.11 } }}
                        className="absolute inset-0"
                      >
                        <div
                          className="ps-t-soft h-full w-full"
                          style={{
                            transform: idle ? "scale(1.05)" : "scale(1)",
                            transformOrigin: "50% 38%",
                          }}
                        >
                          <LyricsView
                            trackId={currentTrack.id}
                            title={currentTrack.title}
                            artist={currentTrack.artist?.name}
                            rawLyrics={currentTrack.lyrics}
                            isLyricsOpen={isLyricsOpen && bodyActive}
                            isMobile={true}
                            isFullscreen={true}
                            isIdle={idle}
                            duration={duration}
                            transparent={true}
                            onUserScrollChange={setIsUserScrollingLyrics}
                          />
                        </div>
                      </motion.div>
                    )}
                  </AnimatePresence>
                </motion.div>
              </motion.div>

              {/* Bottom block: track info, seekbar, playback actions.
                  Each group has an OUTER wrapper (drag-driven rise + fade) and an INNER wrapper
                  (idle / lyrics collapse) so the two animations never fight over one property. */}
              <div
                className="relative z-10 shrink-0 zen-native-controls"
                style={{ touchAction: isLyricsOpen ? "pan-y" : "none" }}
              >
                {/* Meta (title / artist / like / more) */}
                <motion.div className="zen-native-meta" style={{ opacity: m.metaOp, y: m.metaY, visibility:m.controlsVisibility as any }}>
                  <AnimatePresence initial={false}>
                    {!isLyricsOpen && (
                      <motion.div
                        key="meta"
                        initial={{ height: 0, opacity: 0, marginBottom: 0 }}
                        animate={{
                          height: idle ? 0 : "auto",
                          opacity: idle ? 0 : 1,
                          marginBottom: idle ? 0 : 12,
                        }}
                        exit={{ height: 0, opacity: 0, marginBottom: 0 }}
                        transition={{
                          height: { type: "spring", stiffness: 300, damping: 30 },
                          opacity: { duration: 0.25 },
                          marginBottom: { type: "spring", stiffness: 300, damping: 30 },
                        }}
                        className="flex items-center gap-3 overflow-hidden"
                        style={{ pointerEvents: idle ? "none" : "auto" }}
                      >
                        <div className="min-w-0 flex-1">
                          <AnimatePresence mode="wait" initial={false}>
                            <motion.div
                              key={currentTrack.id}
                              initial={{ opacity: 0, y: 8 }}
                              animate={{ opacity: 1, y: 0 }}
                              exit={{ opacity: 0, y: -8 }}
                              transition={{ duration: 0.2 }}
                            >
                              <Marquee align="left">
                                <span
                                  className="cursor-pointer pl-px text-[20px] font-bold leading-[24px] tracking-[-0.4px] text-white"
                                  onClick={() => leaveTo(`/track/${currentTrack.id}`)}
                                >
                                  {currentTrack.title}
                                </span>
                              </Marquee>
                              <Marquee align="left">
                                <span className="pl-px text-[15px] font-normal leading-[20px] text-white/60">
                                  <ArtistLinks
                                    track={currentTrack}
                                    maxArtists={3}
                                    linkClassName="text-white/60 hover:text-white transition-colors"
                                    onClick={()=>closeSheet()}
                                  />
                                </span>
                              </Marquee>
                            </motion.div>
                          </AnimatePresence>
                        </div>
                        <div className="flex shrink-0 items-center gap-2">
                          <SpringButton className={cn("h-7 w-7 rounded-full", liked ? "bg-white/80 text-black/60" : "bg-white/15 text-white/75")} title={liked ? "Remove favorite" : "Favorite"} aria-pressed={liked} onClick={toggleLike}><SFStar size={16} filled={liked}/></SpringButton>
                          <TrackMenu track={currentTrack} onLeave={leaveTo} />
                        </div>
                      </motion.div>
                    )}
                  </AnimatePresence>
                </motion.div>

                {/* Scrubber */}
                <motion.div className="zen-native-seek" style={{ opacity: m.scrubOp, y: m.scrubY, visibility:m.controlsVisibility as any }}>
                  <motion.div
                    animate={{
                      height: hideScrubber ? 0 : "auto",
                      opacity: hideScrubber ? 0 : 1,
                      marginTop: hideScrubber ? 0 : idle ? 4 : 0,
                    }}
                    transition={{
                      height: { type: "spring", stiffness: 300, damping: 30 },
                      opacity: { duration: 0.25 },
                      marginTop: { type: "spring", stiffness: 300, damping: 30 },
                    }}
                    className="mx-auto w-full max-w-[420px] overflow-hidden"
                    style={{ pointerEvents: hideScrubber ? "none" : "auto" }}
                  >
                    <MobileScrubber isLyricsOpen={isLyricsOpen} referenceStyle />
                  </motion.div>
                </motion.div>

                {/* Transport + secondary tools */}
                <motion.div className="zen-native-transport" style={{ opacity: m.transOp, y: m.transY, visibility:m.controlsVisibility as any }}>
                  <motion.div
                    animate={{
                      height: hideTransport ? 0 : "auto",
                      opacity: hideTransport ? 0 : 1,
                      marginTop: hideTransport ? 0 : 12,
                    }}
                    transition={{
                      height: { type: "spring", stiffness: 300, damping: 30 },
                      opacity: { duration: 0.25 },
                      marginTop: { type: "spring", stiffness: 300, damping: 30 },
                    }}
                    className="mx-auto w-full max-w-[420px] overflow-hidden"
                    style={{ pointerEvents: hideTransport ? "none" : "auto" }}
                  >
                    <div className="flex items-center justify-center gap-6 zen-native-transport-row">
                      <SpringButton whileTap={NATIVE_PRESS} transition={NATIVE_RELEASE} onClick={handlePrev} className="h-[64px] w-[60px] text-white" title="Previous">
                        <SwiftUIBackward size={40} fill="currentColor" />
                      </SpringButton>
                      <PlayPauseButton
                        isPlaying={isPlaying}
                        onToggle={togglePlay}
                        size={54}
                        className="h-[72px] w-[72px]"
                      />
                      <SpringButton whileTap={NATIVE_PRESS} transition={NATIVE_RELEASE} onClick={handleNext} className="h-[64px] w-[60px] text-white" title="Next">
                        <SwiftUIForward size={40} fill="currentColor" />
                      </SpringButton>
                    </div>

                    
                    {/* Secondary Tools: FX, Lyrics, Queue */}
                    <div className="zen-native-tools flex items-center justify-between">
                      <PlateButton
                        size={44}
                        active={isAudioFxOpen}
                        onClick={() => setAudioFxOpen(!isAudioFxOpen)}
                        title="Studio FX"
                      >
                        <SFFx size={22} />
                      </PlateButton>
                      <PlateButton
                        size={44}
                        active={isLyricsOpen}
                        onClick={() => setIsLyricsOpen(!isLyricsOpen)}
                        title="Lyrics"
                      >
                        <SFLyrics size={22} filled={isLyricsOpen} />
                      </PlateButton>
                      <PlateButton
                        size={44}
                        active={isQueueOpen}
                        onClick={() => setIsQueueOpen(!isQueueOpen)}
                        title="Queue"
                      >
                        <SwiftUIQueue size={24} stroke="currentColor" />
                      </PlateButton>
                    </div>
                  </motion.div>
                </motion.div>
              </div>
            </div>
          </div>
        </motion.div>
      )}
      {/* One persistent artwork node: no remount, decode or crossfade at the mini/full handoff. */}
      <motion.div key="flying-cover" aria-hidden="true" className="fixed left-0 top-0 pointer-events-none overflow-hidden bg-zinc-800 zen-native-flying-cover" style={{zIndex:showSheet?1101:301,visibility:hidePlayer&&!showSheet?"hidden":"visible",width:ART_BASE,height:ART_BASE,x:m.artX,y:m.artY,scale:m.artS,borderRadius:m.artR,clipPath:m.artClip,transformOrigin:"0 0",boxShadow:"0 0 0 1px #ffffff18, 0 12px 28px #0005"}}>{art}</motion.div>
    </MotionConfig>
  );
}