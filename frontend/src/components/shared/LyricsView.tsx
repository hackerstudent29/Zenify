"use client";

import React from "react";
import { useMotionValue, motion } from "framer-motion";
import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { cn } from "@/lib/utils";
import { ScrollText, Music2 } from "lucide-react";
import { LiquidLyricsLine, LyricsStyles, lyricRuns } from "./LiquidLyricsLine";
import { clamp, travel, criticalSpring, easeInOut, prepareTimeline, drift, lineEnd, INTERLUDE_MIN } from "./nativeLyricsMotion";
import { LyricsToolbar, LyricsSyncPill } from "./LyricsToolbar";
import { transliterateLineRuleBased, transliterateTextRuleBased } from "@/lib/indic-transliterator";
import { audioEngine } from "@/lib/audio-engine";
import { usePlayerStore } from "@/store/player";
import { fetchNativeLyrics, getLyricsProvider, lyricsKey, type LyricsProvider, type NativeLyricsData } from "@/lib/nativeLyrics";

interface LyricsViewProps {
  trackId: string;
  title: string;
  artist: string;
  isLyricsOpen: boolean;
  rawLyrics?: string;
  isMobile?: boolean;
  isIdle?: boolean;
  duration?: number;
  isFullscreen?: boolean;
  isSidebar?: boolean;
  transparent?: boolean;
  albumArt?: string;
  onUserScrollChange?: (scrolling: boolean) => void;
  onClose?: () => void;
}

export function cleanLyricText(text: string): string {
  if (!text) return "";
  const trimmed = text.trim();
  if (trimmed === "• • •") return "• • •";
  if (/^(\[|\()?\s*(instrumental|music|solo|interlude|guitar solo|bgm|musical interlude)\s*(\]|\))?$/i.test(trimmed)) return "• • •";
  if (/Português|Türkçe|Español|Việt|Italiano|Français|Deutsch/i.test(text)) return "";
  if (/^\d+$/.test(trimmed)) return "";
  if (trimmed.toLowerCase() === "lyrics") return "";
  if (text.toLowerCase().includes("lyrics") && text.length < 60 && text.toLowerCase().endsWith("lyrics")) return "";

  return text
    .replace(/<[^>]+>/g, " ")
    .replace(/\[\d{1,2}:\d{2}[^\]]*\]/g, " ")
    .replace(/\[\s*(chorus|verse|intro|outro|bridge|male|female|view|vocal|hook|pre-chorus|refrain|spoken)[^\]]*\]/gi, "")
    .replace(/\(\s*(chorus|verse|intro|outro|bridge|male|female|view|vocal|hook|pre-chorus|refrain|spoken)([^)]*?)\)/gi, "")
    .replace(/^\s*(chorus|verse|intro|outro|bridge|male|female|view|vocal|hook|pre-chorus|refrain|singer)\s*:\s*/gi, "")
    .replace(/\b(chorus|verse|intro|outro|bridge|male|female|view|vocal|hook|pre-chorus|refrain)\b/gi, "")
    .replace(/\(\s*\)/g, "")
    .replace(/([,;:!?])([A-Za-z0-9\u0B80-\u0D7F])/g, "$1 $2")
    .replace(/\s+/g, " ")
    .trim();
}

const WINDOW = 9;
const WINDOW_SB = 7;

