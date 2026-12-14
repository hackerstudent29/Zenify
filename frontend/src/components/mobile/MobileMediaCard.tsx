"use client";

import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import React from "react";
import { Play, Pause, ShoppingCart, Plus, Download } from "lucide-react";
import { Equalizer } from "@/components/ui/Equalizer";
import { SwiftUIHeart } from "@/components/ui/SwiftUIIcons";
import { useArtistLike } from "@/hooks/useArtistLike";
import { useAlbumLike } from "@/hooks/useAlbumLike";
import { cn, getMediaUrl, getTrackCover, formatDisplayTitle } from "@/lib/utils";
import { UniversalMediaCover } from "../shared/UniversalMediaCover";
import { ZenLoading } from "@/components/ui/ZenLoading";
import { Track, usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { motion, AnimatePresence } from "framer-motion";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import api from "@/lib/api";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import {
 DropdownMenu,
 DropdownMenuContent,
 DropdownMenuItem,
 DropdownMenuTrigger,
 DropdownMenuSub,
 DropdownMenuSubTrigger,
 DropdownMenuSubContent,
 DropdownMenuPortal,
 DropdownMenuSeparator,
} from "@/components/ui/dropdown-menu";

import { MarqueeText } from "../shared/MarqueeText";
import { ArtistLinks } from "../shared/ArtistLinks";

interface MediaCardProps {
 track: Track;
 className?: string;
 index?: number;
 contextTracks?: Track[];
}

export function MobileMediaCard({ track, className, index = 0, contextTracks }: MediaCardProps) {
 const pathname = usePathname();
 const router = useRouter();
 const currentTrack = usePlayerStore(state => state.currentTrack);
 const isPlaying = usePlayerStore(state => state.isPlaying);
 const setTrack = usePlayerStore(state => state.setTrack);
 const togglePlay = usePlayerStore(state => state.togglePlay);

 const [isArtHovered, setIsArtHovered] = React.useState(false);
 const [isOverflowing, setIsOverflowing] = React.useState(false);
 const [scrollDistance, setScrollDistance] = React.useState(0);
 const titleContainerRef = React.useRef<HTMLDivElement>(null);
 const titleTextRef = React.useRef<HTMLSpanElement>(null);

 const checkOverflow = React.useCallback(() => {
   if (titleContainerRef.current && titleTextRef.current) {
     const containerWidth = titleContainerRef.current.clientWidth;
     const textWidth = titleTextRef.current.scrollWidth;
     const overflow = textWidth > containerWidth;
     setIsOverflowing(overflow);
     if (overflow) {
       setScrollDistance(textWidth - containerWidth + 8);
     } else {
       setScrollDistance(0);
     }
   }
 }, []);

 React.useEffect(() => {
   checkOverflow();
   if (typeof ResizeObserver !== "undefined" && titleContainerRef.current) {
     const observer = new ResizeObserver(() => checkOverflow());
     observer.observe(titleContainerRef.current);
     return () => observer.disconnect();
   }
 }, [track.title, (track as any).name, checkOverflow]);

 const isPlayerMinimized = useUIStore(state => state.isPlayerMinimized);
 const openDownloadModal = useUIStore(state => state.openDownloadModal);
 const setFullScreenPlayerOpen = useUIStore(state => state.setFullScreenPlayerOpen);
 const setPlayerMinimized = useUIStore(state => state.setPlayerMinimized);
 const queryClient = useQueryClient();
 const isArtist = (track as any).isArtist;
 const isAlbum = (track as any).isAlbum;
 const isPlaylist = (track as any).isPlaylist || (track as any).type === 'playlist';
 const isLink = isArtist || isAlbum || isPlaylist || (track as any).isMood;
 const targetHref = (track as any).href || (
   isArtist ? `/artist/${track.id}` :
   isPlaylist ? `/playlist/${track.id}` :
   isAlbum ? `/album/${track.id}` :
   `/track/${track.id}`
 );
 const isCurrent = !isLink && currentTrack?.id === track.id;
 const isActuallyPlaying = isCurrent && isPlaying;

 const [toast, setToast] = React.useState<{ msg: string; type: 'success' | 'error' } | null>(null);

 const showToast = (msg: string, type: 'success' | 'error' = 'success') => {
 setToast({ msg, type });
 setTimeout(() => setToast(null), 2500);
 };

 const { data: likedTrackIds } = useQuery({
 queryKey: ['liked-track-ids'],
 queryFn: async () => {
  const res = await api.get('/tracks/liked');
  const arr = Array.isArray(res.data) ? res.data : (res.data?.items || []);
  return likedTrackIdsFor(arr);
 },
 staleTime: 1000 * 60 * 5,
 enabled: !isLink
 });

  const { isLiked: isArtistLiked, toggleLike: toggleArtistLike } = useArtistLike(
    isArtist ? track.id : undefined,
    isArtist ? track : undefined
  );

  const { isLiked: isAlbumLiked, toggleLike: toggleAlbumLike } = useAlbumLike(
    isAlbum ? track.id : undefined,
    isAlbum ? track : undefined
  );

  const isLiked = isArtist
    ? isArtistLiked
    : isAlbum
    ? isAlbumLiked
    : (!isLink && likedTrackIds?.includes(track.id));

  const toggleLikeMutation = useMutation({
    mutationFn: async () => {
      await api.post(`tracks/${encodeURIComponent(String(track.id))}/like`, track);
    },
    onMutate: async () => {
      await queryClient.cancelQueries({ queryKey: ['liked-track-ids'] });
      const previousLikedIds = queryClient.getQueryData<string[]>(['liked-track-ids']);
      const newLikedIds = previousLikedIds ? (
        previousLikedIds.includes(track.id)
          ? previousLikedIds.filter(id => id !== track.id)
          : [...previousLikedIds, track.id]
      ) : [track.id];
      queryClient.setQueryData(['liked-track-ids'], newLikedIds);
      return { previousLikedIds };
    },
    onError: (err, newTodo, context) => {
      if (context?.previousLikedIds) {
        queryClient.setQueryData(['liked-track-ids'], context.previousLikedIds);
      }
    },
    onSettled: () => {
      queryClient.invalidateQueries({ queryKey: ['liked-track-ids'] });
      queryClient.invalidateQueries({ queryKey: ['liked-tracks'] });
      queryClient.invalidateQueries({ queryKey: ['library-overview'] });
    }
  });

 const { data: playlists } = useQuery({
 queryKey: ['my-playlists'],
 queryFn: async () => {
 try {
 const res = await api.get('/playlists/my');
 return res.data as { id: string, name: string }[];
 } catch (e) { return []; }
 },
 enabled: !isLink,
 staleTime: 5 * 60 * 1000
 });

 const addToPlaylistMutation = useMutation({
 mutationFn: async (playlistId: string) => {
 await api.post(`/playlists/${playlistId}/tracks`, { trackId: track.id });
 },
 onSuccess: () => {
 queryClient.invalidateQueries({ queryKey: ['my-playlists'] });
 showToast("Added to playlist!", "success");
 },
 onError: (err: any) => {
 showToast(err.response?.data?.message || "Failed to add to playlist", "error");
 }
 });

 return (
 <>
 <div
 className={cn(
 "group relative flex flex-col gap-3 rounded-lg transition-all duration-300 hover:bg-white/5 cursor-pointer font-sans",
 className
 )}
 onClick={() => {
 if (isLink) {
   if (isAlbum || isPlaylist) {
     const cover = getTrackCover(track);
     if (cover) {
       useUIStore.getState().setPageCoverUrl(cover);
     }
   }
 router.push(targetHref);
 return;
 }
 if (isCurrent) {
 setFullScreenPlayerOpen(true);
 } else {
 setTrack(track, contextTracks);
 setPlayerMinimized(false);
 }
 }}
 >
 {/* Mobile Artwork Container */}
 <motion.div
 onMouseEnter={() => {
   setIsArtHovered(true);
   checkOverflow();
 }}
 onMouseLeave={() => {
   setIsArtHovered(false);
 }}
 transition={{ duration: 0.6, ease: [0.16, 1, 0.3, 1] }}
 className={cn(
 "group/art relative aspect-square w-full overflow-hidden bg-zinc-900 shadow-2xl transition-all active:scale-95 duration-500",
 isArtist ? "rounded-full" : "rounded-lg"
 )}
 >
 <UniversalMediaCover
 track={track}
 className={cn(
 "w-full h-full object-cover transition-transform duration-700",
 isArtist ? "rounded-full" : "group- rounded-lg"
 )}
 />
 
 <div className={cn(
 "absolute inset-0 bg-gradient-to-t from-black/60 via-transparent to-transparent opacity-0 group-hover:opacity-100 transition-opacity duration-500",
 isArtist ? "rounded-full" : "rounded-lg"
 )} />

 <AnimatePresence>
 {isActuallyPlaying && (
 <motion.div
 initial={{ opacity: 0, scale: 0.8 }}
 animate={{ opacity: 1, scale: 1 }}
 exit={{ opacity: 0, scale: 0.8 }}
 className="absolute bottom-3 left-3 flex items-center justify-center pointer-events-none z-20 bg-black/40 backdrop-blur-md p-2 rounded-xl border border-white/10"
 >
 <Equalizer playing size="xs" />
 </motion.div>
 )}
 </AnimatePresence>

 {!isPlaylist && (
   <button
     type="button"
     onClick={(e) => {
       e.stopPropagation();
       if (isArtist) {
         toggleArtistLike(e);
       } else if (isAlbum) {
         toggleAlbumLike(e);
       } else {
         toggleLikeMutation.mutate();
       }
     }}
     aria-label={isLiked ? "Unlike" : "Like"}
     className={cn(
       "absolute z-20 flex h-7 w-7 items-center justify-center rounded-full bg-black/50 backdrop-blur-md border border-white/10 text-white active:scale-90 transition-transform cursor-pointer",
       isArtist ? "top-2 right-2" : "top-2 right-2"
     )}
   >
     <SwiftUIHeart
       size={14}
       filled={!!isLiked}
       className={cn(isLiked ? "text-brand" : "text-white/80")}
     />
   </button>
 )}
 </motion.div>

 <div className="flex flex-col min-w-0 px-1 mt-1">
  <div
  ref={titleContainerRef}
  className={cn(
  "w-full overflow-hidden whitespace-nowrap block relative", 
  "text-[13px] font-normal transition-colors leading-snug mb-0.5 hover:text-rose-500 cursor-pointer", 
  isCurrent ? "text-rose-500" : "text-white/90"
  )}
  onClick={(e) => e.stopPropagation()}
  >
  <span
  ref={titleTextRef}
  onClick={(e) => {
  e.stopPropagation();
  router.push(targetHref);
  }}
  className={cn(
    "inline-block whitespace-nowrap",
    isOverflowing && isArtHovered ? "animate-marquee-scroll" : "truncate w-full block"
  )}
  style={{
    transform: isOverflowing && isArtHovered ? undefined : 'none',
    ['--scroll-distance' as any]: `-${scrollDistance}px`
  }}
  >
  {formatDisplayTitle((track as any).name || (track as any).artistName || track.title || (track as any).artist?.name || (isArtist ? "Artist" : ""))}
  </span>
  </div>
  
  <div className={cn("text-[11px] font-medium tracking-tight font-sans truncate w-full block", isCurrent ? "text-zinc-400" : isArtist ? "text-brand" : "text-white/40")} onClick={(e) => e.stopPropagation()}>
  {isArtist ? 'Artist' : isPlaylist ? ((track as any).description || (track as any).subtitle || 'Curated Playlist') : isAlbum ? ((track as any).subtitle || ((track as any).year ? `${(track as any).year} · ${(track as any).isSingle ? "Single" : "Album"}` : ((track as any).artist?.name || (track as any).artistName || 'Album'))) : (
    <ArtistLinks track={track} maxArtists={2} linkClassName="text-white/40 hover:text-white hover:underline" />
  )}
  </div>
 </div>
 </div>

 {/* Inline Toast Notification */}
 <AnimatePresence>
 {toast && (
 <motion.div
 initial={{ opacity: 0, x: 20 }}
 animate={{ opacity: 1, x: 0 }}
 exit={{ opacity: 0, x: 20 }}
 className={`fixed bottom-8 right-8 flex items-center gap-3 px-6 py-4 rounded-2xl border backdrop-blur-2xl shadow-xl z-[9999] ${toast.type === 'error' ? 'bg-red-500/10 border-red-500/20 text-red-400' : 'bg-emerald-500/10 border-emerald-500/20 text-emerald-400'}`}
 >
 <span className="text-[12px] font-medium">{toast.msg}</span>
 </motion.div>
 )}
 </AnimatePresence>
 </>
 );
}
