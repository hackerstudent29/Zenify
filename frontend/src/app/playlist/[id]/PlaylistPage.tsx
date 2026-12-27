"use client";
import { SEO } from "@/components/shared/SEO";


import React from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import api from "@/lib/api";
import { usePlayerStore } from "@/store/player";
import { Play, Trash2, Plus, Share2, Edit2, ListPlus } from "lucide-react";
import { useParams, useRouter } from "next/navigation";
import { useAuthStore } from "@/store/authStore";
import { useUIStore } from "@/store/ui";
import { LibrarySongs } from "@/components/shared/LibrarySongs";
import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import "@/components/shared/library.css";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";
import { UniversalMediaCover } from "@/components/shared/UniversalMediaCover";
import { EditPlaylistCoverModal } from "@/components/shared/EditPlaylistCoverModal";
import { AddSongsToPlaylistModal } from "@/components/shared/AddSongsToPlaylistModal";
import { applyArtworkTheme, resetArtworkTheme, extractArtworkAverageColor } from "@/lib/theme";
import { getTrackCover } from "@/lib/utils";
import "@/components/shared/release-detail.css";


interface Playlist {
 id: string;
 name: string;
 description?: string;
 coverUrl?: string;
 isPublic: boolean;
 tracks: any[];
 user?: { id: string, email: string, name?: string, username?: string, avatarUrl?: string };
}

