"use client";
import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation } from "@/lib/shelfNavigation";

import { SEO } from "@/components/shared/SEO";



/**

 * TrackPage — Apple Music song/album-page style

 *

 * Mobile  (<640)   : centered artwork → title → artist → meta → action row → list

 * Tablet  (640–767): same stack, larger artwork

 * md+     (768+)   : artwork left, metadata + actions right (bottom-aligned)

 *

 * • Song row is minimal: index / play · title + artist · duration (tap row to play).

 *   No album name and no three-dot menu inside the list.

 * • The three-dot menu and all other actions live only in the hero.

 * • "More by [Artist]" and "You Might Also Like" carousels are unchanged in content.

 */



import { useParams, useRouter } from "next/navigation";

import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";

import Link from "next/link";

import React, { useState, useEffect, useCallback, useRef } from "react";

import { motion, AnimatePresence, useReducedMotion } from "framer-motion";

import { Disc3, Check, X, ChevronLeft, ChevronRight } from "lucide-react";

import { SFLyrics } from "@/components/ui/SwiftUIIcons";



import api from "@/lib/api";

import { ZenLoading } from "@/components/ui/ZenLoading";
import { ReleasePageSkeleton } from "@/components/shared/PageSkeletons";

import { usePlayerStore } from "@/store/player";

import { useUIStore } from "@/store/ui";

import { ReleaseDetail } from "@/components/shared/ReleaseDetail";
import { ArtistLinks } from "@/components/shared/ArtistLinks";

import { ContentRow } from "@/components/shared/ContentRow";

import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";

import { MediaActionButtons } from "@/components/shared/MediaActionButtons";

import { applyArtworkTheme, resetArtworkTheme, extractArtworkAverageColor } from "@/lib/theme";

import { getMediaUrl, cn, formatDisplayTitle, decodeHtmlEntities } from "@/lib/utils";



/**

 * If your MediaActionButtons does NOT already render the three-dot menu itself,

 * set this to true and the hero will render TrackActionsDropdown next to the

 * lyrics button. Leave false if MediaActionButtons already shows the ⋯ button

 * (avoids a duplicate).

 */

const RENDER_HERO_MENU_SEPARATELY = false;



/* ─────────────────────────────────── Micro pieces ─────────────────────────────────── */



function Equalizer({ playing }: { playing: boolean }) {

  const reduce = useReducedMotion();

  const frames = [

    [0.35, 1, 0.45, 0.85, 0.35],

    [0.9, 0.4, 1, 0.5, 0.9],

    [0.5, 0.85, 0.35, 1, 0.5],

  ];

  return (

    <span className="flex h-3.5 items-end gap-[2px]" aria-hidden="true">

      {frames.map((f, i) => (

        <motion.span

          key={i}

          className="w-[2.5px] origin-bottom rounded-full bg-brand"

          style={{ height: "100%" }}

          animate={playing && !reduce ? { scaleY: f } : { scaleY: 0.3 }}

          transition={

            playing && !reduce

              ? { duration: 0.8 + i * 0.12, repeat: Infinity, ease: "easeInOut" }

              : { duration: 0.2 }

          }

        />

      ))}

    </span>

  );

}



/* Horizontal scroll carousel — same structure as FansAlsoLike on the artist page */

