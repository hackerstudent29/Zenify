"use client";

import React, { useState, useEffect } from "react";
import * as Slider from "@radix-ui/react-slider";
import { motion } from "framer-motion";
import { usePlayerStore } from "@/store/player";
import { audioEngine } from "@/lib/audio-engine";
import { cn } from "@/lib/utils";
import { Volume2, VolumeX } from "lucide-react";

function formatTime(s: number) {
  if (!s || isNaN(s)) return "0:00";
  const mins = Math.floor(s / 60);
  const secs = Math.floor(s % 60).toString().padStart(2, '0');
  return `${mins}:${secs}`;
}

export function MobileScrubber({ isLyricsOpen, referenceStyle = false, desktopReference = false }: { isLyricsOpen?: boolean; referenceStyle?: boolean; desktopReference?: boolean }) {
  const currentTime = usePlayerStore(s => s.currentTime);
  const duration = usePlayerStore(s => s.duration);
  const setCurrentTime = usePlayerStore(s => s.setCurrentTime);
  const [localTime, setLocalTime] = useState(currentTime);
  const lastSeekTime = React.useRef(0);

  useEffect(() => { 
    if (Date.now() - lastSeekTime.current > 500) {
      setLocalTime(currentTime); 
    }
  }, [currentTime]);

  const performSeek = (targetSec: number) => {
    lastSeekTime.current = Date.now();
    if (!duration || duration <= 0) return;
    const clampedTime = Math.max(0, Math.min(targetSec, Math.max(0, duration - 2.0)));
    setLocalTime(clampedTime);
    setCurrentTime(clampedTime);

    const audio = audioEngine.getActiveAudioElement();
    if (audio) {
      try {
        audio.currentTime = clampedTime;
        const targetVol = usePlayerStore.getState().volume ?? 1;
        audioEngine.setVolume(targetVol);
      } catch (e) {
        console.warn("Seek error:", e);
      }
    }
  };

  const remaining = (duration || 0) - localTime;
  const safeMax = duration && duration > 0 ? duration : 1;

  return (
    <div className={cn(referenceStyle ? "w-full mobile-controls-scrubber" : "mb-4 w-full mobile-controls-scrubber transition-all duration-500", isLyricsOpen ? "px-0" : "px-0")}>
      <Slider.Root
        className={cn("relative flex items-center select-none touch-none w-full cursor-pointer group", referenceStyle ? "h-[38px]" : "h-7", desktopReference && "zfp-slider-root")}
        value={[Math.min(localTime, safeMax)]}
        max={safeMax}
        onValueChange={(val) => {
          setLocalTime(val[0]);
          lastSeekTime.current = Date.now();
        }}
        onValueCommit={(val) => {
          performSeek(val[0]);
        }}
      >
        <Slider.Track className={cn("relative grow rounded-full overflow-hidden h-[5px] group-hover:h-[7px] group-active:h-[7px] transition-[height,background-color] duration-200", referenceStyle ? "bg-white/25 group-hover:bg-white/35" : "bg-white/25 group-hover:bg-white/35", desktopReference && "zfp-slider-track")}>
          <Slider.Range className="opacity-0" />
          <motion.div 
            className="absolute top-0 left-0 bottom-0 bg-white rounded-full pointer-events-none"
            initial={false}
            animate={isLyricsOpen ? undefined : { width: `${(duration ? (localTime / duration) * 100 : 0)}%` }}
            style={isLyricsOpen ? { width: `${(duration ? (localTime / duration) * 100 : 0)}%` } : undefined}
            transition={isLyricsOpen ? undefined : { type: "tween", duration: 0.15, ease: "easeOut" }}
          />
        </Slider.Track>
        <Slider.Thumb aria-label="Playback position" className="block h-px w-px opacity-0 pointer-events-none" />
      </Slider.Root>
      <div className={cn("flex justify-between mt-0 tabular-nums text-[13px] font-medium",referenceStyle ? "text-white/45" : "text-white/60")}>
        <span>{formatTime(localTime)}</span>
        <span>-{formatTime(remaining > 0 ? remaining : 0)}</span>
      </div>
    </div>
  );
}

