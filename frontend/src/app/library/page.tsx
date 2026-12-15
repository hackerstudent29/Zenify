import { useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight, Clock, Disc3, ListMusic, Mic2, Music, Plus, Star } from "lucide-react";
import { useAuthStore } from "@/store/authStore";
import { LibrarySongs } from "@/components/shared/LibrarySongs";
import { UniversalMediaCover } from "@/components/shared/UniversalMediaCover";
import { CreatePlaylistModal } from "@/components/create-playlist-modal";
import { library } from "../discover/catalog";
import "@/components/shared/library.css";

const links = [
  ["/playlists", "Playlists", ListMusic],
  ["/library/artists", "Artists", Mic2],
  ["/library/albums", "Albums", Disc3],
  ["/library/songs", "Songs", Music],
  ["/liked", "Favourite Songs", Star],
  ["/history", "Recently Played", Clock],
] as const;

export default function LibraryPage() {
  const { pathname } = useLocation();
  const user = useAuthStore(s => s.user);
  const [creating, setCreating] = useState(false);
  const query = useQuery({
    queryKey: ["search-library", user?.id],
    queryFn: ({ signal }) => library(signal),
    enabled: !!user,
    refetchOnMount: "always",
  });
  const title = links.find(([url]) => url === pathname)?.[1] ?? "Library";
  const home = title === "Library";
  const playlists = pathname === "/playlists";
  const songs = pathname === "/liked" || pathname === "/library/songs";
  const kind = playlists ? "playlist" : pathname === "/library/artists" ? "artist" : "album";
  const data = query.data;
  const items = data?.[kind === "artist" ? "artists" : playlists ? "playlists" : "albums"] ?? [];

  return <section className="px-5 pt-3 md:px-10 md:pt-8">
    <div className="flex items-center justify-between mb-4">
      <h1 className="music-page-title">{title}</h1>
      {playlists && user && <button aria-label="Create playlist" className="p-2" onClick={() => setCreating(true)}><Plus/></button>}
    </div>
    {creating && <CreatePlaylistModal isOpen onClose={() => setCreating(false)}/>}
    {home && <>
      <nav aria-label="Library" className="divide-y divide-white/10 mb-7">
        {links.map(([url, label, Icon]) => <Link key={url} to={url} className="flex items-center gap-4 min-h-12 text-[18px]">
          <Icon size={22} className="text-[#fa3659]"/>{label}<ChevronRight size={18} className="ml-auto text-white/40"/>
        </Link>)}
      </nav>
      <h2 className="text-xl font-bold mb-3">Recently Added</h2>
    </>}
    {!user ? <Link to="/login">Sign in to see your library</Link>
      : query.isError ? <button onClick={() => query.refetch()}>Library unavailable. Try again</button>
      : !data ? <p role="status">Loading library...</p>
      : songs || (home && !items.length && data.tracks.length) ?
        data.tracks.length ? <div className="[&>.lib-songs-wrap]:p-0"><LibrarySongs tracks={data.tracks} likedIds={data.tracks.map(t => t.id)}/></div>
          : <p className="text-white/60">Favourite a song to see it here.</p>
      : !items.length ? <p className="text-white/60">No {kind}s yet.</p>
      : <div className="grid grid-cols-2 gap-x-4 gap-y-6 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-5">
        {items.map(item => <Link className="min-w-0" key={item.id} to={"/" + kind + "/" + encodeURIComponent(item.id)}>
          <div className={"aspect-square overflow-hidden mb-1.5 " + (kind === "artist" ? "rounded-full" : "rounded-lg")}>
            <UniversalMediaCover track={{...item, type: kind, isAlbum: kind === "album", isArtist: kind === "artist", isPlaylist: playlists}}/>
          </div>
          <p className="truncate text-sm">{item.title || item.name}</p>
          <p className="truncate text-sm text-white/60">{item.artist?.name || item.artistName || item.user?.name}</p>
        </Link>)}
      </div>}
  </section>;
}
