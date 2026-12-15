import { useState, type ReactNode } from "react";
import { Check, Pause, Play, Plus, Share, Shuffle, Star } from "lucide-react";
import { TrackActionsDropdown } from "./TrackActionsDropdown";
import { formatDuration } from "@/lib/utils";
import "./release-detail.css";

type Props = {
  item: any; single?: boolean; title: string; cover: string; artists: ReactNode; meta: ReactNode;
  description?: string; playing: boolean; liked: boolean; shuffled: boolean;
  active: (song: any) => boolean; likedIds: string[];
  play: () => void; playSong: (song:any) => void; shuffle: () => void; favourite: () => void;
  lyrics?: ReactNode; onLyricsToggle?: () => void; isLyricsOpen?: boolean; children: ReactNode;
};

export function ReleaseDetail(p: Props) {
  const [expanded, setExpanded] = useState(false);
  const tracks: any[] = p.single ? [p.item] : p.item.tracks || [];
  const single = tracks.length === 1;
  const share = async () => {
    const url = location.href;
    try {
      if (navigator.share) await navigator.share({title:p.title, url});
      else await navigator.clipboard.writeText(url);
    } catch (err) { if ((err as Error).name !== "AbortError") window.prompt("Copy link", url); }
  };
  const lyrics = {onLyricsToggle:p.onLyricsToggle, isLyricsOpen:p.isLyricsOpen};
  return <div className="release-detail">
    <div className="release-options">
      <button aria-label="Share" onClick={share}><Share/></button>
      <TrackActionsDropdown glass triggerClassName="border-0 bg-transparent shadow-none" context={p.single ? "track-page" : "album"} track={p.item} onShare={share} {...lyrics}/>
    </div>
    <header className="release-hero">
      <img src={p.cover} alt="" onError={e=>{if (!e.currentTarget.src.endsWith("/logo.png")) e.currentTarget.src="/logo.png";}}/>
      <div className="release-info">
        <div>
          <h1>{p.title}{single && !/\bsingle$/i.test(p.title) && " - Single"}</h1>
          <div className="release-artists">{p.artists}</div>
          <div className="release-meta">{p.meta}</div>
        </div>
        {p.description && <div className="release-notes">
          <p className={expanded ? "" : "line-clamp-3"}>{p.description}</p>
          {p.description.length > 130 && <button aria-expanded={expanded} onClick={()=>setExpanded(!expanded)}>{expanded ? "LESS" : "MORE"}</button>}
        </div>}
        <div className="release-actions">
          <button disabled={!tracks.length} aria-label="Shuffle" aria-pressed={p.shuffled} onClick={p.shuffle}><Shuffle/></button>
          <button disabled={!tracks.length} className="release-play" onClick={p.play}>{p.playing ? <><Pause fill="currentColor"/> Pause</> : <><Play fill="currentColor"/> Play</>}</button>
          <button aria-label={p.liked ? "Unfavourite" : "Favourite"} aria-pressed={p.liked} onClick={p.favourite}>{p.liked ? <Check/> : <Plus/>}</button>
          {p.lyrics}
        </div>
      </div>
    </header>
    {tracks.map((t,i)=>{
      const artist = t.artist?.name || t.artistName || (typeof t.artist==="string" ? t.artist : "");
      const credit = !single && artist !== p.item.artist?.name && artist;
      const active = p.active(t);
      return <div key={t.id || i} className="release-row" data-active={active || single}>
        {p.likedIds.includes(t.id) && <Star className="release-star" fill="currentColor" aria-label="Favourite"/>}
        <button onClick={()=>p.playSong(t)}>
          <span>{active && p.playing ? <Pause fill="currentColor"/> : i+1}</span>
          <span className="truncate">{t.title}{credit && <small className="truncate">{credit}</small>}</span>
          <time>{formatDuration(t.duration)}</time>
        </button>
        <TrackActionsDropdown glass context={p.single ? "track-page":"row"} track={p.single ? t : {...t,artist:t.artist || p.item.artist}} triggerClassName="h-7 w-7 border-0 bg-transparent hover:bg-transparent text-white/60 hover:text-white" {...lyrics}/>
      </div>;
    })}
    {!tracks.length && <p>No tracks available yet.</p>}
    <footer>{p.children}</footer>
  </div>;
}