export function MiniPlayerProgress() {
  const currentTime = usePlayerStore(s => s.currentTime);
  const duration = usePlayerStore(s => s.duration);

  return (
    <div className="absolute bottom-0 left-5 right-5 h-[2px] overflow-hidden z-[11] rounded-full bg-white/20 backdrop-blur-sm border-none">
      <motion.div
        className="h-full bg-white rounded-full"
        animate={{ width: `${(currentTime / (duration || 1)) * 100}%` }}
        transition={{ duration: 1, ease: "linear" }}
      />
    </div>
  );
}

export function PCFullScreenScrubber({ isLyricsOpen }: { isLyricsOpen?: boolean }) {
  const currentTime = usePlayerStore(s => s.currentTime);
  const duration = usePlayerStore(s => s.duration);
  const setCurrentTime = usePlayerStore(s => s.setCurrentTime);
  const [localTime, setLocalTime] = useState(currentTime);
  const lastSeekTime = React.useRef(0);

  useEffect(() => { 
    if (Date.now() - lastSeekTime.current > 500) {
      setLocalTime(currentTime); 
    }
  }, [currentTime]);

  const performSeek = (targetSec: number) => {
    lastSeekTime.current = Date.now();
    if (!duration || duration <= 0) return;
    const clampedTime = Math.max(0, Math.min(targetSec, Math.max(0, duration - 2.0)));
    setLocalTime(clampedTime);
    setCurrentTime(clampedTime);

    const audio = audioEngine.getActiveAudioElement();
    if (audio) {
      try {
        audio.currentTime = clampedTime;
        const targetVol = usePlayerStore.getState().volume ?? 1;
        audioEngine.setVolume(targetVol);
      } catch (e) {
        console.warn("Seek error:", e);
      }
    }
  };

  const remaining = (duration || 0) - localTime;
  const safeMax = duration && duration > 0 ? duration : 1;

  return (
    <div className={cn("flex items-center w-full gap-4 mx-auto transition-all duration-500", isLyricsOpen ? "max-w-4xl" : "max-w-3xl")}>
      <span className="text-[13px] font-bold text-white/80 w-12 text-right tabular-nums tracking-widest">{formatTime(localTime)}</span>
      <Slider.Root
        className="relative flex items-center select-none touch-none w-full h-7 cursor-pointer group"
        value={[Math.min(localTime, safeMax)]}
        max={safeMax}
        onValueChange={(val) => {
          setLocalTime(val[0]);
          lastSeekTime.current = Date.now();
        }}
        onValueCommit={(val) => {
          performSeek(val[0]);
        }}
      >
        <Slider.Track className="relative grow rounded-full h-2 bg-white/10 backdrop-blur-sm border border-white/5 overflow-hidden">
          <Slider.Range className="opacity-0" />
          <motion.div 
            className="absolute top-0 left-0 bottom-0 bg-white rounded-full pointer-events-none"
            initial={false}
            animate={isLyricsOpen ? undefined : { width: `${(duration ? (localTime / duration) * 100 : 0)}%` }}
            style={isLyricsOpen ? { width: `${(duration ? (localTime / duration) * 100 : 0)}%` } : undefined}
            transition={isLyricsOpen ? undefined : { type: "tween", duration: 0.15, ease: "easeOut" }}
          />
        </Slider.Track>
        <Slider.Thumb className="hidden pointer-events-none opacity-0" />
      </Slider.Root>
      <span className="text-[13px] font-bold text-white/80 w-12 tabular-nums tracking-widest">-{formatTime(remaining > 0 ? remaining : 0)}</span>
    </div>
  );
}