export function LyricsView({
  trackId, title, artist, isLyricsOpen, rawLyrics, isMobile, isSidebar, isIdle, duration,
  isFullscreen, transparent, onUserScrollChange, onClose,
}: LyricsViewProps) {

  const [selected, setSelected] = React.useState<{id:string;provider:LyricsProvider}>(()=>({id:trackId,provider:getLyricsProvider(trackId)}));
  const provider=selected.id===trackId?selected.provider:getLyricsProvider(trackId);
  React.useEffect(()=>{const listen=(e:Event)=>{const d=(e as CustomEvent).detail;if(d?.id===trackId)setSelected({id:trackId,provider:d.provider});};window.addEventListener("zenify:lyrics-provider",listen);return()=>window.removeEventListener("zenify:lyrics-provider",listen);},[trackId]);
  const currentTrack = usePlayerStore((s) => s.currentTrack);

  const albumName = (typeof currentTrack?.album === 'string' ? currentTrack?.album : currentTrack?.album?.title) || (currentTrack as any)?.albumTitle;
  const rawLang = ((currentTrack as any)?.language || (currentTrack as any)?.vibeProfile?.language || (currentTrack as any)?.languageName || '').toLowerCase().trim();
  const titleLower = (currentTrack?.title || title || '').toLowerCase();
  const albumLower = (typeof currentTrack?.album === 'string' ? currentTrack?.album : currentTrack?.album?.title || albumName || '').toLowerCase();

  const detectedTitleLang =
    titleLower.includes('tamil') || albumLower.includes('tamil') ? 'tamil' :
    titleLower.includes('telugu') || albumLower.includes('telugu') ? 'telugu' :
    titleLower.includes('hindi') || albumLower.includes('hindi') ? 'hindi' :
    titleLower.includes('malayalam') || albumLower.includes('malayalam') ? 'malayalam' :
    titleLower.includes('kannada') || albumLower.includes('kannada') ? 'kannada' :
    titleLower.includes('punjabi') || albumLower.includes('punjabi') ? 'punjabi' : undefined;

  const trackLang = (rawLang && rawLang !== 'english' && rawLang !== 'other') ? rawLang : detectedTitleLang;

  const rawArtist = artist || currentTrack?.artist?.name || (currentTrack as any)?.primaryArtists || '';
  const effectiveArtist = /^(unknown(\s+artist)?|various(\s+artists)?|zenify(\s+music)?|n\/a|none)$/i.test(rawArtist.trim()) ? '' : rawArtist.trim();

  /* Provider data only: do not hydrate from old track-level AI/legacy lyrics. */
  const {data,isLoading}=useQuery<NativeLyricsData>({
    queryKey:lyricsKey(trackId,provider),
    queryFn:({signal})=>fetchNativeLyrics({id:trackId,title,artist:effectiveArtist,album:albumName,duration:duration||currentTrack?.duration,language:trackLang,youtubeId:currentTrack?.id===trackId?currentTrack.youtubeId:undefined},provider,{signal,progress:true}),
    enabled:isLyricsOpen&&!!trackId&&!!title,
    staleTime:30*60_000,gcTime:24*60*60_000,
    refetchOnWindowFocus:false,retry:1,
    refetchInterval:(query)=>query.state.data?.status==='processing'&&query.state.status!=='error'?750:false,
  });

  const [isRomanized, setIsRomanized] = React.useState<boolean>(() => {
    if (typeof window === "undefined") return false;
    try { return localStorage.getItem("zenify_lyrics_lang_mode") === "romanized"; } catch { return false; }
  });

  const romanizedSynced = data?.romanizedSyncedLyrics;
  const romanizedPlain = data?.romanizedLyrics;
  const romanizedLang = data?.romanizedLang;

  const hasRomanized = Boolean(
    (Array.isArray(romanizedSynced) && romanizedSynced.length > 0) ||
    (typeof romanizedPlain === "string" && romanizedPlain.trim().length > 0)
  );

  const hasRegionalScript = React.useMemo(() => {
    const sample = [
      data?.plainLyrics || "",
      ...(data?.syncedTokens?.map((t: any) => t.text) || []),

      title || "",
    ].join(" ");
    return /[\u0900-\u0D7F]/.test(sample);
  }, [data?.plainLyrics, data?.syncedTokens, title]);

  const canTranslate = hasRomanized || hasRegionalScript;

  const handleModeChange = (romanized: boolean) => {
    setIsRomanized(romanized);
    try { localStorage.setItem("zenify_lyrics_lang_mode", romanized ? "romanized" : "original"); } catch {}

  };

  const romanizedLabel = React.useMemo(() => {
    const lang = (romanizedLang || "").toLowerCase();
    if (lang.includes("ta") || lang.includes("tamil")) return "Tanglish";
    if (lang.includes("hi") || lang.includes("hindi")) return "Hinglish";
    if (lang.includes("te") || lang.includes("telugu")) return "Tenglish";
    if (lang.includes("kn") || lang.includes("kannada")) return "Kanglish";
    if (lang.includes("ml") || lang.includes("malayalam")) return "Manglish";
    if (lang.includes("bn") || lang.includes("bengali")) return "Benglish";
    if (lang.includes("pa") || lang.includes("punjabi")) return "Punjabi";
    if (lang.includes("gu") || lang.includes("gujarati")) return "Gujlish";
    const sample = [data?.plainLyrics || "", ...(data?.syncedTokens?.map((t: any) => t.text) || []), title || ""].join(" ");
    for (const ch of sample) {
      const code = ch.charCodeAt(0);
      if (code >= 0x0B80 && code <= 0x0BFF) return "Tanglish";
      if (code >= 0x0900 && code <= 0x097F) return "Hinglish";
      if (code >= 0x0C00 && code <= 0x0C7F) return "Tenglish";
      if (code >= 0x0C80 && code <= 0x0CFF) return "Kanglish";
      if (code >= 0x0D00 && code <= 0x0D7F) return "Manglish";
      if (code >= 0x0980 && code <= 0x09FF) return "Benglish";
      if (code >= 0x0A00 && code <= 0x0A7F) return "Punjabi";
      if (code >= 0x0A80 && code <= 0x0AFF) return "Gujlish";
    }
    return "Tanglish";
  }, [romanizedLang, data?.plainLyrics, data?.syncedTokens, title]);

  React.useEffect(()=>{
    if(data?.status==='available'&&usePlayerStore.getState().currentTrack?.id===trackId){
      usePlayerStore.getState().updateCurrentTrackData({id:trackId,synced_lyrics:data.syncedTokens,lyrics:data.plainLyrics,sync_source:data.source,romanizedLyrics:data.romanizedLyrics,romanizedSyncedLyrics:data.romanizedSyncedLyrics,romanizedLang:data.romanizedLang});
    }
  },[data,trackId]);

  // Romanized text is always anchored to the original timestamps so both languages stay in sync
  const activeData = React.useMemo(() => {
    const baseSynced = data?.syncedTokens || [];
    if (!isRomanized) return baseSynced;

    if (baseSynced.length > 0) {
      const romLines = typeof romanizedPlain === "string" && romanizedPlain.trim().length > 0
        ? romanizedPlain.split("\n").map((l) => l.trim()).filter(Boolean)
        : null;
      const hasPre = Array.isArray(romanizedSynced) && romanizedSynced.length > 0;
      return baseSynced.map((token: any, idx: number) => {
        const pre = hasPre ? romanizedSynced[idx] : null;
        const text = pre?.text || (romLines && romLines[idx]) || transliterateLineRuleBased(token.text || "");
        const words = token.words?.map((w: any, wi: number) => ({
          ...w,
          word: (pre?.words && pre.words[wi]?.word) || transliterateLineRuleBased(w.word || ""),
        }));
        return { ...token, text, words: words || token.words };
      });
    }
    if (Array.isArray(romanizedSynced) && romanizedSynced.length > 0) return romanizedSynced;
    return [];
  }, [isRomanized, romanizedSynced, romanizedPlain, data?.syncedTokens]);

  const [isPlainMode, setIsPlainMode] = React.useState<boolean>(() => {
    if (typeof window === "undefined") return false;
    try { return localStorage.getItem("zenify_lyrics_plain_mode") === "true"; } catch { return false; }
  });

  const togglePlainMode = () => {
    setIsPlainMode((prev) => {
      const next = !prev;
      try { localStorage.setItem("zenify_lyrics_plain_mode", String(next)); } catch {}
      return next;
    });
  };

  const activePlainLyrics = React.useMemo(() => {
    if (!isRomanized) return data?.plainLyrics;
    if (typeof romanizedPlain === "string" && romanizedPlain.trim().length > 0) return romanizedPlain;
    if (data?.plainLyrics) return transliterateTextRuleBased(data.plainLyrics);
    return data?.plainLyrics;
  }, [isRomanized, romanizedPlain, data?.plainLyrics]);

  const processedLines = React.useMemo(() => {
    if (data?.source === "INSTRUMENTAL" || activePlainLyrics?.trim().toLowerCase() === "instrumental") {
      return [{ time: 0, endTime: duration || usePlayerStore.getState().duration || 4, text: "• • •", isInstrumental: true, isInterlude: true }] as any[];
    }

    if (isPlainMode && activeData && activeData.length > 0) {
      return activeData.map((line: any) => ({
        time: -999999,
        text: cleanLyricText(line.text),
        isUnsynced: true,
        isBackground: line.isBackground
      })).filter((l: any) => l.text.length > 0);
    }

    if ((!activeData || activeData.length === 0) && activePlainLyrics && activePlainLyrics.trim() !== "") {
      const rawLines = activePlainLyrics.split("\n").map((l: string) => l.trim()).filter((l: string) => l.length > 0);
      const expanded: string[] = [];
      for (const line of rawLines) {
        const ws = line.split(/\s+/);
        if (ws.length > 8 || line.length > 50) {
          const mid = Math.ceil(ws.length / 2);
          expanded.push(ws.slice(0, mid).join(" "), ws.slice(mid).join(" "));
        } else expanded.push(line);
      }
      return expanded
        .map((line) => ({ time: -999999, text: cleanLyricText(line), isUnsynced: true }))
        .filter((l) => l.text.length > 0) as any[];
    }

    if (!activeData || !Array.isArray(activeData)) return [];
    const base = activeData
      .map((line: any) => ({ ...line, time: parseFloat(line.time || 0), text: cleanLyricText(line.text) }))
      .filter((l: any) => l.text.length > 0)
      .sort((a: any, b: any) => a.time - b.time);

    const result: any[] = [];
    const trackDur = duration || usePlayerStore.getState().duration || 0;
    let occupiedUntil = 0;
    for (let i = 0; i < base.length; i++) {
      const cur = base[i];
      const isInterlude = cur.text === "• • •";
      if (!isInterlude && cur.time - occupiedUntil >= INTERLUDE_MIN) {
        result.push({time: occupiedUntil, endTime: cur.time, text: "• • •", isInterlude: true});
      }
      const endTime = isInterlude && !cur.endTime && base[i+1] ? base[i+1].time : lineEnd(cur, base[i+1]);
      result.push({...cur, endTime, isInterlude, isBackground: !isInterlude && (!!cur.isBackground || /^\s*[(\[].*[)\]]\s*$/.test(cur.text))});
      occupiedUntil = Math.max(occupiedUntil, endTime);
    }
    if (result.length && trackDur - occupiedUntil >= INTERLUDE_MIN) {
      result.push({time: occupiedUntil, endTime: trackDur, text: "• • •", isInterlude: true});
    }
    return result;
  }, [activeData, activePlainLyrics, duration, data?.source, isPlainMode]);

  const isUnsyncedSet = !!processedLines[0]?.isUnsynced;

  /* ───────────────────────── clock ───────────────────────── */
  const lyricsOffsetMs = currentTrack?.lyricsOffset || 0;
  const offsetRef = React.useRef(lyricsOffsetMs / 1000);
  React.useEffect(() => { offsetRef.current = lyricsOffsetMs / 1000; }, [lyricsOffsetMs]);

  const initialTime = React.useMemo(() => {
    const audio = audioEngine.getActiveAudioElement();
    const t = audio && Number.isFinite(audio.currentTime) ? audio.currentTime : usePlayerStore.getState().currentTime;
    return Math.max(0, t + (currentTrack?.lyricsOffset || 0) / 1000);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [trackId]);
  const smoothTimeValue = useMotionValue(initialTime);
  const isSeekingRef = React.useRef(false);

  const setLyricsOffsetStore = usePlayerStore((s) => s.setLyricsOffset);
  const offsetDebounce = React.useRef<any>(null);
  const handleOffsetChange = React.useCallback((deltaMs: number) => {
    if (!trackId) return;
    const next = deltaMs === 0 ? 0 : lyricsOffsetMs + deltaMs;
    setLyricsOffsetStore(next);
    if (offsetDebounce.current) clearTimeout(offsetDebounce.current);
    offsetDebounce.current = setTimeout(() => {
      api.post(`tracks/${trackId}/lyrics-offset`, { offset: next }).catch(console.error);
    }, 500);
  }, [trackId, lyricsOffsetMs, setLyricsOffsetStore]);

  /* One native scroll position, just like Flutter. No per-line competing springs. */
  const containerRef = React.useRef<HTMLDivElement>(null);
  const rowEls = React.useRef<(HTMLDivElement | null)[]>([]);
  const stationary = useMotionValue(0);
  const linesRef = React.useRef<any[]>(processedLines);
  linesRef.current = processedLines;
  const windowSize = isSidebar ? WINDOW_SB : WINDOW;
  const [activeIndex, setActiveIndex] = React.useState(-1);
  const [activeSet, setActiveSet] = React.useState<number[]>([]);
  const schedule=React.useMemo(()=>prepareTimeline(processedLines),[processedLines]);
  const [shown,setShown]=React.useState<number[]>([]);
  const lastCue=React.useRef<ReturnType<typeof schedule.at>|null>(null);
  const rowRefs=React.useMemo(()=>processedLines.map((_,i)=>(el:HTMLDivElement|null)=>{rowEls.current[i]=el}),[processedLines]);
  const onTap=React.useRef<(i:number)=>void>(()=>{});
  const taps=React.useMemo(()=>processedLines.map((_,i)=>()=>onTap.current(i)),[processedLines]);
  const drifting=React.useRef<HTMLDivElement[]>([]);
  const activeRef = React.useRef(-1);
  const [reduced, setReduced] = React.useState(() =>
    typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches
  );
  const [containerHeight, setContainerHeight] = React.useState(360);
  const [isUserScrolling, setIsUserScrolling] = React.useState(false);
  const manualRef = React.useRef(false);
  const userScrolledRef = React.useRef(false);
  const idleTimer = React.useRef<ReturnType<typeof setTimeout> | null>(null);
  const touchTimer = React.useRef<ReturnType<typeof setTimeout> | null>(null);
  const guardUntil = React.useRef(0);
  const scrollFrame = React.useRef(0);
  const stopGlide = React.useCallback(() => { cancelAnimationFrame(scrollFrame.current); scrollFrame.current = 0;
    for(const row of drifting.current)row.style.transform="";
    drifting.current=[];
  }, []);
  React.useEffect(() => {
    const query = window.matchMedia("(prefers-reduced-motion: reduce)");
    const change = () => setReduced(query.matches);
    query.addEventListener("change", change);
    return () => query.removeEventListener("change", change);
  }, []);
  const goTo = React.useCallback((i: number, instant = false, tapped = false) => {
    if (manualRef.current) return;
    const el=containerRef.current, row=rowEls.current[Math.max(0,i)];
    if (!el || !row || linesRef.current[0]?.isUnsynced) return;
    // Reserve space for the website toolbar above the native focus position.
    let top=row.offsetTop-56-(i>0?44:4);
    for(let k=0;k<i;k++){
      const prev=rowEls.current[k];
      if(prev?.dataset.closed==="true")top-=Math.max(0,prev.offsetHeight-schedule.rows[k].reserve);
    }
    const target=clamp(top,0,Math.max(0,el.scrollHeight-el.clientHeight));
    stopGlide(); const from=el.scrollTop, delta=target-from;
    if (instant || Math.abs(delta)<.75 || window.matchMedia('(prefers-reduced-motion: reduce)').matches) { el.scrollTop=target; return; }
    const line=linesRef.current[Math.max(0,i)];
    const forward=delta>0&&!tapped&&!line?.isInterlude;
    const base=clamp(580+Math.abs(delta)*.72,580,920);
    const until=(line?.time??0)-smoothTimeValue.get();
    const ms=forward?(until>0?Math.min(base,clamp((until-.08)*1000,480,base)):base):tapped?clamp(560+Math.abs(delta)*.35,560,960):clamp(630+Math.abs(delta)*.52,650,1050);
    const curve=forward?travel:tapped?easeInOut:criticalSpring;
    const followers:{node:HTMLDivElement;distance:number}[]=[];
    if(forward && i>=0){
      for(let k=i+1;k<schedule.rows.length;k++){
        const distance=schedule.distance(k,i);
        if(distance>6)break;
        const node=rowEls.current[k];
        if(node && distance>0 && node.dataset.closed!=="true" && !linesRef.current[k].isInterlude)
          followers.push({node,distance});
      }
    }
    drifting.current=followers.map(f=>f.node);
    const start=performance.now();
    const step=(now:number)=>{
      const q=clamp((now-start)/ms);
      el.scrollTop=from+delta*curve(q);
      for(const {node,distance} of followers){
        const dy=drift(q,distance,delta,ms);
        node.style.transform=dy ? `translate3d(0,${dy}px,0)` : "";
      }
      if(q<1&&!manualRef.current)scrollFrame.current=requestAnimationFrame(step);
      else stopGlide();
    };
    scrollFrame.current=requestAnimationFrame(step);
  }, [stopGlide,smoothTimeValue,schedule]);
  React.useLayoutEffect(() => {
    if (reduced && isLyricsOpen) goTo(activeRef.current, true);
  }, [reduced, isLyricsOpen, goTo]);
  const exitManual=React.useCallback(()=>{if(idleTimer.current)clearTimeout(idleTimer.current);manualRef.current=false;userScrolledRef.current=false;setIsUserScrolling(false);goTo(activeRef.current,false,true);},[goTo]);
  const restartIdle=React.useCallback(()=>{if(idleTimer.current)clearTimeout(idleTimer.current);idleTimer.current=setTimeout(exitManual,5000);},[exitManual]);
  const enterManual=React.useCallback((silent:boolean)=>{stopGlide();manualRef.current=true;if(!silent)setIsUserScrolling(true);},[stopGlide]);
  React.useEffect(()=>{onUserScrollChange?.(isUserScrolling)},[isUserScrolling,onUserScrollChange]);
  const publish=React.useCallback((t:number,playing:boolean,instant=false)=>{
    const lines=linesRef.current;if(!lines.length||lines[0]?.isUnsynced)return;
    const state=schedule.at(t,playing);
    if(!instant && state===lastCue.current)return;
    lastCue.current=state;
    setActiveSet(state.active);
    setShown(state.shown);
    activeRef.current=state.focus;
    setActiveIndex(state.focus);
    if(instant)goTo(state.focus,true);
  },[goTo,schedule]);
  React.useLayoutEffect(()=>{if(isLyricsOpen&&!isSeekingRef.current)goTo(activeIndex);},[activeIndex,goTo,isLyricsOpen]);
  React.useLayoutEffect(()=>{
    if(!isLyricsOpen)return;
    manualRef.current=false;setIsUserScrolling(false);lastCue.current=null;setActiveSet([]);activeRef.current=-1;
    const audio=audioEngine.getActiveAudioElement();const t=Math.max(0,(audio&&Number.isFinite(audio.currentTime)?audio.currentTime:usePlayerStore.getState().currentTime)+offsetRef.current);
    smoothTimeValue.set(t);publish(t,false,true);
    return stopGlide;
  },[trackId,processedLines,isLyricsOpen,publish,stopGlide,smoothTimeValue]);
  React.useLayoutEffect(()=>{goTo(activeRef.current,true);},[containerHeight,goTo]);

  React.useEffect(()=>{
    const el=containerRef.current;if(!el||!isLyricsOpen)return;
    let alive=true;const sync=()=>{if(!alive)return;setContainerHeight(el.clientHeight||360);};sync();
    const ro=new ResizeObserver(sync);ro.observe(el);document.fonts?.ready.then(()=>{if(alive)goTo(activeRef.current,true)});
    return()=>{alive=false;ro.disconnect();};
  },[isLoading,processedLines.length,isLyricsOpen,goTo]);
  React.useEffect(()=>{const el=containerRef.current;if(!el)return;const wheel=()=>{enterManual(false);userScrolledRef.current=true;restartIdle();};el.addEventListener('wheel',wheel,{passive:true});return()=>el.removeEventListener('wheel',wheel);},[enterManual,restartIdle,isLoading,processedLines.length,isLyricsOpen]);
  const onScroll=()=>{if(manualRef.current){userScrolledRef.current=true;setIsUserScrolling(true);restartIdle();}};
  const onTouchStart=()=>{if(touchTimer.current)clearTimeout(touchTimer.current);if(idleTimer.current)clearTimeout(idleTimer.current);userScrolledRef.current=false;enterManual(true);};
  const onTouchEnd=()=>{if(!userScrolledRef.current)touchTimer.current=setTimeout(()=>{if(!userScrolledRef.current)exitManual();},160);else restartIdle();};
  React.useEffect(()=>()=>{stopGlide();if(idleTimer.current)clearTimeout(idleTimer.current);if(touchTimer.current)clearTimeout(touchTimer.current);if(offsetDebounce.current)clearTimeout(offsetDebounce.current);},[stopGlide]);
  /* Media time is the source of truth. Only visible active words subscribe to frames. */
  React.useEffect(()=>{
    if(!isLyricsOpen||!processedLines.length||isUnsyncedSet)return;
    let raf=0,last=NaN,lastPlaying=false;
    const wake=()=>{if(!raf&&!document.hidden)raf=requestAnimationFrame(tick);};
    const tick=()=>{
      raf=0;
      if(document.hidden)return;
      if(usePlayerStore.getState().isPlaying||isSeekingRef.current)wake();
      if(isSeekingRef.current)return;
      const store=usePlayerStore.getState(),audio=audioEngine.getActiveAudioElement();
      const real=audio&&!audio.paused&&Number.isFinite(audio.currentTime)?audio.currentTime:store.currentTime;
      const t=Math.max(0,real+offsetRef.current);if(!Number.isFinite(t))return;
      const jump=Number.isFinite(last)&&Math.abs(t-last)>.8;
      if(t!==last||store.isPlaying!==lastPlaying){smoothTimeValue.set(t);publish(t,store.isPlaying&&!jump,jump);last=t;lastPlaying=store.isPlaying;}
    };
    const unsubscribe=usePlayerStore.subscribe((s,prev)=>{
      if(s.isPlaying!==prev.isPlaying||(!s.isPlaying&&s.currentTime!==prev.currentTime))wake();
    });
    document.addEventListener("visibilitychange",wake);
    wake();
    return()=>{unsubscribe();cancelAnimationFrame(raf);document.removeEventListener("visibilitychange",wake);};
  },[isLyricsOpen,trackId,smoothTimeValue,publish,processedLines,isUnsyncedSet,lyricsOffsetMs]);

  /* tap a line → seek */
  const handleLineClick = (idx: number, line: any) => {
    if (performance.now() < guardUntil.current) return;
    if (line.isInterlude || line.isUnsynced) return;
    const audio = audioEngine.getActiveAudioElement();
    if (!audio) return;

    isSeekingRef.current = true;
    const trackDuration = audio.duration && Number.isFinite(audio.duration) && audio.duration > 0
      ? audio.duration
      : duration || usePlayerStore.getState().duration || 9999;
    let maxSeek = Math.max(0, trackDuration - 1.2);
    try {
      if (audio.seekable && audio.seekable.length > 0) {
        const end = audio.seekable.end(audio.seekable.length - 1);
        if (end > 1) maxSeek = Math.min(maxSeek, end - 0.5);
      }
    } catch {}
    const target = Math.max(0, Math.min(line.time - offsetRef.current, maxSeek));

    const focus=schedule.rows[idx].anchor;
    activeRef.current = focus;
    setActiveIndex(focus);
    smoothTimeValue.set(line.time);
    const tapped=schedule.at(line.time,false);
    lastCue.current=tapped;setShown(tapped.shown);setActiveSet(tapped.active);
    try { audio.currentTime = target; } catch (err) { console.warn("[LyricsView] Seek error:", err); }

    const { setCurrentTime, setIsPlaying } = usePlayerStore.getState();
    setCurrentTime(target);
    setIsPlaying(true);
    audioEngine.resume();
    if (audio.paused) {
      audio.play().catch((err) => {
        if (err?.name === "AbortError" || err?.message?.includes("interrupted")) return;
        console.warn("[LyricsView] audio.play() after seek failed:", err);
      });
    }
    audioEngine.setVolume(usePlayerStore.getState().volume ?? 1);

    if (manualRef.current) exitManual(); else goTo(focus,false,true);

    const done = () => { isSeekingRef.current = false; };
    audio.addEventListener("seeked", done, { once: true });
    setTimeout(done, 600);
  };

  onTap.current=(i)=>handleLineClick(i,processedLines[i]);
  const handleSync = () => {
    guardUntil.current = performance.now() + 700;
    exitManual();
  };

  /* ───────────────────────── loading / empty states ───────────────────────── */
  const [showLoading, setShowLoading] = React.useState(false);
  React.useEffect(() => {
    const has = Boolean(
      (data?.syncedTokens && data.syncedTokens.length > 0) ||
      data?.plainLyrics || processedLines.length > 0
    );
    if (isLoading && !has) {
      setShowLoading(true);
      const t = setTimeout(() => setShowLoading(false), 2000);
      return () => clearTimeout(t);
    }
    setShowLoading(false);
  }, [isLoading, trackId, data, currentTrack?.synced_lyrics, rawLyrics, processedLines.length]);

  if (showLoading) {
    return (
      <div className="flex h-full w-full items-center justify-center">
        <div className="h-9 w-9 animate-spin rounded-full border-[3px] border-white/10 border-t-white/80" />
      </div>
    );
  }

  const isInstrumental =
    data?.source === "INSTRUMENTAL" ||
    (processedLines.length === 1 && (processedLines[0].text === "• • •" || processedLines[0].isInstrumental)) ||
    activePlainLyrics?.trim().toLowerCase() === "instrumental";

  if (isInstrumental) {
    return (
      <div className="flex h-full w-full select-none flex-col items-center justify-center p-6 text-center">
        <div className="mb-3 flex h-14 w-14 items-center justify-center rounded-full border border-white/10 bg-white/5">
          <Music2 size={24} className="text-white/70" />
        </div>
        <p className="text-[13px] font-semibold tracking-[0.18em] text-white/70 uppercase">Instrumental</p>
        <p className="mt-1 text-xs text-white/40">This track contains no vocal lyrics</p>
      </div>
    );
  }

  if (processedLines.length === 0) {
    if (data?.status === "processing" || (isLoading && !data)) {
      return (
        <div className="flex h-full w-full select-none flex-col items-center justify-center p-6 text-center">
          <div className="mb-4 h-9 w-9 animate-spin rounded-full border-2 border-brand border-t-transparent" />
          <p className="text-[13px] font-semibold tracking-[0.18em] text-white/80 uppercase">Synchronizing Lyrics</p>
          <p className="mt-1 max-w-xs text-xs text-white/40">{data?.message || "Searching line-by-line timing…"}</p>
        </div>
      );
    }
    return (
      <div className="flex h-full w-full select-none flex-col items-center justify-center opacity-60">
        <ScrollText size={44} className="mb-4 text-white/40" />
        <p className="text-sm font-medium text-white/70">No lyrics available for this recording</p>
      </div>
    );
  }

  /* ───────────────────────── chrome ───────────────────────── */
  const showOffset = !isUnsyncedSet && data?.source !== "QUICKLRC";
  const toolbar = (
    <LyricsToolbar
      placement={isSidebar ? "top-left" : "top-right"}
      compact={!!isSidebar}
      isMobile={isMobile}
      canTranslate={canTranslate}
      isRomanized={isRomanized}
      romanizedLabel={romanizedLabel}
      onModeChange={handleModeChange}
      showOffset={showOffset}
      offsetMs={lyricsOffsetMs}
      onOffset={handleOffsetChange}
      onClose={!isMobile && !isSidebar && !isFullscreen ? onClose : undefined}
      hidden={isUserScrolling || !!isIdle}
      isPlainMode={isPlainMode}
      onTogglePlainMode={togglePlainMode}
    />
  );

  const shell = cn("relative flex h-full w-full flex-col overflow-hidden", (transparent || isFullscreen) ? "bg-transparent" : "glass-panel");

  if (isUnsyncedSet) {
    return (
      <div className={shell}>
        <LyricsStyles />
        <div
          data-lyrics-plain="true"
          className={cn(
            "relative z-10 h-full min-h-0 w-full select-text overflow-y-auto scrollbar-none",
            isSidebar ? "px-4 pb-4 pt-20" : isMobile ? "p-4" : "p-6"
          )}
          style={{ msOverflowStyle: "none", scrollbarWidth: "none", overscrollBehavior: "contain" }}
        >
          <div className={cn("flex flex-col pb-28", isSidebar ? "gap-5" : "gap-8", isFullscreen ? "mx-auto max-w-5xl" : "")}>
            {processedLines.map((line: any, i: number) => (
              <p
                key={`${trackId}-u-${i}`}
                className={cn(
                  "text-left font-semibold text-white/85 [font-family:var(--font-display)]",
                  isSidebar ? "text-[18px] leading-[1.4] tracking-[-0.01em]" : "leading-[1.6]",
                  !isSidebar && (isMobile ? "text-[20px]" : isFullscreen ? "text-[28px]" : "text-[22px]")
                )}
              >
                {lyricRuns(String(line.text ?? ""))}
              </p>
            ))}
          </div>
        </div>
        {toolbar}
      </div>
    );
  }

  const topSpacer = 60;

  // sidebar: softer, longer fade at the top (under the compact toolbar) and bottom (above the player)
  const maskGradient = isSidebar
    ? "linear-gradient(to bottom, transparent 0, #000 10%, #000 90%, transparent 100%)"
    : "linear-gradient(to bottom, transparent 0, #000 9%, #000 92%, transparent 100%)";

  return (
    <div className={shell}>
      <LyricsStyles />
      <div
        className="relative h-full min-h-0 w-full flex-1 overflow-hidden"
        data-lyrics-mask="true"
        style={{
          WebkitMaskImage: maskGradient,
          maskImage: maskGradient,
        }}
      >
        <div
          ref={containerRef}
          className="relative z-10 h-full w-full select-none overflow-y-auto scrollbar-none"
          style={{ msOverflowStyle: "none", scrollbarWidth: "none", overscrollBehavior: "contain", overflowAnchor: "none", scrollBehavior: "auto", WebkitOverflowScrolling: "touch" }}
          onScroll={onScroll}
          onTouchStart={onTouchStart}
          onTouchEnd={onTouchEnd}
          onTouchCancel={onTouchEnd}
        >
          <style dangerouslySetInnerHTML={{ __html: ".scrollbar-none::-webkit-scrollbar{display:none!important}" }} />
          <div className={cn("relative flex w-full flex-col items-start text-left", isFullscreen ? (isMobile ? "w-full px-4" : "w-full max-w-none") : isSidebar ? "px-3.5" : isMobile ? "px-4" : "px-6")}>
            <div className="w-full shrink-0" style={{ height: topSpacer }} />

            {processedLines.map((line: any, idx: number) => {
              const dist = idx - activeIndex;
              const {end,collapsible,reserve}=schedule.rows[idx];
              const following=schedule.rows[idx+1];
              const singing = activeSet.includes(idx);
              return (
                <LiquidLyricsLine
                  key={`${trackId}-${idx}`}
                  reduced={reduced}
                  rowRef={rowRefs[idx]}
                  closed={collapsible&&!shown.includes(idx)&&!singing}
                  reserve={reserve}
                  followedByBacking={!!processedLines[idx+1]?.isBackground && following?.anchor===schedule.rows[idx].anchor}
                  smoothTimeValue={smoothTimeValue}
                  text={line.text}
                  isCurrent={singing}
                  isWarm={!singing && idx === activeIndex && !line.isInterlude && smoothTimeValue.get() < line.time}
                  isBacking={line.isBackground}
                  alignment={line.alignment}
                  translation={line.translation}
                  isPast={!singing && (idx < activeIndex || smoothTimeValue.get() >= end)}
                  dist={Math.max(-4, Math.min(6, dist))}
                  lineStartTime={line.time}
                  lineEndTime={end}
                  words={line.words}
                  isFullscreen={isFullscreen}
                  isMobile={isMobile}
                  isSidebar={isSidebar}
                  lineIndex={idx}
                  isInterlude={line.isInterlude || line.text === "• • •" || line.isInstrumental}
                  isUserScrolling={isUserScrolling}
                  inWindow={singing || Math.abs(dist) <= windowSize}
                  onClick={taps[idx]}
                />
              );
            })}

            {/* credits */}
            <motion.div
              style={{ y: stationary }}
              className={cn(
                "flex w-full flex-col items-center opacity-40",
                isSidebar ? "mt-10 gap-2 pb-4" : "mt-16 gap-3 pb-6"
              )}
            >
              <div className={cn("flex items-center justify-center rounded-full border border-white/10 bg-white/5", isSidebar ? "h-9 w-9" : "h-11 w-11")}>
                <svg width={isSidebar ? 18 : 22} height={isSidebar ? 18 : 22} viewBox="0 0 24 24" fill="none">
                  <rect x="3" y="10" width="3" height="4" rx="1.5" fill="currentColor" />
                  <rect x="8" y="6" width="3" height="12" rx="1.5" fill="currentColor" />
                  <rect x="13" y="3" width="3" height="18" rx="1.5" fill="currentColor" />
                  <rect x="18" y="8" width="3" height="8" rx="1.5" fill="currentColor" />
                </svg>
              </div>
              <div className={cn("text-center text-white/55", isSidebar ? "space-y-0.5 text-[11px]" : "space-y-1 text-xs")}>
                <p className="font-semibold text-white/80">{title}</p>
                <p>Written & Performed by {artist}</p>
                <p className={cn("border-t border-white/10 tracking-widest uppercase", isSidebar ? "mt-1.5 pt-1.5 text-[9px]" : "mt-2 pt-2 text-[10px]")}>
                  Provided by <span className="font-zenify">zenify</span> Lyrics Engine
                </p>
              </div>
            </motion.div>

            <div className="w-full shrink-0" style={{ height: containerHeight }} />
          </div>
        </div>
      </div>

      {toolbar}
      <LyricsSyncPill show={isUserScrolling} onSync={handleSync} position={isMobile ? "top" : "bottom"} compact={!!isSidebar} />
    </div>
  );
}