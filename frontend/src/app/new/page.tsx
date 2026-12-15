import { getTrackCover } from "@/lib/utils";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { ChevronLeft, ChevronRight, Ellipsis } from "lucide-react";
import { SEO } from "@/components/shared/SEO";
import api from "@/lib/api";
import { usePlayerStore, type Track } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { useQuery } from "@tanstack/react-query";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { useAuthStore } from "@/store/authStore";
import { getClientLanguages } from "@/hooks/useHomepageData";
import "../home-layout.css";
import "./new.css";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation } from "@/lib/shelfNavigation";

type Song = Track & { explicit?: boolean };
type Card = { id: string; title: string; by: string; image: string };
type Feed = { tracks: Song[]; charts: Card[]; playlists: Card[]; albums: Card[] };

function Art({ src, eager = false }: { src: string; eager?: boolean }) {
  return <img src={src} alt="" loading={eager ? "eager" : "lazy"} decoding="async"
    onError={e => { e.currentTarget.style.visibility = "hidden"; }} />;
}

function Rail({ title, kind = "", children }: { title: string; kind?: string; children: ReactNode }) {
  const rail = useRef<HTMLDivElement>(null);
  const shelf = useShelfNavigation();
  const [edges, setEdges] = useState([false, false]);
  useEffect(() => {
    const el = rail.current!;
    const update = () => setEdges([el.scrollLeft > 1, el.scrollLeft + el.clientWidth < el.scrollWidth - 1]);
    const observer = new ResizeObserver(update);
    observer.observe(el);
    el.addEventListener("scroll", update);
    return () => { observer.disconnect(); el.removeEventListener("scroll", update); };
  }, [children]);
  function move(direction: number) {
    const el = rail.current!;
    if (el.children.length < 2) return;
    const step = el.children[1]?.getBoundingClientRect().left - el.children[0].getBoundingClientRect().left;
    const width = el.parentElement!.clientWidth;
    el.scrollBy({ left: direction * Math.max(1, Math.floor(width / step)) * step,
      behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth" });
  }
  return <section aria-label={title} className={"zen-home-shelf " + kind}>
    {kind !== "zn-features" && <div className="zen-home-section-heading">
      <h2><Link to={shelf.href(title)} state={{shelfFrom:true}}>{title}<ChevronRight strokeWidth={3} /></Link></h2>
    </div>}
    <div className="zen-home-shelf-wrap">
      <div ref={rail} className="zen-home-scroll">{children}</div>
      {edges[0] && <button className="zen-home-arrow zen-home-arrow-left" aria-label={"Previous " + title} onClick={() => move(-1)}><ChevronLeft /></button>}
      {edges[1] && <button className="zen-home-arrow zen-home-arrow-right" aria-label={"Next " + title} onClick={() => move(1)}><ChevronRight /></button>}
    </div>
  </section>;
}

function play(track: Song, queue: Song[], name: string) {
  usePlayerStore.getState().setTrack(track, queue, name);
  useUIStore.getState().setPlayerMinimized(false);
}

function Covers({ title, items, albums = false }: { title: string; items: Card[]; albums?: boolean }) {
  if (!items.length) return null;
  return <Rail title={title}>{items.map(item =>
    <Link className="zen-home-cell zn-card" key={item.id}
      to={albums ? "/album/" + item.id : "/new?playlist=" + item.id + "&title=" + encodeURIComponent(item.title)}>
      <div className="zn-art"><Art src={albums ? getTrackCover(item,"album") : item.image} /></div>
      <div className="zn-title">{item.title}</div>
      <div className="zn-muted">{item.by}</div>
    </Link>
  )}</Rail>;
}

function Songs({ tracks, title, full = false }: { tracks: Song[]; title: string; full?: boolean }) {
  if (!tracks.length) return null;
  const items = tracks.map(track =>
    <div key={track.id} className="zn-song">
      <button className="zn-play" onClick={() => play(track, tracks, title)}>
        <span className="zn-art"><Art src={getTrackCover(track)} /></span>
        <span className="min-w-0"><span className="truncate block">{track.title}{track.explicit && <small>E</small>}</span>
          <span className="zn-muted truncate block">{track.artistName || track.artist?.name}</span></span>
      </button>
      <TrackActionsDropdown track={track} trigger={
        <button className="zn-options" aria-label={"Options for " + track.title}><Ellipsis /></button>
      } />
    </div>);
  return full ? <div className="zn-list">
    <button className="zn-primary" onClick={() => play(tracks[0], tracks, title)}>Play all</button>{items}
  </div> : <Rail title={title} kind="zn-songs">{items}</Rail>;
}

function Releases({ data }: { data: Feed }) {
  const { tracks, charts, playlists, albums } = data;
  return <div className="zen-home-shelves">
    {!!tracks.length && <Rail title="Featured releases" kind="zn-features">
      {tracks.slice(0, 6).map((track, index) =>
        <button key={track.id} className="zen-home-cell" onClick={() => play(track, tracks, "New")}>
          <div className="zn-label">NEW SINGLE</div>
          <div className="truncate">{track.title}</div>
          <div className="truncate zn-muted">{track.artistName || track.artist?.name}</div>
          <div className="zn-art">
            <Art src={getTrackCover(track)} eager={index < 2} />
            <div className="zn-caption"><span>Play now</span><Art src={getTrackCover(track)} eager={index < 2} /></div>
          </div>
        </button>)}
    </Rail>}
    <Covers title="Top Charts" items={charts} />
    <Covers title="Featured Playlists" items={playlists} />
    <Songs tracks={tracks} title="Best New Songs" />
    <Covers title="Latest Albums" items={albums} albums />
  </div>;
}

export default function NewPage() {
  const [params] = useSearchParams();
  const shelf = useShelfNavigation();
  const playlist = params.get("playlist") || "";
  const title = playlist ? params.get("title")?.slice(0, 120) || "Playlist" : "New";
  const preferences = useAuthStore(s => s.user?.preferences?.languages);
  const languages = getClientLanguages(preferences).map(l => String(l).toLowerCase())
    .filter(l => /^[a-z]{2,20}$/.test(l)).slice(0, 5).join(",") || "english";
  const feed = useQuery({
    queryKey: ["web-new", languages],
    queryFn: async ({ signal }) => (await api.get<Feed>("search/web/new", { params: { languages }, signal })).data,
    enabled: !playlist,
    staleTime: 15 * 60_000,
    refetchInterval: 15 * 60_000,
    refetchOnWindowFocus: true,
    retry: 1,
  });
  const collection = useQuery({
    queryKey: ["web-new-playlist", playlist],
    queryFn: async ({ signal }) => (await api.get<{ tracks: Song[] }>("search/web", {
      params: { q: title, playlist }, signal,
    })).data.tracks,
    enabled: !!playlist,
    staleTime: 5 * 60_000,
    retry: 1,
  });
  const current = playlist ? collection : feed;
  if (!playlist && shelf.selected !== null) {
    const data = feed.data;
    const groups = [{title:"Top Charts",items:data?.charts || [],kind:"playlist"},{title:"Featured Playlists",items:data?.playlists || [],kind:"playlist"},{title:"Best New Songs",items:data?.tracks || [],kind:"track"},{title:"Latest Albums",items:data?.albums || [],kind:"album"}];
    const selected = groups.find(group => group.title === shelf.selected);
    return <ShelfPage title={selected?.title || "Collection"} items={selected?.items || []} kind={selected?.kind} loading={feed.isPending} error={feed.isError || !selected} retry={feed.refetch} parentHref={shelf.parentHref}
      renderItem={selected?.kind === "playlist" || selected?.kind === "album" ? item => <Link className="zen-shelf-custom" to={selected.kind === "album" ? "/album/" + encodeURIComponent(item.id) : "/new?playlist=" + encodeURIComponent(item.id) + "&title=" + encodeURIComponent(item.title)}><span className="zen-shelf-custom-art"><Art src={selected.kind === "album" ? getTrackCover(item,"album") : item.image}/></span><span className="zen-shelf-custom-title">{item.title}</span><span className="zen-shelf-custom-meta">{item.by}</span></Link> : undefined}/>;
  }
  return <div className="zen-home zn-new">
    <SEO title={title} />
    {playlist && <Link className="zn-back" to="/new"><ChevronLeft /> New</Link>}
    <header className="zen-home-heading"><h1 className="music-page-title">{title}</h1></header>
    {current.isPending && <div className="zn-message" role="status">Loading music...</div>}
    {current.isError && <div className="zn-message" role="alert">
      {current.data ? "Showing the last available tracks." : "Music is temporarily unavailable."}
      <button className="zn-primary" onClick={() => current.refetch()}>Try again</button>
    </div>}
    {playlist ? collection.data && <Songs tracks={collection.data} title={title} full />
      : feed.data && <Releases data={feed.data} />}
  </div>;
}