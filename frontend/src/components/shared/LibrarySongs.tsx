"use client";

import React from "react";
import { ArtistLinks } from "./ArtistLinks";
import { Play, Pause, Shuffle, Trash2 } from "lucide-react";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { UniversalMediaCover } from "@/components/shared/UniversalMediaCover";
import { usePlayerStore } from "@/store/player";
import { formatDuration, formatDisplayTitle, cn } from "@/lib/utils";

interface PlaylistMeta {
  artwork?: React.ReactNode;
  subtitle?: string;
  playing?: boolean;
  play?: () => void;
  shuffle?: () => void;
  playSong?: (track: any) => void;
  likedIds?: string[];
  remove?: (id: string) => void;
  menu?: React.ReactNode;
}

export function LibrarySongs({
  title,
  tracks = [],
  likedIds = [],
  playlist,
}: {
  title?: string;
  favourite?: boolean;
  tracks: any[];
  likedIds?: string[];
  playlist?: PlaylistMeta;
}) {
  const currentTrack = usePlayerStore(s => s.currentTrack);
  const isPlaying = usePlayerStore(s => s.isPlaying);
  const setTrack = usePlayerStore(s => s.setTrack);
  const togglePlay = usePlayerStore(s => s.togglePlay);
  const effectiveLiked = playlist?.likedIds || likedIds;

  const isMatch = (a: any, b: any) => !!(a?.id && b?.id && String(a.id) === String(b.id));

  const handleRowClick = (t: any) => {
    if (playlist?.playSong) {
      playlist.playSong(t);
    } else if (isMatch(currentTrack, t)) {
      togglePlay();
    } else {
      setTrack(t, tracks);
    }
  };

  return (
    <div className="lib-songs-wrap">
      {playlist && (
        <header className="lib-playlist-hero">
          {playlist.artwork}
          <div className="lib-playlist-meta">
            {title && <h1 className="music-page-title text-[#ededed]">{title}</h1>}
            {playlist.subtitle && <p className="text-sm text-[#a7a7a7] mt-1">{playlist.subtitle}</p>}
            <div className="flex items-center gap-3 mt-5">
              {playlist.shuffle && (
                <button
                  type="button"
                  onClick={playlist.shuffle}
                  aria-label="Shuffle"
                  className="flex h-9 w-9 cursor-pointer items-center justify-center rounded-full bg-white/[0.12] text-white hover:bg-white/[0.2]"
                >
                  <Shuffle size={15} />
                </button>
              )}
              {playlist.play && (
                <button
                  type="button"
                  onClick={playlist.play}
                  className="flex h-9 cursor-pointer items-center justify-center gap-2 rounded-full bg-white px-6 text-[14px] font-semibold text-black hover:bg-white/90"
                >
                  {playlist.playing ? <Pause size={14} fill="currentColor" /> : <Play size={14} fill="currentColor" />}
                  <span>{playlist.playing ? "Pause" : "Play"}</span>
                </button>
              )}
              {playlist.menu}
            </div>
          </div>
        </header>
      )}

      <div className="divide-y divide-white/[0.10] border-y border-white/[0.10]">
        {tracks.map((t, i) => {
          const active = isMatch(currentTrack, t);
          return (
            <div
              key={`${t.id || i}-${i}`}
              onClick={() => handleRowClick(t)}
              className={cn(
                "flex min-h-[56px] cursor-pointer items-center justify-between gap-3 px-2 py-2 transition-colors hover:bg-white/[0.05] sm:px-3",
                active && "bg-white/[0.08]"
              )}
            >
              <div className="flex min-w-0 flex-1 items-center gap-3">
                <div className="h-10 w-10 shrink-0 overflow-hidden rounded-[6px] border border-white/[0.12]">
                  <UniversalMediaCover track={t} />
                </div>
                <div className="min-w-0 flex-1">
                  <p className={cn("truncate text-[14px] font-medium", active ? "text-white font-semibold" : "text-[#dedede]")}>
                    {formatDisplayTitle(t.title || t.name || "Untitled")}
                  </p>
                  <p className="truncate text-[12px] text-[#a7a7a7]">
                    <ArtistLinks track={t} showRoles={false} maxArtists={3} linkClassName="text-inherit" />
                  </p>
                </div>
              </div>
              <div className="flex shrink-0 items-center gap-2" onClick={(e) => e.stopPropagation()}>
                <span className="text-[13px] tabular-nums text-[#a7a7a7]">{formatDuration(t.duration)}</span>
                {playlist?.remove && t.id && (
                  <button
                    type="button"
                    onClick={() => playlist.remove?.(t.id)}
                    aria-label="Remove from playlist"
                    className="flex h-7 w-7 cursor-pointer items-center justify-center text-white/50 hover:text-red-400"
                  >
                    <Trash2 size={14} />
                  </button>
                )}
                <TrackActionsDropdown
                  track={t}
                  context="row"
                  glass
                  triggerClassName="h-7 w-7 border-0 bg-transparent hover:bg-transparent text-white/60 hover:text-white"
                />
              </div>
            </div>
          );
        })}
        {tracks.length === 0 && (
          <div className="py-16 text-center text-sm text-[#a7a7a7]">No songs here yet.</div>
        )}
      </div>
    </div>
  );
}