function HorizontalCarousel({

  title,

  seeAllHref,

  children,

}: {

  title: string;

  seeAllHref?: string;

  children: React.ReactNode;

}) {

  const [el, setEl] = useState<HTMLDivElement | null>(null);

  const [canL, setCanL] = useState(false);

  const [canR, setCanR] = useState(false);



  const check = useCallback(() => {

    if (!el) return;

    setCanL(el.scrollLeft > 4);

    setCanR(el.scrollLeft < el.scrollWidth - el.clientWidth - 4);

  }, [el]);



  useEffect(() => {

    check();

    if (!el) return;

    el.addEventListener("scroll", check, { passive: true });

    const ro = new ResizeObserver(check);

    ro.observe(el);

    return () => {

      el.removeEventListener("scroll", check);

      ro.disconnect();

    };

  }, [el, check]);



  const scroll = (dir: "left" | "right") => {

    if (!el) return;

    const style = getComputedStyle(el);

    const visible = el.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);

    el.scrollBy({ left: (dir === "left" ? -1 : 1) * Math.max(visible * 0.85, 240), behavior: "smooth" });

  };



  const EDGE_L = "calc(var(--sb-w) + var(--row-gutter, 20px))";

  const EDGE_R = "calc(var(--rp-w) + var(--row-gutter, 20px))";



  const arrowBase =

    "am-glass-chip absolute top-[calc(50%-28px)] z-30 hidden h-12 w-9 -translate-y-1/2 items-center justify-center " +

    "rounded-full text-white shadow-[0_8px_24px_rgba(0,0,0,0.45)] opacity-0 outline-none md:flex " +

    "transition-[opacity,transform] duration-300 hover:scale-105 active:scale-90 " +

    "group-hover/carousel:opacity-100 focus-visible:opacity-100 cursor-pointer";



  return (

    <section className="group/carousel mb-10 w-full select-none md:mb-14">

      <div className="mb-2 flex items-end justify-between md:mb-3" style={{ paddingInline: "var(--row-gutter, 20px)" }}>

        <h2 className="text-[19px] font-semibold leading-tight tracking-[-0.022em] text-white md:text-[22px]">

          {title}

        </h2>

        {seeAllHref && (

          <Link href={seeAllHref} className="text-[13px] font-semibold text-brand hover:underline">

            See All

          </Link>

        )}

      </div>



      <div

        className="am-layout-transition relative"

        style={{

          marginLeft: "calc(var(--sb-w) * -1)",

          marginRight: "calc(var(--rp-w) * -1)",

        }}

      >

        {canL && (

          <button

            type="button"

            onClick={() => scroll("left")}

            aria-label="Scroll left"

            className={cn(arrowBase, "am-layout-transition")}

            style={{ left: "calc(var(--sb-w) + 12px)" }}

          >

            <ChevronLeft size={22} strokeWidth={2.4} />

          </button>

        )}

        {canR && (

          <button

            type="button"

            onClick={() => scroll("right")}

            aria-label="Scroll right"

            className={cn(arrowBase, "am-layout-transition")}

            style={{ right: "calc(var(--rp-w) + 12px)" }}

          >

            <ChevronRight size={22} strokeWidth={2.4} />

          </button>

        )}



        <div

          ref={setEl}

          className="am-layout-transition no-scrollbar flex snap-x snap-proximity gap-3 overflow-x-auto overscroll-x-contain pb-4 pt-1 sm:gap-4 md:gap-5 md:pb-6"

          style={{

            paddingLeft: EDGE_L,

            paddingRight: EDGE_R,

            scrollPaddingLeft: EDGE_L,

            scrollPaddingRight: EDGE_R,

            WebkitOverflowScrolling: "touch",

          }}

        >

          {children}

        </div>

      </div>

    </section>

  );

}



/* ─────────────────────────────────── Page ─────────────────────────────────── */



