"use client";
import React, { useEffect, useRef, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { motion } from "framer-motion";
import { Mic, Share, Star } from "lucide-react";
import { SwiftUIPlay, SwiftUIPause, SwiftUIInfo, SwiftUIEllipsis } from "@/components/ui/SwiftUIIcons";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { DynamicBackground } from "@/components/shared/DynamicBackground";
import api from "@/lib/api";
import { getMediaUrl, isUrlHostname } from "@/lib/utils";
type Props = { artist:any; name:string; portrait:string; playing:boolean; canPlay:boolean; liked:boolean; onPlay:()=>void; onInfo:()=>void; onFavourite:()=>void };
function httpsVideo(value: unknown) {
  if (typeof value !== "string") return undefined;
  try { const u=new URL(value); return u.protocol==="https:" && /\.(m3u8|mp4|webm)$/i.test(u.pathname) ? u.href : undefined; } catch { return undefined; }
}
function Portrait({src,name}:{src:string;name:string}) {
  const [failed,setFailed]=useState(false);
  return <div className="zen-artist-portrait">{src!=="/logo.png" && !isUrlHostname(src, "ui-avatars.com") && !failed ? <img src={src} alt={name} onError={()=>setFailed(true)} draggable={false} fetchPriority="high"/> : <Mic size={80} strokeWidth={1.3} aria-hidden/>}</div>;
}
function HeroVideo({src,onReady,onFailure}:{src:string;onReady:()=>void;onFailure:()=>void}) {
  const ref=useRef<HTMLVideoElement>(null);
  const box=useRef<HTMLDivElement>(null);
  const callbacks=useRef({onReady,onFailure}); callbacks.current={onReady,onFailure};
  useEffect(()=>{
    const el=ref.current; if(!el) return;
    let disposed=false, visible=true, ready=false, failed=false;
    let hls: import("hls.js").default | undefined;
    const fail=()=>{if(!disposed && !failed){failed=true;callbacks.current.onFailure();}};
    const sync=()=>{if(disposed || failed)return; if(visible && !document.hidden){hls?.startLoad();if(ready) void el.play().catch(()=>{});} else {el.pause();hls?.stopLoad();}};
    const loaded=()=>{if(!disposed && !failed){ready=true;clearTimeout(timer);callbacks.current.onReady();sync();}};
    const timer=window.setTimeout(()=>{if(!ready)fail();},12000);
    el.addEventListener("loadeddata",loaded); el.addEventListener("canplay",loaded); el.addEventListener("error",fail);
    const observer=new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;sync();},{threshold:.05});
    if(box.current)observer.observe(box.current);
    document.addEventListener("visibilitychange",sync);
    el.muted=true;
    if(/\.m3u8(?:\?|$)/i.test(src) && !el.canPlayType("application/vnd.apple.mpegurl")) {
      void import("hls.js").then(({default:Hls})=>{
        if(disposed)return;
        if(!Hls.isSupported()){fail();return;}
        hls=new Hls({capLevelToPlayerSize:true, maxBufferLength:12, backBufferLength:5});
        hls.on(Hls.Events.ERROR,(_event,data)=>{if(data.fatal)fail();});
        hls.on(Hls.Events.MANIFEST_PARSED,()=>{if(visible && !document.hidden) void el.play().catch(()=>{});});
        hls.loadSource(src);hls.attachMedia(el);if(!visible || document.hidden)hls.stopLoad();
      }).catch(fail);
    } else { el.src=src;el.load(); }
    return ()=>{disposed=true;clearTimeout(timer);observer.disconnect();document.removeEventListener("visibilitychange",sync);el.removeEventListener("loadeddata",loaded);el.removeEventListener("canplay",loaded);el.removeEventListener("error",fail);hls?.destroy();el.pause();el.removeAttribute("src");el.load();};
  },[src]);
  return <div ref={box} className="zen-artist-video-layer" aria-hidden="true"><video ref={ref} muted loop playsInline preload="metadata" tabIndex={-1}/></div>;
}
export function ArtistHero({artist,name,portrait,playing,canPlay,liked,onPlay,onInfo,onFavourite}:Props) {
  const [reduce,setReduce]=useState(()=>typeof window!=="undefined" && (window.matchMedia("(prefers-reduced-motion: reduce)").matches || !!(navigator as any).connection?.saveData));
  useEffect(()=>{const m=window.matchMedia("(prefers-reduced-motion: reduce)");const change=()=>setReduce(m.matches || !!(navigator as any).connection?.saveData);m.addEventListener("change",change);return()=>m.removeEventListener("change",change);},[]);
  const supplied=[artist.heroVideoUrl,artist.motionVideoUrl,artist.bannerVideoUrl,artist.editorialVideoUrl].map(httpsVideo).find(Boolean);
  const {data}=useQuery<{url:string|null}>({queryKey:["artist-motion-hero",artist.id,artist.name],queryFn:async({signal})=>(await api.get("/artists/motion-hero",{params:{name:artist.name},signal,timeout:10000})).data,enabled:!reduce && !supplied && !!artist.name,staleTime:(q)=>q.state.data?.url?60*60*1000:30*1000,retry:false,refetchOnWindowFocus:false});
  const source=reduce?undefined:supplied || httpsVideo(data?.url);
  const [readySource,setReadySource]=useState<string>();
  const [failedSource,setFailedSource]=useState<string>();
  const [landscape,setLandscape]=useState<string>();
  const banner = /^https:\/\/is\d+-ssl\.mzstatic\.com\//i.test(artist.appleBannerUrl || "")
    ? getMediaUrl(artist.appleBannerUrl) : undefined;
  useEffect(()=>{
    let live=true;setLandscape(undefined);
    if(!banner || banner===portrait || banner==="/logo.png" || /\d+cw\./i.test(banner))return;
    const img=new Image();img.onload=()=>{if(live && img.naturalWidth/img.naturalHeight>=1.55)setLandscape(banner);};img.src=banner;
    return()=>{live=false;img.onload=null;};
  },[banner,portrait]);
  const videoReady=!!source && readySource===source && failedSource!==source;
  const visual=videoReady || !!landscape;
  const share=async()=>{const url=window.location.href;try{if(navigator.share)await navigator.share({title:name,url});else await navigator.clipboard.writeText(url);}catch{/* dismissed or unavailable */}};
  return <section className={`zen-artist-hero ${visual?"zen-artist-hero-visual":"zen-artist-hero-profile"}`} aria-label={`${name} artist profile`}>
    <div className="zen-artist-hero-backdrop" aria-hidden="true">
      {portrait!=="/logo.png" && !isUrlHostname(portrait, "ui-avatars.com") && <img className="zen-artist-portrait-blur" src={portrait} alt=""/>}
      {!visual && <DynamicBackground surface="artistPage" coverUrl={portrait}/>}
      {landscape && <img className="zen-artist-landscape" src={landscape} alt="" onError={()=>setLandscape(undefined)}/>}
      {source && failedSource!==source && <div className={`zen-artist-video ${videoReady?"is-ready":""}`}><HeroVideo key={source} src={source} onReady={()=>setReadySource(source)} onFailure={()=>setFailedSource(source)}/></div>}
      <div className="zen-artist-hero-shade"/>
    </div>
    <div className="zen-artist-share">
      <button type="button" title="Share artist" aria-label="Share artist" onClick={share}><Share size={22} strokeWidth={1.8}/></button>
      <TrackActionsDropdown track={artist} context="artist" align="end" onShare={share} glass trigger={<button type="button" title="More options" aria-label="More options"><SwiftUIEllipsis size={22}/></button>}/>
    </div>
    <div className="zen-artist-hero-identity">
      {!visual && <Portrait key={portrait} src={portrait} name={name}/>}
      <h1>{name}</h1>
      <div className="zen-artist-actions">
        <motion.button type="button" whileTap={reduce?undefined:{scale:.93}} onClick={onInfo} title="About artist" aria-label="About artist" className="zen-artist-action"><SwiftUIInfo size={23} strokeWidth={1.8}/></motion.button>
        <motion.button type="button" whileTap={reduce?undefined:{scale:.93}} onClick={onPlay} disabled={!canPlay} title={playing?"Pause":"Play top songs"} aria-label={playing?"Pause":"Play top songs"} className="zen-artist-action zen-artist-play">{playing?<SwiftUIPause size={43}/>:<SwiftUIPlay size={43}/>}</motion.button>
        <motion.button type="button" whileTap={reduce?undefined:{scale:.93}} onClick={onFavourite} title={liked?"Remove from favourites":"Add to favourites"} aria-label={liked?"Remove from favourites":"Add to favourites"} aria-pressed={liked} className="zen-artist-action"><Star size={23} strokeWidth={1.7} fill={liked?"currentColor":"none"}/></motion.button>
      </div>
    </div>
  </section>;
}
