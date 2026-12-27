"use client";
import React, { useEffect, useCallback } from "react";
import { motion, MotionConfig, AnimatePresence } from "framer-motion";
import { useRouter } from "next/navigation";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { useReactiveBgStore } from "@/store/reactiveBgStore";
import api from "@/lib/api";
import { cleanTitle, getTrackCover, isUrlHostname } from "@/lib/utils";
import { ArtistLinks } from "@/components/shared/ArtistLinks";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { SwiftUIQueue } from "@/components/ui/SwiftUIIcons";
import { MiniTransport } from "./MiniPlayerIcons";
import { DynamicBackground } from "../shared/DynamicBackground";
import { LyricsView } from "../shared/LyricsView";
import { MobileScrubber, FullScreenVolume } from "../player/PlayerProgress";
import { FONT_STACK, PlayerStyles, SpringButton, Marquee, SFFx, SFMore, SFLyrics, useTrackLike } from "../player/PlayerKit";
import "./fullscreen-player.css";

// Reference-only glyphs. Do not alter the shared mobile icon library.
function ReferenceClose() { return <svg viewBox="0 0 26 26" fill="none" aria-hidden="true"><path d="M3 3l20 20M23 3L3 23" stroke="currentColor" strokeWidth="2.8" strokeLinecap="round"/></svg>; }
function ReferenceSkip({ backward = false }: { backward?: boolean }) { return <svg viewBox="0 0 48 30" fill="currentColor" aria-hidden="true"><g transform={backward ? "translate(48 0) scale(-1 1)" : undefined}><path d="M4 2.5Q1 1 1 4.5v21Q1 29 4 27.5L22 17q3.5-2 0-4zM25 2.5Q22 1 22 4.5v21q0 3.5 3 2L44 17q3.5-2 0-4z"/></g></svg>; }
function ReferenceStar({ filled }: { filled: boolean }) { return <svg viewBox="0 0 24 24" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth="2" strokeLinejoin="round" aria-hidden="true"><path d="M12 2.8l2.7 5.8 6.3.8-4.6 4.5 1.1 6.3-5.5-3-5.5 3 1.1-6.3L3 9.4l6.3-.8z"/></svg>; }
function ReferenceQuote() { return <svg viewBox="0 0 36 36" fill="none" aria-hidden="true"><rect x="1" y="1" width="34" height="34" rx="10" fill="currentColor" opacity=".83"/><path d="M9.5 8.5h17a4.5 4.5 0 0 1 4.5 4.5v9a4.5 4.5 0 0 1-4.5 4.5h-8L12 31v-4.5H9.5A4.5 4.5 0 0 1 5 22v-9a4.5 4.5 0 0 1 4.5-4.5Z" fill="#404040" fillOpacity=".78"/><path d="M11 13h5v4.5c0 3-1.8 4.6-4.4 5.1l-.7-1.8c1.5-.4 2.2-1.2 2.2-2.5H11zm9 0h5v4.5c0 3-1.8 4.6-4.4 5.1l-.7-1.8c1.5-.4 2.2-1.2 2.2-2.5H20z" fill="currentColor"/></svg>; }