export default function TrackPage() {

  const params = useParams();

  const router = useRouter();

  const rawId = Array.isArray(params?.id) ? params.id[0] : (params?.id as string);

  const id = rawId ? rawId.replace(/^(itunes-)+/, "itunes-") : rawId;



  const currentTrack = usePlayerStore((s) => s.currentTrack);

  const isPlaying = usePlayerStore((s) => s.isPlaying);

  const setTrack = usePlayerStore((s) => s.setTrack);

  const togglePlay = usePlayerStore((s) => s.togglePlay);

  const isShuffled = usePlayerStore((s) => s.isShuffled);

  const toggleShuffle = usePlayerStore((s) => s.toggleShuffle);

  const queue = usePlayerStore((s) => s.queue);

  const updateCurrentTrackData = usePlayerStore((s) => s.updateCurrentTrackData);



  const { setPlayerMinimized, isLyricsOpen, setIsLyricsOpen } = useUIStore();

  const setPageCoverUrl = useUIStore((s) => s.setPageCoverUrl);

  const queryClient = useQueryClient();
  const shelf = useShelfNavigation();



  const [previousTrackId, setPreviousTrackId] = useState<string | null>(currentTrack?.id || null);



  useEffect(() => {

    if (currentTrack && previousTrackId && currentTrack.id !== previousTrackId) {

      if (!currentTrack.id.startsWith("yt-")) router.replace(`/track/${currentTrack.id}`);

    }

    if (currentTrack) setPreviousTrackId(currentTrack.id);

  }, [currentTrack, previousTrackId, router]);



  /* ─── Main track query ─── */

  const { data: dbTrack, isLoading } = useQuery({

    queryKey: ["track-detail", id],

    queryFn: async () => (await api.get(`/tracks/${id}`)).data,

    enabled: !!id,

    refetchInterval: (query: any) => {

      const d = query?.state?.data;

      if (!d) return false;

      if (!d.palette || !d.lyrics || !d.synced_lyrics) return 2000;

      return false;

    },

  });



  const currentOrQueueTrack =

    currentTrack && (currentTrack.id === id || (currentTrack as any).youtubeId === id)

      ? currentTrack

      : queue.find((t) => t.id === id || (t as any).youtubeId === id);



  const track = dbTrack || currentOrQueueTrack;



  // Stabilise the cover URL so the artwork tint effect only re-fires when the

  // URL genuinely changes (prevents a double-flash when currentOrQueueTrack and

  // dbTrack deliver the same URL at different times).

  const rawCoverUrl = track ? getMediaUrl(track.coverUrl) || "/logo.png" : null;

  const [trackCoverUrl, setTrackCoverUrl] = useState<string | null>(rawCoverUrl);

  useEffect(() => {

    if (rawCoverUrl && rawCoverUrl !== "/logo.png" && rawCoverUrl !== trackCoverUrl) {

      setTrackCoverUrl(rawCoverUrl);

    } else if (rawCoverUrl && trackCoverUrl === null) {

      setTrackCoverUrl(rawCoverUrl);

    }

    // eslint-disable-next-line react-hooks/exhaustive-deps

  }, [rawCoverUrl]);



  /* ─── Artist ID for related queries ─── */

  const artistId = dbTrack?.artist?.id || dbTrack?.artistId;



  /* ─── More by this artist ─── */

  const { data: artistData, isLoading: artistShelfLoading } = useQuery({

    queryKey: ["artist-for-track", artistId],

    queryFn: async () => {

      if (!artistId) return null;

      const res = await api.get(`/artists/${encodeURIComponent(artistId)}`);

      return res.data;

    },

    enabled: !!artistId,

    staleTime: 1000 * 60 * 10,

  });



  /* ─── Similar / Recommended songs (You Might Also Like) ─── */
  const { data: similarData, isLoading: similarShelfLoading } = useQuery({
    queryKey: ["track-similar", id],
    queryFn: async () => {
      if (!id) return null;
      try {
        const res = await api.get(`/tracks/${encodeURIComponent(id)}/similar`);
        return res.data;
      } catch {
        return null;
      }
    },
    enabled: !!id,
    staleTime: 1000 * 60 * 10,
  });

  /* ─── Related artists (You Might Also Like fallback) ─── */

  const { data: relatedArtists = [] } = useQuery({

    queryKey: ["related-artists-for-track", artistId],

    queryFn: async () => {

      if (!artistId) return [];

      try {

        const res = await api.get(`/artists/${encodeURIComponent(artistId)}/related`);

        return Array.isArray(res.data) ? res.data : [];

      } catch {

        return [];

      }

    },

    enabled: !!artistId,

    staleTime: 1000 * 60 * 10,

  });



  /* ─── Artwork tint (cancel guard so a late promise never re-tints after reset) ─── */

  useEffect(() => {

    if (!trackCoverUrl) return;

    let cancelled = false;

    extractArtworkAverageColor(trackCoverUrl).then((rgb) => {

      if (!cancelled && rgb) applyArtworkTheme(rgb[0], rgb[1], rgb[2]);

    });

    // Do NOT reset here — that would flash neutral on every URL change.

    return () => {

      cancelled = true;

    };

  }, [trackCoverUrl]);



  // Reset the theme only when the page really unmounts.

  useEffect(() => {

    return () => resetArtworkTheme();

  }, []);



  /* ─── Instant DB import for YT/unsaved tracks ─── */

  useEffect(() => {

    if (!dbTrack && currentOrQueueTrack && !isLoading) {

      api

        .post("/tracks/import-instant", {

          title: currentOrQueueTrack.title,

          artistName:

            currentOrQueueTrack.artist?.name || (currentOrQueueTrack as any).artistName || "Unknown Artist",

          albumTitle: currentOrQueueTrack.album?.title || (currentOrQueueTrack as any).albumTitle,

          coverUrl: currentOrQueueTrack.coverUrl,

          audioUrl: currentOrQueueTrack.audioUrl,

          duration: currentOrQueueTrack.duration,

          lyrics: currentOrQueueTrack.lyrics,

          id: currentOrQueueTrack.id,

          sourceId: (currentOrQueueTrack as any).youtubeId,

        })

        .then((res) => {

          if (res.data) {

            queryClient.setQueryData(["track-detail", id], res.data);

            queryClient.invalidateQueries({ queryKey: ["track-detail", id] });

          }

        })

        .catch((err) => console.warn("[TrackPage] Instant auto-import warning:", err.message));

    }

  }, [dbTrack, currentOrQueueTrack, isLoading, id, queryClient]);



  /* ─── Push enriched metadata into the player ─── */

  useEffect(() => {

    if (dbTrack && currentTrack?.id === dbTrack.id) {

      const needsLyrics = !currentTrack.lyrics && dbTrack.lyrics;

      const needsPalette = !currentTrack.palette && dbTrack.palette;

      const needsSynced = !currentTrack.synced_lyrics && dbTrack.synced_lyrics;

      if (needsLyrics || needsPalette || needsSynced) {

        updateCurrentTrackData({

          lyrics: dbTrack.lyrics || currentTrack.lyrics,

          synced_lyrics: dbTrack.synced_lyrics || currentTrack.synced_lyrics,

          romanizedLyrics: dbTrack.romanizedLyrics || currentTrack.romanizedLyrics,

          palette: dbTrack.palette || currentTrack.palette,

        });

      }

    }

    // eslint-disable-next-line react-hooks/exhaustive-deps

  }, [dbTrack?.id, dbTrack?.lyrics, dbTrack?.palette, dbTrack?.synced_lyrics, currentTrack?.id, updateCurrentTrackData]);



  /* ─── Background worker events ─── */

  useEffect(() => {

    const handler = (e: any) => {

      if (e?.detail?.id === id) queryClient.invalidateQueries({ queryKey: ["track-detail", id] });

    };

    window.addEventListener("zenify:track-updated", handler);

    return () => window.removeEventListener("zenify:track-updated", handler);

  }, [id, queryClient]);



  /* ─── Page cover ─── */

  useEffect(() => {

    if (track?.coverUrl) setPageCoverUrl(track.coverUrl);

  }, [track?.coverUrl, setPageCoverUrl]);

  useEffect(() => () => setPageCoverUrl(null), [setPageCoverUrl]);



  /* ─── Toast (timer is cleared so quick successive toasts don't cut each other off) ─── */

  const [toast, setToast] = useState<{ msg: string; type: "success" | "error" } | null>(null);

  const toastTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const showToast = (msg: string, type: "success" | "error" = "success") => {

    setToast({ msg, type });

    useUIStore.getState().showToast(msg, type);

    if (toastTimer.current) clearTimeout(toastTimer.current);

    toastTimer.current = setTimeout(() => setToast(null), 2500);

  };

  useEffect(

    () => () => {

      if (toastTimer.current) clearTimeout(toastTimer.current);

    },

    []

  );



  /* ─── Likes ─── */

  const { data: likedTrackIds = [] } = useQuery<string[]>({

    queryKey: ["liked-track-ids"],

    queryFn: async () => {

      try {

        const res = await api.get("tracks/liked");

        const arr = Array.isArray(res.data) ? res.data : res.data?.items || [];

        return likedTrackIdsFor(arr);

      } catch {

        return [];

      }

    },

    staleTime: 1000 * 60 * 5,

  });

  const isLiked = likedTrackIds.includes(id) || (track?.id && likedTrackIds.includes(track.id));



  const toggleLikeMutation = useMutation({

    mutationFn: async () => {

      const targetId = track?.id || id;

      const res = await api.post(`tracks/${encodeURIComponent(String(targetId))}/like`, track);

      return res.data;

    },

    onMutate: async () => {

      await queryClient.cancelQueries({ queryKey: ["liked-track-ids"] });

      const prev = queryClient.getQueryData<string[]>(["liked-track-ids"]) || [];

      const targetId = track?.id || id;

      const was = prev.includes(targetId) || prev.includes(id);

      const next = was ? prev.filter((t) => t !== id && t !== targetId) : [...prev, targetId];

      queryClient.setQueryData(["liked-track-ids"], next);



      return { prev };

    },

    onSuccess: data => showToast(data.liked ? "Added to Favourites" : "Removed from Favourites"),
    onError: (_e, _v, ctx) => {

      if (ctx?.prev !== undefined) queryClient.setQueryData(["liked-track-ids"], ctx.prev);

      showToast("Failed to update liked state", "error");

    },

    onSettled: () => {

      queryClient.invalidateQueries({ queryKey: ["liked-track-ids"] });

      queryClient.invalidateQueries({ queryKey: ["liked-tracks"] });
      queryClient.invalidateQueries({ queryKey: ["search-library"] });

      queryClient.invalidateQueries({ queryKey: ["library-overview"] });

    },

  });



  /* ─── Playback ─── */

  const isCurrentTrack = currentTrack?.id === id || (!!track && currentTrack?.id === track.id);

  const isCurrentTrackPlaying = isCurrentTrack && isPlaying;



  /** Start this track (setTrack autoplays), keeping it in the existing queue. */

  const startTrack = () => {

    if (!track) return;

    const inQueue = queue.some((t) => t.id === track.id);

    setTrack(track, inQueue ? queue : [...queue, track]);

    setPlayerMinimized(false);

  };



  const handlePlayTrack = (e?: React.SyntheticEvent) => {

    e?.stopPropagation();

    if (!track) return;

    if (isCurrentTrack) togglePlay();

    else startTrack();

  };



  const handleShuffle = (e?: React.SyntheticEvent) => {

    e?.stopPropagation();

    toggleShuffle();

    // Shuffling a not-yet-playing song also starts it. We don't call togglePlay

    // afterwards: setTrack already autoplays and a second toggle would pause it.

    if (!isCurrentTrack) startTrack();

  };



  const handleLyricsToggle = () => setIsLyricsOpen(!isLyricsOpen);



  /* ─── Loading / not found ─── */

  if (isLoading && !track)
    return <ReleasePageSkeleton />;



  if (!track)

    return (

      <div className="flex min-h-[60vh] flex-col items-center justify-center gap-4 px-6 text-center">

        <div className="flex size-20 items-center justify-center rounded-[18px] bg-white/[0.06]">

          <Disc3 size={36} className="text-white/25" strokeWidth={1.2} />

        </div>

        <p className="text-[15px] font-medium text-white/50">Song not found</p>

        <button

          onClick={() => router.back()}

          className="cursor-pointer rounded-full bg-white/[0.14] px-5 py-2 text-[14px] font-semibold text-brand hover:bg-white/[0.2]"

        >

          Go Back

        </button>

      </div>

    );



  /* ─── Derived display data ─── */

  const coverUrl = trackCoverUrl || getMediaUrl(track.coverUrl) || "/logo.png";

  const durationSec = Math.max(0, Math.floor(Number(track.duration) || 0));

  const durationStr = `${Math.floor(durationSec / 60)}:${String(durationSec % 60).padStart(2, "0")}`;

  // Apple Music rounds the total ("1 song, 4 minutes"); never show "0 minutes".

  const totalMins = Math.max(1, Math.round(durationSec / 60));

  const formattedTitle = formatDisplayTitle(track.title) || "";



  const extractMovieFromTitle = (s: string): string | null => {

    if (!s) return null;

    const m = decodeHtmlEntities(s).match(/[\(\[]\s*From\s+["'"]?([^"'"\)\]]+)["'"]?\s*[\)\]]/i);

    return m ? m[1].trim() : null;

  };



  const embeddedMovie = extractMovieFromTitle(track.title);

  const rawAlbumTitle = decodeHtmlEntities(

    (track.album?.title || (track as any).albumTitle || (track as any).collectionName || "").trim()

  );

  const rawAlbumId = track.album?.id || track.albumId || (track as any).collectionId;



  const isDummyAlbum =

    !rawAlbumTitle ||

    rawAlbumTitle.toLowerCase() === "single" ||

    rawAlbumTitle.toLowerCase() === "unknown" ||

    rawAlbumTitle.toLowerCase() === "undefined";



  const isSameAsSong = rawAlbumTitle.toLowerCase() === (track.title || "").trim().toLowerCase();

  const hasRealAlbum = !isDummyAlbum && !!rawAlbumId && !isSameAsSong;



  const albumDisplay = hasRealAlbum ? rawAlbumTitle : null;

  const albumHref = hasRealAlbum ? `/album/${encodeURIComponent(String(rawAlbumId))}` : undefined;

  const hasAlbum = !!albumDisplay && !!albumHref;



  const dateSrc = track.releaseDate || track.album?.releaseDate || (track.album?.year ? `${track.album.year}-01-01` : null);

  const parsedDate = dateSrc ? new Date(dateSrc) : null;

  const validDate = parsedDate && !Number.isNaN(parsedDate.getTime()) ? parsedDate : null;

  const releaseDate = validDate

    ? validDate.toLocaleDateString("en-US", { day: "numeric", month: "long", year: "numeric" })

    : "";

  const year = validDate ? String(validDate.getFullYear()) : (track.album?.year ? String(track.album.year) : "");

  const genre: string =

    typeof (track as any).genre === "string" ? (track as any).genre : (track as any).genre?.name || "";



  const titleSize =

    formattedTitle.length > 40

      ? "text-[22px] sm:text-[26px] md:text-[28px]"

      : formattedTitle.length > 28

      ? "text-[24px] sm:text-[30px] md:text-[34px]"

      : "text-[26px] sm:text-[34px] md:text-[40px]";



  /* Albums by the same artist (strip the current track's album) */

  const otherAlbums: any[] = (artistData?.albums || []).filter(

    (a: any) => a.id !== rawAlbumId && a.id !== (track.album?.id || track.albumId)

  );



  const visibleRelated: any[] = relatedArtists.filter((r: any) => r?.id && r.id !== artistId);



  const artistName: string = track.artist?.name || (track as any).artistName || artistData?.name || "";

  /* ─── Recommendation shelves (Home page card geometry) ─── */
  const moreByArtistItems: any[] = (() => {
    const seen = new Set<string>();
    const out: any[] = [];
    const currentAlbId = String(rawAlbumId || track.album?.id || track.albumId || "");
    const pushItem = (item: any, asAlbum: boolean) => {
      if (!item?.id) return;
      const itemId = String(item.id);
      if (itemId === String(id) || (currentAlbId && itemId === currentAlbId) || seen.has(itemId)) return;
      seen.add(itemId);
      out.push(
        asAlbum
          ? { ...item, isAlbum: true, type: "album", artist: item.artist || { id: artistId, name: artistName } }
          : item
      );
    };
    (artistData?.singles || []).forEach((a: any) => pushItem(a, true));
    otherAlbums.forEach((a: any) => pushItem(a, true));
    (similarData?.moreFromArtist || []).forEach((t: any) => pushItem(t, false));
    return out;
  })();

  const featuredOnItems: any[] = (() => {
    const raw = artistData?.featuredInPlaylists || artistData?.playlists || [];
    const seen = new Set<string>();
    const out: any[] = [];
    for (const pl of raw) {
      if (!pl?.id || seen.has(String(pl.id))) continue;
      seen.add(String(pl.id));
      out.push({
        ...pl,
        title: pl.title || pl.name,
        coverUrl: pl.coverUrl || pl.imageUrl || pl.image,
        isPlaylist: true,
        type: "playlist",
      });
    }
    return out;
  })();

  const recommendedSongs: any[] = (() => {
    const raw =
      (similarData?.similarTracks?.length ? similarData.similarTracks : null) ||
      artistData?.topTracks ||
      [];
    const seen = new Set<string>();
    const out: any[] = [];
    for (const t of raw) {
      if (!t?.id || String(t.id) === String(id) || seen.has(String(t.id))) continue;
      seen.add(String(t.id));
      out.push(t);
    }
    return out;
  })();

  if (shelf.selected !== null) {
    const groups = [{ key:"more-by-artist", title:`More by ${artistName}`, items:moreByArtistItems }, {key:"featured-on",title:"Featured On",items:featuredOnItems}, {key:"you-might-also-like",title:"You Might Also Like",items:recommendedSongs}];
    const selected = groups.find(group => group.key === shelf.selected);
    return <ShelfPage title={selected?.title || "Collection"} items={selected?.items || []} loading={artistShelfLoading || similarShelfLoading} parentHref={shelf.parentHref}/>;
  }
  const hasLowerShelves =
    moreByArtistItems.length > 0 || featuredOnItems.length > 0 || recommendedSongs.length > 0;



  const handleLyricsButton = (e: React.MouseEvent) => {

    e.stopPropagation();

    if (!isCurrentTrack) startTrack();

    handleLyricsToggle();

  };



  /* Small meta line under the artist — built from parts so no dangling separators */

  const metaParts: React.ReactNode[] = [];
  if (genre) metaParts.push(<span key="genre">{genre}</span>);
  if (year) metaParts.push(<span key="year">{year}</span>);
  if (!genre && !year && hasAlbum) {
    metaParts.push(
      albumHref ? (
        <Link key="album" href={albumHref} className="transition-colors hover:text-white hover:underline">
          {albumDisplay}
        </Link>
      ) : (
        <span key="album">{albumDisplay}</span>
      )
    );
  }
  return (

    <div className="release-page">
      <SEO
        title={
          formattedTitle
            ? `${formattedTitle}${artistName ? ` by ${artistName}` : ""} – Lyrics & Stream`
            : "Song"
        }
        description={`Listen to ${formattedTitle || "this track"}${artistName ? ` by ${artistName}` : ""}${albumDisplay ? ` from ${albumDisplay}` : ""} with sub-second synchronized lyrics and Studio FX on Zenify.`}
        path={`/track/${encodeURIComponent(id || track.id || "")}`}
        image={coverUrl}
        type="music.song"
        jsonLd={{
          "@context": "https://schema.org",
          "@type": "MusicRecording",
          name: formattedTitle || track.title,
          url: `https://listenzenify.vercel.app/track/${encodeURIComponent(id || track.id || "")}`,
          byArtist: artistName ? { "@type": "MusicGroup", name: artistName } : undefined,
          inAlbum: albumDisplay ? { "@type": "MusicAlbum", name: albumDisplay } : undefined,
          duration: durationSec > 0 ? `PT${Math.floor(durationSec / 60)}M${durationSec % 60}S` : undefined,
          genre: genre || undefined,
          datePublished: year || undefined,
        }}
      />

      <ReleaseDetail key={id} single item={track} title={formattedTitle} cover={coverUrl}
        artists={<ArtistLinks track={track} maxArtists={4} linkClassName="hover:underline"/>}
        meta={metaParts.map((part,i)=><React.Fragment key={i}>{i>0 && " \u00b7 "}{part}</React.Fragment>)}
        playing={!!isCurrentTrackPlaying} active={()=>isCurrentTrack} liked={!!isLiked} likedIds={likedTrackIds}
        shuffled={isCurrentTrack && isShuffled} shuffle={handleShuffle} play={handlePlayTrack}
        playSong={()=>handlePlayTrack()} favourite={()=>{if (!toggleLikeMutation.isPending) toggleLikeMutation.mutate()}}
        lyrics={<button aria-label="Lyrics" aria-pressed={isLyricsOpen} onClick={handleLyricsButton}><SFLyrics size={15} filled={isLyricsOpen}/></button>}
        onLyricsToggle={handleLyricsToggle} isLyricsOpen={isLyricsOpen}>
        {releaseDate && <p>{releaseDate}</p>}
        <p>1 song, {totalMins} minute{totalMins!==1?"s":""}</p>
        {((track as any).copyrightLabel || (track as any).copyright) && <p>{(track as any).copyrightLabel || (track as any).copyright}</p>}
        {hasAlbum && albumHref && <Link href={albumHref} className="hover:underline">{albumDisplay}</Link>}
      </ReleaseDetail>
      {hasLowerShelves && (
        <div
          className="am-layout-transition relative z-10 bg-black/15"
          style={{
            marginLeft: "calc(var(--sb-w) * -1)",
            marginRight: "calc(var(--rp-w) * -1)",
            paddingLeft: "var(--sb-w)",
            paddingRight: "var(--rp-w)",
          }}
        >
          <div className="zen-home !min-h-0 !pt-8 !pb-28">
            <div className="zen-home-shelves">
              {moreByArtistItems.length > 0 && (
                <ContentRow
                  title={`More by ${artistName}`}
                  items={moreByArtistItems.slice(0,15)}
                  seeAllHref={shelf.href("more-by-artist")}
                />
              )}

              {featuredOnItems.length > 0 && (
                <ContentRow
                  title="Featured On"
                  items={featuredOnItems.slice(0,15)}
                  seeAllHref={shelf.href("featured-on")}
                />
              )}

              {recommendedSongs.length > 0 && (
                <ContentRow
                  title="You Might Also Like"
                  items={recommendedSongs.slice(0,20)}
                  seeAllHref={shelf.href("you-might-also-like")}
                />
              )}
            </div>
          </div>
        </div>
      )}

      {/* ── Toast ── */}

      <AnimatePresence>

        {toast && (

          <motion.div

            initial={{ opacity: 0, y: 12 }}

            animate={{ opacity: 1, y: 0 }}

            exit={{ opacity: 0, y: 8 }}

            transition={{ duration: 0.18 }}

            role="status"

            className="fixed bottom-28 left-1/2 z-[9999] flex max-w-[calc(100vw-2rem)] -translate-x-1/2 items-center gap-2.5 whitespace-nowrap rounded-xl border border-white/[0.14] bg-[#242426]/85 py-2.5 pl-3 pr-4 text-[13.5px] font-medium text-white shadow-[0_16px_40px_rgba(0,0,0,0.5)] backdrop-blur-2xl md:bottom-24"

          >

            <span

              className={cn(

                "flex size-5 shrink-0 items-center justify-center rounded-full",

                toast.type === "error" ? "bg-red-500/25 text-red-400" : "bg-emerald-500/25 text-emerald-400"

              )}

            >

              {toast.type === "success" ? <Check size={12} strokeWidth={3} /> : <X size={12} strokeWidth={3} />}

            </span>

            <span className="truncate">{toast.msg}</span>

          </motion.div>

        )}

      </AnimatePresence>

    </div>

  );

}