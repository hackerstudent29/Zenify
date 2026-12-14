import api from "@/lib/api";
import type { Track } from "@/store/player";
import { transliterateLineRuleBased } from "@/lib/indic-transliterator";

export type Kind = "Artists" | "Songs" | "Albums" | "Playlists" | "Search";
export type Hit = { id: string; title: string; kind: Kind; by: string; image: string; track?: Track };
type Resource = {
  id: string;
  name?: string;
  title?: string;
  artist?: { name: string };
  artistName?: string;
  imageUrl?: string;
  image?: string;
  coverUrl?: string;
  artwork?: string;
  user?: { name?: string };
};
export type Results = { artists: Resource[]; tracks: Track[]; albums: Resource[]; playlists: Resource[] };
export const empty: Results = { artists: [], tracks: [], albums: [], playlists: [] };

export async function library(signal: AbortSignal): Promise<Results> {
  const get = async (path: string) => {
    const { data } = await api.get(path, { signal });
    return Array.isArray(data) ? data : (data.items ?? []);
  };
  const responses = await Promise.allSettled(
    ["artists/liked", "tracks/liked", "albums/liked", "playlists/my"].map(get),
  );
  if (responses.every((r) => r.status === "rejected")) throw new Error("Library unavailable");
  const [artists, tracks, albums, playlists] = responses.map((r) => (r.status === "fulfilled" ? r.value : []));
  const artistMap = new Map(artists.map((a: Resource) => [a.id, a] as const));
  const albumMap = new Map(albums.map((a: Resource) => [a.id, a] as const));
  for (const t of tracks) {
    if (t.artist?.id && !artistMap.has(t.artist.id)) artistMap.set(t.artist.id, t.artist);
    if (t.album?.id && !albumMap.has(t.album.id)) albumMap.set(t.album.id, { ...t.album, artist: t.artist });
  }
  return {
    artists: Array.from(artistMap.values()) as Resource[],
    albums: Array.from(albumMap.values()) as Resource[],
    tracks,
    playlists,
  };
}
export function hits(data: Results) {
  function map(rows: Resource[], kind: Kind): Hit[] {
    return rows
      .filter((r) => r.id && (r.title || r.name))
      .map((r) => ({
        id: String(r.id),
        kind,
        title: r.title || r.name || "",
        by: r.artistName || r.artist?.name || r.user?.name || "",
        image: r.imageUrl || r.coverUrl || r.image || r.artwork || "",
        track: kind === "Songs" ? (r as Track) : undefined,
      }));
  }
  return [
    ...map(data.artists, "Artists"),
    ...map(data.albums, "Albums"),
    ...map(data.tracks, "Songs"),
    ...map(data.playlists, "Playlists"),
  ];
}
export const norm = (s: string) =>
  s
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, " ")
    .trim();
function near(word: string, term: string) {
  if (word.includes(term)) return true;
  if (term.length < 5 || Math.abs(word.length - term.length) > 1) return false;
  let a = 0,
    b = 0,
    errors = 0;
  while (a < word.length && b < term.length) {
    if (word[a] === term[b]) {
      a++;
      b++;
      continue;
    }
    if (++errors > 1) return false;
    if (word.length >= term.length) a++;
    if (term.length >= word.length) b++;
  }
  return errors + word.length - a + term.length - b <= 1;
}
export function indexLibrary(items: Hit[]) {
  const index = items.map((i) => {
    const raw = i.title + " " + i.by;
    return { item: i, words: norm(raw + " " + transliterateLineRuleBased(raw)).split(" ") };
  });
  return (q: string) => {
    if (!q.trim()) return items;
    const terms = norm(q).split(" ");
    return index
      .filter(({ words }) => terms.every((t) => words.some((w) => near(w, t))))
      .map((entry) => entry.item);
  };
}
export function best(items: Hit[], query: string, preferred: string[]) {
  const q = norm(query);
  const score = (hit: Hit) => {
    const title = norm(hit.title);
    return (
      (title === q ? 120 : title.startsWith(q) ? 90 : title.includes(q) ? 65 : norm(hit.by).includes(q) ? 40 : 0) +
      (preferred.some((p) => norm(p) === norm(hit.by) || norm(p) === title) ? 10 : 0)
    );
  };
  const pick = (kind: Kind) => items.filter((i) => i.kind === kind);
  const [artist] = pick("Artists"),
    [playlist] = pick("Playlists"),
    albums = pick("Albums"),
    songs = pick("Songs");
  const artistQuery = artist && norm(artist.title).startsWith(q) && (!songs[0] || norm(songs[0].title) !== q);
  const ordered = artistQuery
    ? [artist, playlist, ...albums.slice(0, 2), ...songs.slice(0, 2)]
    : [songs[0], albums[0], artist, playlist, songs[1], songs[2]]
        .filter(Boolean)
        .sort((a, b) => score(b) - score(a));
  return Array.from(new Set([...ordered, ...songs, ...items].filter(Boolean)));
}
export function readRecents(key: string): Hit[] {
  try {
    const raw = localStorage.getItem(key);
    if (raw)
      return JSON.parse(raw)
        .filter((i: Hit) => i?.title && i?.kind)
        .slice(0, 8);
    const legacy: string[] = JSON.parse(localStorage.getItem("zenify_recent_searches") || "[]");
    return legacy
      .filter((s) => typeof s === "string")
      .slice(0, 8)
      .map((title) => ({ title, id: title, kind: "Search", image: "", by: "" }));
  } catch {
    return [];
  }
}