export function PCFullScreenPlayer() {
  const router = useRouter();
  const track = usePlayerStore(s => s.currentTrack);
  const playing = usePlayerStore(s => s.isPlaying);
  const duration = usePlayerStore(s => s.duration);
  const togglePlay = usePlayerStore(s => s.togglePlay);
  const next = usePlayerStore(s => s.playNext);
  const prev = usePlayerStore(s => s.playPrev);
  const shuffled = usePlayerStore(s => s.isShuffled);
  const shuffle = usePlayerStore(s => s.toggleShuffle);
  const repeat = usePlayerStore(s => s.repeatMode);
  const toggleRepeat = usePlayerStore(s => s.toggleRepeat);
  const lyrics = useUIStore(s => s.isLyricsOpen);
  const fx = useUIStore(s => s.isAudioFxOpen);
  const queue = useUIStore(s => s.isQueueOpen);
  const setLyrics = useUIStore(s => s.setIsLyricsOpen);
  const setFx = useUIStore(s => s.setAudioFxOpen);
  const setQueue = useUIStore(s => s.setIsQueueOpen);
  const setOpen = useUIStore(s => s.setFullScreenPlayerOpen);
  const reactive = useReactiveBgStore(s => s.reactiveBg.fullPlayer);
  const { liked, toggle } = useTrackLike(track?.id);
  const idle = false;
  const close = useCallback(() => { setFx(false); setQueue(false); setOpen(false); }, [setFx, setQueue, setOpen]);
  useEffect(() => {
    if (!track || (track as any).palette || isUrlHostname(track.audioUrl, "saavncdn.com")) return;
    let alive = true, attempts = 0;
    const timer = setInterval(async () => {
      if (document.hidden) return;
      if (++attempts >= 3) clearInterval(timer);
      try { const res = await api.get(`/tracks/${track.id}`); if (alive && res.data?.palette && usePlayerStore.getState().currentTrack?.id === track.id) { usePlayerStore.getState().updateCurrentTrackData?.(res.data); clearInterval(timer); } } catch { /* cover is still available */ }
    }, 2000);
    return () => { alive = false; clearInterval(timer); };
  }, [track?.id, (track as any)?.palette]);
  useEffect(() => {
    document.documentElement.classList.add("fullview-player-open");
    document.body.classList.add("fullview-player-open");
    return () => { document.documentElement.classList.remove("fullview-player-open"); document.body.classList.remove("fullview-player-open"); };
  }, []);
  if (!track) return null;
  const cover = getTrackCover(track);
  return <MotionConfig reducedMotion="user"><PlayerStyles />
    <motion.div initial={{opacity:0}} animate={{opacity:1}} exit={{opacity:0}} transition={{duration:.28}} className={`zfp ${lyrics ? "zfp-lyrics" : ""} ${idle && !fx && !queue ? "zfp-idle" : ""}`} style={{fontFamily:FONT_STACK}}>
      <div className="zfp-bg" aria-hidden="true">{reactive && <DynamicBackground surface="fullPlayer" coverUrl={cover} palette={track.palette} />}</div>
      <SpringButton className="zfp-close" title="Minimize player" aria-label="Minimize player" onClick={close}><ReferenceClose/></SpringButton>
      <section className="zfp-left" aria-label="Now playing">
        <div className="zfp-art"><img key={track.id} src={cover} alt={track.title} draggable={false}/><button className="zfp-art-toggle" aria-label={lyrics?"Hide lyrics":"Show lyrics"} onClick={()=>setLyrics(!lyrics)}/></div>
        <div className="zfp-meta">
          <div className="zfp-info"><Marquee align="left"><button className="zfp-title" onClick={()=>{close();router.push(`/track/${track.id}`)}}>{cleanTitle(track.title)}</button></Marquee><Marquee align="left"><span className="zfp-artist"><ArtistLinks track={track} maxArtists={3} showRoles={false} separatorStyle="comma" onClick={close} linkClassName="hover:underline"/>{track.album?.title ? ` — ${track.album.title}` : ""}</span></Marquee></div>
          <SpringButton className={`zfp-round ${liked?"zfp-liked":""}`} title={liked?"Remove favorite":"Favorite"} aria-pressed={liked} onClick={toggle}><ReferenceStar filled={!!liked}/></SpringButton>
          <TrackActionsDropdown track={track} context="player" align="end" trigger={<SpringButton className="zfp-round" title="More options"><SFMore size={19}/></SpringButton>}/>
        </div>
        <div className="zfp-seek"><MobileScrubber isLyricsOpen={lyrics} desktopReference/></div>
        <div className="zfp-transport">
          <SpringButton className="zfp-minor" aria-pressed={shuffled} title="Shuffle" onClick={shuffle}><MiniTransport action="shuffle"/></SpringButton>
          <SpringButton className="zfp-skip" title="Previous" onClick={prev}><MiniTransport action="previous"/></SpringButton>
          <SpringButton className="zfp-play" aria-label={playing ? "Pause" : "Play"} title={playing ? "Pause" : "Play"} onClick={togglePlay}><MiniTransport action={playing ? "pause" : "play"}/></SpringButton>
          <SpringButton className="zfp-skip" title="Next" onClick={()=>next(true)}><MiniTransport action="next"/></SpringButton>
          <SpringButton className="zfp-minor relative" aria-pressed={repeat!=="off"} title={`Repeat: ${repeat}`} onClick={toggleRepeat}><MiniTransport action="repeat"/>{(repeat==="one"||repeat==="two")&&<span className="absolute text-[9px] font-bold">{repeat==="one"?1:2}</span>}</SpringButton>
        </div>
        <div className="zfp-volume zfp-volume-with-tools">
          <SpringButton className="zfp-aux-inline" title="StudioFX" aria-pressed={fx} onClick={()=>setFx(!fx)}><SFFx size={20}/></SpringButton>
          <div className="zfp-volume-slider"><FullScreenVolume desktopReference/></div>
          <SpringButton className="zfp-aux-inline" title="Queue" aria-pressed={queue} onClick={()=>setQueue(!queue)}><SwiftUIQueue size={21} stroke="currentColor"/></SpringButton>
        </div>
      </section>
      <AnimatePresence initial={false}>{lyrics && <motion.section key="lyrics-panel" className="zfp-lyric-panel" aria-label="Lyrics" initial={{opacity:0,x:12}} animate={{opacity:1,x:0}} exit={{opacity:0,x:8,transition:{duration:.11,ease:"easeIn"}}} transition={{opacity:{duration:.24,delay:.16,ease:"easeOut"},x:{type:"spring",stiffness:300,damping:34.6,mass:1}}}><LyricsView trackId={track.id} title={cleanTitle(track.title)} artist={track.artist?.name} rawLyrics={track.lyrics} duration={duration} isLyricsOpen={lyrics} isFullscreen isIdle={idle} transparent onClose={()=>setLyrics(false)}/></motion.section>}</AnimatePresence>
      <div className="zfp-tools" aria-label="Player tools">
        <SpringButton className="zfp-lyrics-toggle" title="Lyrics" aria-pressed={lyrics} onClick={()=>setLyrics(!lyrics)}><SFLyrics size={28}/></SpringButton>
      </div>
    </motion.div>
  </MotionConfig>;
}
