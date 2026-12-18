"use client";
import { matchesRelease } from "@/lib/mediaIdentity";
import { getTrackCover } from "@/lib/utils";
import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation } from "@/lib/shelfNavigation";

import { SEO } from "@/components/shared/SEO";
import { useParams } from "next/navigation";
import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { ZenLoading } from "@/components/ui/ZenLoading";
import { ReleasePageSkeleton } from "@/components/shared/PageSkeletons";
import { Disc3 } from "lucide-react";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { getMediaUrl, formatDisplayTitle } from "@/lib/utils";
import { ContentRow } from "@/components/shared/ContentRow";
import { ReleaseDetail } from "@/components/shared/ReleaseDetail";
import { ArtistLinks } from "@/components/shared/ArtistLinks";
import { applyArtworkTheme, resetArtworkTheme, extractArtworkAverageColor } from "@/lib/theme";
import { useAlbumLike } from "@/hooks/useAlbumLike";
import { useEffect } from "react";

export default function AlbumPage() {
  const params = useParams();
  const shelf = useShelfNavigation();

  const id = Array.isArray(params?.id) ? params.id[0] : (params?.id as string);
  const setTrack = usePlayerStore(s => s.setTrack);
  const setQueue = usePlayerStore(s => s.setQueue);
  const currentTrack = usePlayerStore(s => s.currentTrack);
  const isPlaying = usePlayerStore(s => s.isPlaying);
  const togglePlay = usePlayerStore(s => s.togglePlay);
  const isShuffled = usePlayerStore(s => s.isShuffled);
  const toggleShuffle = usePlayerStore(s => s.toggleShuffle);
  const { setPlayerMinimized } = useUIStore();
  const { data: album, isLoading, refetch } = useQuery({
    queryKey: ["album", id],
    queryFn: async () => {
      const res = await api.get(`/albums/${encodeURIComponent(id)}`);
      if (!matchesRelease(id, res.data)) throw new Error("Album identity mismatch");
      return res.data;
    },
    enabled: !!id, retry: false,
  });

  const { isLiked: isAlbumLiked, toggleLike: toggleAlbumLike } = useAlbumLike(
    album?.id || id,
    album
  );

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



  // Fetch more albums by this artist
  const artistId = album?.artistId || album?.artist?.id;
  const { data: artistData, isLoading: artistShelfLoading } = useQuery({
    queryKey: ["artist-albums", artistId],
    queryFn: async () => {
      if (!artistId) return null;
      const res = await api.get(`/artists/${encodeURIComponent(artistId)}`);
      return res.data;
    },
    enabled: !!artistId,
  });

  // Fetch related albums / artists for "You might also like"
  const { data: relatedArtists = [], isLoading: relatedShelfLoading } = useQuery({
    queryKey: ["artist-related", artistId],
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
  });

  const coverUrl = getTrackCover(album, "album");

  // Artwork tint — isCancelled guard + separate unmount reset
  useEffect(() => {
    if (!coverUrl) return;
    let cancelled = false;
    extractArtworkAverageColor(coverUrl).then((rgb) => {
      if (!cancelled && rgb) applyArtworkTheme(rgb[0], rgb[1], rgb[2]);
    });
    return () => { cancelled = true; };
  }, [coverUrl]);

  // Reset only on page unmount, not on every coverUrl change
  useEffect(() => {
    return () => resetArtworkTheme();
  }, []);

  const isTrackMatch = (t1: any, t2: any) => {
    if (!t1 || !t2) return false;
    return t1.id === t2.id;
  };

  const isAlbumActive = album?.tracks?.some((t: any) => isTrackMatch(currentTrack, t));
  const isAlbumCurrentlyPlaying = isAlbumActive && isPlaying;

  const handlePlayAlbum = () => {
    if (isAlbumActive) {
      togglePlay();
    } else if ((album?.tracks?.length || 0) > 0) {
      setQueue(album.tracks);
      setTrack(album.tracks[0], album.tracks);
      setPlayerMinimized(false);
    }
  };

  const handleShufflePlay = () => {
    if ((album?.tracks?.length || 0) > 0) {
      if (isAlbumActive) {
        toggleShuffle();
        return;
      }
      if (!isShuffled) toggleShuffle();
      const randomIndex = Math.floor(Math.random() * (album?.tracks?.length || 1));
      setTrack(album.tracks[randomIndex], album.tracks);
      setPlayerMinimized(false);
    }
  };

  const handlePlayTrack = (track: any) => {
    if (window.getSelection()?.toString()) return;
    if (isTrackMatch(currentTrack, track)) {
      togglePlay();
    } else {
      setQueue(album.tracks);
      setTrack(track, album.tracks);
      setPlayerMinimized(false);
    }
  };

  if (isLoading) {
    return <ReleasePageSkeleton />;
  }

  if (!album) {
    return (
      <div className="flex flex-col items-center justify-center min-h-[60vh] gap-4 opacity-40">
        <Disc3 size={64} strokeWidth={1} />
        <p className="text-sm font-bold tracking-tight text-white/50">Album unavailable</p>
        <button className="rounded-full bg-white/15 px-5 py-2" onClick={()=>void refetch()}>Try again</button>
      </div>
    );
  }

  const rawDate = album.releaseDate || (album.year ? `${album.year}-01-01` : null);
  let releaseYear = album.year ? String(album.year) : "";
  let formattedReleaseDate = "";
  if (rawDate) {
    const d = new Date(rawDate);
    if (!isNaN(d.getTime())) {
      releaseYear = String(d.getFullYear());
      formattedReleaseDate = d.toLocaleDateString(undefined, {
        day: "numeric",
        month: "long",
        year: "numeric",
      });
    } else {
      const match = String(rawDate).match(/\d{4}/);
      if (match) {
        releaseYear = match[0];
        formattedReleaseDate = match[0];
      }
    }
  }

  const trackCount = album?.tracks?.length || 0;
  const totalSeconds = album?.tracks?.reduce((acc: number, t: any) => acc + (t.duration || 0), 0) || 0;
  const totalHours = Math.floor(totalSeconds / 3600);
  const totalMins = Math.floor((totalSeconds % 3600) / 60);
  const totalDurationStr =
    totalHours > 0 ? `${totalHours} hr ${totalMins} min` : `${totalMins} minutes`;

  const albumDescription =
    album.description ||
    album.overview ||
    `Experience the official album "${album.title}" by ${album.artist?.name || "various artists"}. High-fidelity lossless audio streaming on Zenify.`;

  const otherAlbums = (artistData?.albums || [])
    .filter((a: any) => a.id !== album.id)
    .map((a: any) => ({ ...a, isAlbum: true, type: "album", artist: a.artist || album.artist }));
  const relatedArtistCards = (relatedArtists || []).map((rel: any) => ({
    ...rel,
    isArtist: true,
    type: "artist",
    title: rel.name,
    coverUrl: rel.imageUrl || rel.coverUrl,
  }));
  const hasLowerShelves = otherAlbums.length > 0 || relatedArtistCards.length > 0;
  if (shelf.selected !== null) {
    const more = shelf.selected === "more-by-artist";
    const related = shelf.selected === "you-might-also-like";
    return <ShelfPage title={more ? `More by ${album.artist?.name || "this artist"}` : related ? "You Might Also Like" : "Collection"} items={more ? otherAlbums : related ? relatedArtists : []} kind={more ? "album" : "artist"} loading={more ? artistShelfLoading : relatedShelfLoading} parentHref={shelf.parentHref}/>;
  }


  return (
    <div className="release-page">
      <SEO
        title={`${formatDisplayTitle(album.title)} by ${album.artist?.name || "Artist"} – Zenify`}
        description={albumDescription}
        path={album.id ? `/album/${encodeURIComponent(String(album.id))}` : "/album"}
        image={coverUrl || undefined}
        type="music.album"
        jsonLd={{
          "@context": "https://schema.org",
          "@type": "MusicAlbum",
          name: formatDisplayTitle(album.title),
          url: album.id ? `https://listenzenify.vercel.app/album/${encodeURIComponent(String(album.id))}` : undefined,
          byArtist: album.artist?.name ? { "@type": "MusicGroup", name: album.artist.name } : undefined,
          numTracks: Array.isArray(album.tracks) ? album.tracks.length : undefined,
          datePublished: rawDate || undefined,
        }}
      />

      <ReleaseDetail key={id} item={album} title={formatDisplayTitle(album.title)} cover={coverUrl}
        artists={<ArtistLinks album={album} showRoles={false} linkClassName="hover:underline"/>}
        meta={[album.genre || album.language,releaseYear].filter(Boolean).join(" \u00b7 ")}
        description={album.description || album.overview} playing={!!isAlbumCurrentlyPlaying}
        active={t=>isTrackMatch(currentTrack,t)} liked={isAlbumLiked} likedIds={likedTrackIds}
        shuffled={!!isAlbumActive && isShuffled} shuffle={handleShufflePlay} play={handlePlayAlbum}
        playSong={handlePlayTrack} favourite={toggleAlbumLike}>
        {formattedReleaseDate && <p>{formattedReleaseDate}</p>}
        <p>{trackCount} {trackCount===1?"song":"songs"}, {totalDurationStr}</p>
        {(album.copyright || album.copyrightLabel) && <p>{album.copyright || album.copyrightLabel}</p>}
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
              {otherAlbums.length > 0 && (
                <ContentRow
                  title={`More by ${album.artist?.name || "this artist"}`}
                  items={otherAlbums.slice(0, 15)}
                  seeAllHref={shelf.href("more-by-artist")}
                />
              )}

              {relatedArtistCards.length > 0 && (
                <ContentRow
                  title="You Might Also Like"
                  items={relatedArtistCards.slice(0, 15)}
                  seeAllHref={shelf.href("you-might-also-like")}
                />
              )}
            </div>
          </div>
        </div>
      )}

    </div>
  );
}