export default function PlaylistDetailPage() {
 const params = useParams();
 const router = useRouter();
 const queryClient = useQueryClient();
 const setQueue = usePlayerStore(s => s.setQueue);
 const setTrack = usePlayerStore(s => s.setTrack);
 const isShuffled = usePlayerStore(s => s.isShuffled);
 const toggleShuffle = usePlayerStore(s => s.toggleShuffle);
 const currentTrack = usePlayerStore(s => s.currentTrack);
 const isPlaying = usePlayerStore(s => s.isPlaying);
 const togglePlay = usePlayerStore(s => s.togglePlay);
 const { user, isAuthenticated } = useAuthStore();

  const [isAddSongsModalOpen, setIsAddSongsModalOpen] = React.useState(false);
  const [toast, setToast] = React.useState<{ msg: string; type: 'success' | 'error' } | null>(null);
  const showToast = (msg: string, type: 'success' | 'error' = 'success') => {
    setToast({ msg, type });
    useUIStore.getState().showToast(msg, type);
    setTimeout(() => setToast(null), 2500);
  };

  const playlistId = params?.id ? (Array.isArray(params.id) ? params.id[0] : params.id) : '';

 

 const { data: playlist, isLoading, error } = useQuery({
 queryKey: ['playlist', playlistId],
 queryFn: async () => {
 const res = await api.get(`/playlists/${playlistId}`);
 return res.data as Playlist;
 },
 enabled: !!playlistId && isAuthenticated
 });

 const isPlaylistActive = playlist?.tracks?.some((t: any) => (t.track || t).id === currentTrack?.id);
  const isPlaylistCurrentlyPlaying = isPlaylistActive && isPlaying;

 const playlistCover = playlist?.coverUrl
   ? getTrackCover(playlist, "album")
   : playlist?.tracks?.[0]
     ? getTrackCover(playlist.tracks[0].track || playlist.tracks[0])
     : "";
 const [playlistRgb, setPlaylistRgb] = React.useState<[number, number, number] | null>(null);
 React.useEffect(() => {
   if (!playlistCover || playlistCover === "/logo.png") return;
   let cancelled = false;
   void extractArtworkAverageColor(playlistCover).then((rgb) => {
     if (cancelled || !rgb) return;
     setPlaylistRgb(rgb);
     applyArtworkTheme(rgb[0], rgb[1], rgb[2]);
   });
   return () => { cancelled = true; };
 }, [playlistCover]);
 React.useEffect(() => () => resetArtworkTheme(), []);

 const deletePlaylistMutation = useMutation({
 mutationFn: async () => {
 await api.delete(`/playlists/${playlistId}`);
 },
 onSuccess: () => {
 queryClient.invalidateQueries({ queryKey: ['my-playlists'] });
 showToast("Playlist deleted", "success");
 router.push('/playlists');
 }
 });

 const removeTrackMutation = useMutation({
 mutationFn: async (trackId: string) => {
 await api.delete(`/playlists/${playlistId}/tracks/${trackId}`);
 },
 onSuccess: () => {
 queryClient.invalidateQueries({ queryKey: ['playlist', playlistId] });
 showToast("Removed from playlist", "success");
 }
 });

 const updatePlaylistMutation = useMutation({
 mutationFn: async (data: { coverUrl?: string; name?: string }) => {
 await api.put(`/playlists/${playlistId}`, data);
 },
 onSuccess: () => {
 queryClient.invalidateQueries({ queryKey: ['playlist', playlistId] });
 queryClient.invalidateQueries({ queryKey: ['my-playlists'] });
 }
 });

 const [isEditCoverModalOpen, setIsEditCoverModalOpen] = React.useState(false);

 const handlePlayPlaylist = () => {
 if (!playlist || !playlist.tracks || playlist.tracks.length === 0) return;
 const tracks = (playlist.tracks || []).map((t: any) => t.track || t);
 if (isPlaylistActive) { togglePlay(); return; }
 useUIStore.getState().setPlayerMinimized(false);
 setQueue(tracks);
 setTrack(tracks[0], tracks);
 };

 const handleShufflePlay = () => {
 if (!playlist || !playlist.tracks || playlist.tracks.length === 0) return;
 
 if (isPlaylistActive) {
 toggleShuffle();
 return;
 }
 
 const tracks = (playlist.tracks || []).map((t: any) => t.track || t);
 useUIStore.getState().setPlayerMinimized(false);
 
 if (!isShuffled) {
 toggleShuffle();
 }
 
 const randomTrack = tracks[Math.floor(Math.random() * tracks.length)];
 setTrack(randomTrack, tracks);
 };

  const isTrackMatch = (t1: any, t2: any) => {
    if (!t1 || !t2) return false;
    return t1.id === t2.id;
  };

  const handlePlayTrack = (track: any) => {
    if (window.getSelection()?.toString()) return;
    if (!playlist) return;
    const tracks = (playlist.tracks || []).map((t: any) => t.track || t);
    useUIStore.getState().setPlayerMinimized(false);
    if (isTrackMatch(currentTrack, track)) {
      togglePlay();
    } else {
      setQueue(tracks);
      setTrack(track, tracks);
    }
  };

 const isOwner = !!user && user.id === playlist?.user?.id;
 const {data:likedIds=[]} = useQuery({
   queryKey:["liked-track-ids"], enabled:!!user,
   queryFn:async()=>likedTrackIdsFor((await api.get("tracks/liked")).data),
 });

 if (isLoading) return <div className="p-8 text-white">Loading playlist...</div>;
 if (error || !playlist) return <div className="p-8 text-white">Playlist not found</div>;

 return (
 <div
   className="release-page lib-page relative"
   style={playlistRgb ? ({ "--album-rgb": playlistRgb.join(", ") } as React.CSSProperties) : undefined}
 >
  <SEO
    title={playlist?.name ? `${playlist.name} – Playlist on Zenify` : "Playlist"}
    description={
      playlist?.description?.trim() ||
      `Listen to ${playlist?.name || "this playlist"}${playlist?.user?.name ? ` curated by ${playlist.user.name}` : ""} on Zenify with synchronized lyrics and studio FX.`
    }
    path={playlistId ? `/playlist/${encodeURIComponent(playlistId)}` : "/playlist"}
    image={playlist?.coverUrl || undefined}
    type="music.playlist"
    noindex={playlist ? !playlist.isPublic : true}
    jsonLd={
      playlist?.isPublic
        ? {
            "@context": "https://schema.org",
            "@type": "MusicPlaylist",
            name: playlist.name,
            url: `https://listenzenify.vercel.app/playlist/${encodeURIComponent(playlistId || "")}`,
            numTracks: Array.isArray(playlist.tracks) ? playlist.tracks.length : undefined,
            creator: playlist.user?.name ? { "@type": "Person", name: playlist.user.name } : undefined,
          }
        : null
    }
  />
 <LibrarySongs title={playlist.name} favourite tracks={(playlist.tracks || []).map((item:any)=>item.track || item)}
   playlist={{
     artwork:<div className="lib-playlist-art"><UniversalMediaCover track={{ ...playlist, isPlaylist: true }}/></div>,
     subtitle:playlist.description || playlist.user?.name,
     playing:!!isPlaylistCurrentlyPlaying, play:handlePlayPlaylist, shuffle:handleShufflePlay,
     playSong:handlePlayTrack, likedIds,
     remove:isOwner ? id=>removeTrackMutation.mutate(id) : undefined,
     menu:<TrackActionsDropdown track={playlist} context="playlist" triggerClassName="border-0 bg-transparent shadow-none h-10 w-10" glass items={[
              ...(isOwner
                ? [
                    {
                      id: "add-songs",
                      label: "Add Songs to Playlist",
                      icon: <Plus size={14} className="text-brand" />,
                      onClick: () => setIsAddSongsModalOpen(true),
                    },
                    {
                      id: "edit-cover",
                      label: "Edit Cover Art",
                      icon: <Edit2 size={14} />,
                      onClick: () => setIsEditCoverModalOpen(true),
                    },
                    { id: "sep-owner", isSeparator: true },
                  ]
                : []),
              {
                id: "queue",
                label: "Play Last",
                icon: <ListPlus size={14} className="text-brand" />,
                onClick: () => {
                  if (!playlist || !playlist.tracks || playlist.tracks.length === 0) {
                    showToast("This playlist has no tracks yet", "error");
                    return;
                  }
                  const tracks = (playlist.tracks || []).map((t: any) => t.track || t);
                  usePlayerStore.getState().addToUserQueue(tracks, { contextName: playlist.name });
                },
              },
              {
                id: "share",
                label: "Copy Link",
                icon: <Share2 size={14} />,
                onClick: () => {
                  if (typeof window !== "undefined") {
                    navigator.clipboard.writeText(window.location.href);
                    showToast("Playlist link copied to clipboard!", "success");
                  }
                },
              },
              ...(isOwner
                ? [
                    { id: "sep-delete", isSeparator: true },
                    {
                      id: "delete",
                      label: "Delete Playlist",
                      icon: <Trash2 size={14} className="text-red-400" />,
                      className: "text-red-400 focus:text-red-400",
                      onClick: () => {
                        useUIStore.getState().openConfirmModal({
                          title: "Delete Playlist?",
                          message: `This will permanently remove "${playlist.name}" from your library.`,
                          confirmText: "Erase Playlist",
                          type: "danger",
                          onConfirm: () => deletePlaylistMutation.mutate(),
                        });
                      },
                    },
                  ]
                : []),
            ]}
 />,
   }}
 />
 {isOwner && <button className="lib-add-songs" onClick={()=>setIsAddSongsModalOpen(true)}>Add Songs</button>}
 {/* Inline Toast Notification */}
 {toast && (
 <div 
 className={`fixed bottom-8 right-8 flex items-center gap-3 px-6 py-4 rounded-2xl border backdrop-blur-2xl shadow-2xl z-[9999] ${toast.type === 'error' ? 'bg-red-500/10 border-red-500/20 text-red-400' : 'bg-emerald-500/10 border-emerald-500/20 text-emerald-400'}`}
 >
 <span className="text-[14px] font-bold text-white">{toast.msg}</span>
 </div>
 )}

 <EditPlaylistCoverModal 
 isOpen={isEditCoverModalOpen}
 onClose={() => setIsEditCoverModalOpen(false)}
 currentCoverUrl={playlist?.coverUrl}
 onSave={async (url) => {
 await updatePlaylistMutation.mutateAsync({ coverUrl: url });
 }}
 />

 <AddSongsToPlaylistModal
 isOpen={isAddSongsModalOpen}
 onClose={() => setIsAddSongsModalOpen(false)}
 playlistId={playlistId}
 playlistName={playlist?.name || ""}
 existingTrackIds={playlist?.tracks?.map((t: any) => (t.track || t).id) || []}
 />
 </div>
 );
}
