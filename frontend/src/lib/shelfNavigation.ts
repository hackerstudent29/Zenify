import { useLocation } from "react-router-dom";

export function shelfHref(pathname: string, search: string, key: string | null) {
  const params = new URLSearchParams(search);
  if (key === null) params.delete("shelf");
  else params.set("shelf", key);
  const query = params.toString();
  return pathname + (query ? `?${query}` : "");
}
export function homeShelfKey(section: { id?: string; type: string; title: string }) {
  return `home:${section.id || `${section.type}:${section.title}`}`;
}
export function useShelfNavigation() {
  const { pathname, search } = useLocation();
  return {
    selected: new URLSearchParams(search).get("shelf"),
    href: (key: string) => shelfHref(pathname, search, key),
    parentHref: shelfHref(pathname, search, null),
  };
}
export function normalizeShelfItem(item: any, kind?: string) {
  const type = String(item.type || "").toLowerCase();
  const kinds = [type || String(kind || "").toLowerCase()];
  return { ...item, title: item.title || item.name || "", coverUrl: item.coverUrl || item.imageUrl || item.image || item.artwork,
    isArtist: !!item.isArtist || kinds.some(k => ["artist", "artists"].includes(k)),
    isAlbum: !!item.isAlbum || kinds.some(k => ["album", "albums", "essential"].includes(k)),
    isMood: !!item.isMood || kinds.some(k=>["mood","moods","genre","genres"].includes(k)),
    isPlaylist: !!item.isPlaylist || kinds.some(k => ["playlist", "playlists", "chart", "charts"].includes(k)) };
}
export function shelfQueue(items: any[]) {
  return items.filter(i => !i.isArtist && !i.isAlbum && !i.isPlaylist && !i.isMood && !i.href && !["artist", "album", "playlist", "mood", "chart"].includes(i.type));
}