export function PCPlayerBarScrubber() {
  const currentTime = usePlayerStore(s => s.currentTime);
  const duration = usePlayerStore(s => s.duration);
  const setCurrentTime = usePlayerStore(s => s.setCurrentTime);
  const [localTime, setLocalTime] = useState(currentTime);
  const lastSeekTime = React.useRef(0);

  useEffect(() => { 
    if (Date.now() - lastSeekTime.current > 500) {
      setLocalTime(currentTime); 
    }
  }, [currentTime]);

  const performSeek = (targetSec: number) => {
    lastSeekTime.current = Date.now();
    if (!duration || duration <= 0) return;
    const clampedTime = Math.max(0, Math.min(targetSec, Math.max(0, duration - 2.0)));
    setLocalTime(clampedTime);
    setCurrentTime(clampedTime);

    const audio = audioEngine.getActiveAudioElement();
    if (audio) {
      try {
        audio.currentTime = clampedTime;
        const targetVol = usePlayerStore.getState().volume ?? 1;
        audioEngine.setVolume(targetVol);
      } catch (e) {
        console.warn("Seek error:", e);
      }
    }
  };

  const safeMax = duration && duration > 0 ? duration : 1;

  return (
    <div className="flex items-center w-full gap-3 mt-1.5 px-2">
      <span className="text-[11px] font-medium text-[#a7a7a7] w-10 text-right tabular-nums">{formatTime(localTime)}</span>
      <Slider.Root
        className="relative flex items-center select-none touch-none w-full h-6 cursor-pointer group"
        value={[Math.min(localTime, safeMax)]}
        max={safeMax}
        onValueChange={(val) => {
          setLocalTime(val[0]);
          lastSeekTime.current = Date.now();
        }}
        onValueCommit={(val) => {
          performSeek(val[0]);
        }}
      >
        <Slider.Track className="relative grow rounded-full h-2 bg-white/10 backdrop-blur-sm border border-white/5 overflow-hidden">
          <Slider.Range className="opacity-0" />
          <motion.div 
            className="absolute top-0 left-0 bottom-0 bg-white pointer-events-none rounded-full"
            initial={false}
            animate={{ width: `${(duration ? (localTime / duration) * 100 : 0)}%` }}
            transition={{ type: "tween", duration: 0.15, ease: "easeOut" }}
          />
        </Slider.Track>
        <Slider.Thumb className="hidden pointer-events-none opacity-0" />
      </Slider.Root>
      <span className="text-[11px] font-medium text-[#a7a7a7] w-10 tabular-nums">{formatTime(duration)}</span>
    </div>
  );
}

/** Shared real player volume. GlobalAudio applies the store value to the audio engine. */
export function FullScreenVolume({ desktopReference = false }: { desktopReference?: boolean } = {}) {
  const volume = usePlayerStore(s => s.volume);
  const setVolume = usePlayerStore(s => s.setVolume);
  const previous = React.useRef(volume || 0.8);
  return <div className="flex w-full items-center gap-2 text-white/75">
    <button type="button" className="flex h-8 w-5 shrink-0 items-center justify-center" aria-label={volume ? "Mute" : "Unmute"} onClick={()=>{if(volume){previous.current=volume;setVolume(0)}else setVolume(previous.current)}}>{volume ? <Volume2 size={16}/> : <VolumeX size={16}/>}</button>
    <Slider.Root className="relative flex h-8 w-full touch-none select-none items-center cursor-pointer" min={0} max={100} step={1} value={[Math.round(volume*100)]} onValueChange={([v])=>setVolume(v/100)}>
      <Slider.Track className={cn("relative h-[5px] grow rounded-full bg-white/35",desktopReference && "zfp-slider-track")}><Slider.Range className="absolute h-full rounded-full bg-white"/></Slider.Track>
      <Slider.Thumb aria-label="Volume" className={cn("block h-[14px] w-[14px] rounded-full bg-white shadow-sm focus-visible:outline focus-visible:outline-2 focus-visible:outline-white",desktopReference && "zfp-slider-thumb")}/>
    </Slider.Root>
  </div>;
}
