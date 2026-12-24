"use client";

import React, { useEffect, useState } from "react";
import { useParams } from "next/navigation";
import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { ZenLoading } from "@/components/ui/ZenLoading";
import { ArtistPageSkeleton } from "@/components/shared/PageSkeletons";
import { Disc3, X } from "lucide-react";
import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { getMediaUrl, formatDisplayTitle, getArtistProfileImage, isUrlHostname } from "@/lib/utils";
import { applyArtworkTheme, resetArtworkTheme, extractArtworkAverageColor } from "@/lib/theme";
import { motion, AnimatePresence } from "framer-motion";
import { SEO } from "@/components/shared/SEO";
import { useArtistLike } from "@/hooks/useArtistLike";
import { ArtistHero } from "./components/ArtistHero";
import { ArtistOverview, ArtistShelf } from "./components/ArtistEditorial";
import { artistSections, artistTracks, latestRelease } from "./artistLayout";
import "@/app/home-layout.css"; // Shared artwork-card and sidebar styles from the previous Home patch.
import "./artist-layout.css";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation } from "@/lib/shelfNavigation";
import { releaseHref, yearOf } from "./artistLayout";

export default function ArtistPage() {
  const params = useParams();
  const shelf = useShelfNavigation();
  const id = params?.id as string;
  const setTrack = usePlayerStore(s => s.setTrack);
  const currentTrack = usePlayerStore(s => s.currentTrack);
  const isPlaying = usePlayerStore(s => s.isPlaying);
  const togglePlay = usePlayerStore(s => s.togglePlay);
  const { setPlayerMinimized } = useUIStore();
  const [isBioOpen, setIsBioOpen] = useState(false);
  const [tint, setTint] = useState<[number, number, number] | null>(null);
  useEffect(() => { setIsBioOpen(false); }, [id]);

  const { data: artist, isLoading, refetch } = useQuery({
    queryKey: ['artist', id],
    queryFn: async () => {
      const res = await api.get(`/artists/${encodeURIComponent(id)}`);
      return res.data;
    },
    enabled: !!id,
    staleTime: 2 * 60 * 1000,
  });

  const { isLiked: isArtistLiked, toggleLike: toggleArtistLike } = useArtistLike(artist?.id || id, artist);

  const avatarUrl = artist ? getArtistProfileImage(artist) : undefined;
  const portrait = getMediaUrl(avatarUrl) || "/logo.png";
  useEffect(() => {
    let active = true;
    setTint(null);
    if (shelf.selected === null && portrait !== "/logo.png" && !isUrlHostname(portrait, "ui-avatars.com")) {
      void extractArtworkAverageColor(portrait).then(rgb => {
        if (!active || !rgb) return;
        setTint(rgb);
        applyArtworkTheme(...rgb);
      }).catch(() => {});
    }
    return () => { active = false; resetArtworkTheme(); };
  }, [id, portrait, shelf.selected]);

  if (isLoading) {
    return <ArtistPageSkeleton />;
  }

  if (!artist?.name) {
    return (
      <div className="flex flex-col items-center justify-center min-h-[60vh] gap-4 opacity-40 bg-transparent text-white">
        <Disc3 size={64} strokeWidth={1} />
        <p className="text-base font-bold tracking-tight">Artist unavailable</p>
        <button className="rounded-full bg-white/15 px-5 py-2" onClick={()=>void refetch()}>Try again</button>
      </div>
    );
  }

  const tracks = artistTracks(artist);
  const sections = artistSections(artist);
  const latest = latestRelease(artist);
  if (shelf.selected !== null) {
    if (shelf.selected === "top-songs") return <ShelfPage title="Top Songs" items={tracks} parentHref={shelf.parentHref}/>;
    const selected = sections.find(section => `artist:${section.title}` === shelf.selected);
    const items = (selected?.items || []).map(item => ({ ...item, href: selected?.kind === "video" ? undefined : releaseHref(item, selected?.kind), subtitle: selected?.kind === "essential" ? item.description || item.editorialNotes?.short || yearOf(item) : selected?.kind === "album" ? yearOf(item) : item.subtitle }));
    return <ShelfPage title={selected?.title || "Collection"} kind={selected?.kind} items={items} parentHref={shelf.parentHref}/>;
  }
  const isArtistActive = tracks.some(t => t.id === currentTrack?.id);
  const handlePlayTrack = (track: any) => {
    if (currentTrack?.id === track.id) { togglePlay(); return; }
    const normalize = (t: any) => ({ ...t, artwork: t.artwork || t.coverUrl || t.image, streamUrl: t.streamUrl || t.audioUrl });
    setTrack(normalize(track), tracks.map(normalize));
    setPlayerMinimized(false);
  };
  const handlePlayTopTracks = () => {
    if (!tracks.length) return;
    if (isArtistActive) togglePlay();
    else handlePlayTrack(tracks[0]);
  };
  const displayName = formatDisplayTitle(artist.name);
  const style = { "--artist-rgb": tint?.join(", ") || "85, 85, 85" } as React.CSSProperties;

  return (
    <div className="zen-artist" style={style}>
      <SEO
        title={`${displayName} – Songs, Albums & Lyrics on Zenify`}
        description={artist.bio || `Listen to songs and albums by ${displayName} with synchronized lyrics and Studio FX on Zenify.`}
        path={artist.id ? `/artist/${encodeURIComponent(String(artist.id))}` : "/artist"}
        image={portrait !== "/logo.png" ? portrait : undefined}
        type="profile"
        jsonLd={{
          "@context": "https://schema.org",
          "@type": "MusicGroup",
          name: displayName,
          url: artist.id ? `https://listenzenify.vercel.app/artist/${encodeURIComponent(String(artist.id))}` : undefined,
          description: artist.bio || undefined,
        }}
      />

      <ArtistHero key={id} artist={artist} name={displayName} portrait={portrait}
        playing={!!(isPlaying && isArtistActive)} canPlay={tracks.length > 0}
        liked={isArtistLiked} onPlay={handlePlayTopTracks} onInfo={() => setIsBioOpen(true)}
        onFavourite={toggleArtistLike} />
      <div className="zen-artist-content">
        {!tracks.length && !latest && !sections.length &&
          <p className="text-center text-white/70">No releases available yet.</p>}
        <ArtistOverview key={id} artist={artist} tracks={tracks} latest={latest}
          currentTrackId={currentTrack?.id} playing={isPlaying} onPlay={handlePlayTrack} />
        {sections.map(section => <ArtistShelf key={section.title} {...section} />)}
      </div>

      {/* ── 3. ARTIST BIOGRAPHY MODAL ── */}
      <AnimatePresence>
        {isBioOpen && (
          <div className="fixed inset-0 z-[300] flex items-center justify-center p-4 bg-black/70 backdrop-blur-md">
            <motion.div
              initial={{ opacity: 0, scale: 0.95, y: 15 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.95, y: 15 }}
              transition={{ duration: 0.25, ease: [0.16, 1, 0.3, 1] }}
              className="relative w-full max-w-lg bg-[#18181b]/95 backdrop-blur-2xl border border-white/10 rounded-2xl p-6 sm:p-8 shadow-2xl text-left"
            >
              <button
                onClick={() => setIsBioOpen(false)}
                className="absolute top-4 right-4 w-8 h-8 rounded-full bg-white/10 hover:bg-white/20 text-white/80 hover:text-white flex items-center justify-center transition cursor-pointer"
                title="Close"
              >
                <X size={16} />
              </button>
              <h3 className="text-xl font-bold text-white mb-4 pr-8">About {displayName}</h3>
              <div className="text-sm text-zinc-300 leading-relaxed max-h-[60vh] overflow-y-auto pr-2 scrollbar-thin">
                {artist.bio ? (
                  <p className="whitespace-pre-line">{artist.bio}</p>
                ) : (
                  <p className="text-zinc-400">
                    Listen to {displayName}'s top releases, singles, albums, and curated playlists on Zenify.
                  </p>
                )}
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>
    </div>
  );
}