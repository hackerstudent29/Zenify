import type { Track } from "@/store/player";

type Song = Track & { type?: string; isAlbum?: boolean; isArtist?: boolean; isPlaylist?: boolean; vibeProfile?: { language?: string } };
export interface HomeShelf {
  id: string;
  title: string;
  type: "tracks" | "albums" | "artists";
  items: Song[];
}
export const moods = [
  { id: "chill", title: "Chill", colors: "#147a89, #193562" },
  { id: "energy", title: "Energy", colors: "#ff5934, #a30938" },
  { id: "romantic", title: "Love", colors: "#d8357b, #6a1663" },
  { id: "sad", title: "Heartbreak", colors: "#7466c6, #242c66" },
];

const clean = (value?: string) => String(value || "").trim().normalize("NFKC").toLowerCase();
const aliases: Record<string,string> = {
  ta:"tamil", te:"telugu", en:"english", hi:"hindi", kn:"kannada", ml:"malayalam",
  pa:"punjabi", bn:"bengali", mr:"marathi", gu:"gujarati", ur:"urdu", es:"spanish", fr:"french"
};
export function language(value?: string) {
  const key = clean(value).split(/[-_]/)[0];
  return ["", "unknown", "und", "none", "other"].includes(key) ? "" : aliases[key] || key;
}
export const songLanguage = (t: Song) => language(t.language || t.vibeProfile?.language);
const artistName = (t: Song) => t.artist?.name || t.artistName || "";
const signature = (t: Song) => [clean(t.title), clean(artistName(t)), songLanguage(t)].join("|");

export function songsInLanguages(rows: Song[], languages: string[]) {
  const allowed = new Set(languages.map(language).filter(Boolean));
  const seen = new Set<string>();
  return rows.filter(t => {
    if (!t?.id || !t.title || t.isAlbum || t.isArtist || t.isPlaylist ||
        ["artist","album","playlist","mood"].includes(t.type || "") || !allowed.has(songLanguage(t))) return false;
    const key = signature(t);
    if (seen.has(t.id) || seen.has(key)) return false;
    seen.add(t.id);
    seen.add(key);
    return true;
  });
}

export function composeHome(feed: HomeShelf[], history: Song[], radio: Song[], languages: string[], favorites: string[] = []) {
  const eligible = (items: Song[]) => songsInLanguages(items, languages);
  const recent = eligible(history);
  const affinity = new Map(favorites.filter(Boolean).map(name => [clean(name), 3]));
  recent.forEach((t, i) => {
    const key = clean(artistName(t));
    if (key) affinity.set(key, (affinity.get(key) || 0) + 1 + 1 / (1 + i));
  });
  const score = (t: Song) => affinity.get(clean(artistName(t))) || 0;
  const credited = (t: Song) => !!artistName(t) && !/^(unknown( artist)?|artist)$/i.test(artistName(t).trim());
  const from = (...ids: string[]) => feed.filter(s => ids.includes(s.id)).flatMap(s => s.items || []);
  const releases = eligible(from("new-releases")).filter(credited);
  const catalogue = eligible([...releases, ...from("trending-now")]).filter(credited);
  const played = new Set(recent.flatMap(t => [t.id, signature(t)]));
  const fresh = (t: Song) => !played.has(t.id) && !played.has(signature(t));
  const personal = recent.length > 0 || catalogue.some(t => score(t) > 0);
  const candidates = eligible([
    ...radio, ...from("because-you-listened"),
    ...[...from("recommended-for-you"), ...catalogue].filter(t => score(t) > 0)
  ]).filter(credited).filter(fresh).sort((a,b) => score(b) - score(a));
  const suggestions = personal ? candidates : catalogue;
  const matchingReleases = releases.filter(t => fresh(t) && (!personal || score(t) > 0));
  const newIds = new Set(matchingReleases.flatMap(t => [t.id, signature(t)]));
  const discovery = suggestions.filter(t => !newIds.has(t.id) && !newIds.has(signature(t)));
  const pool = eligible([...recent, ...matchingReleases, ...discovery]);
  const artists = new Map<string, Song>();
  const albums = new Map<string, Song>();
  for (const song of pool) {
    const artist = song.artist;
    const key = clean(artistName(song));
    if (artist?.id && key && !["unknown artist","artist","various artists"].includes(key) && !artists.has(key)) {
      artists.set(key, { ...artist, title: artist.name, isArtist: true, type: "artist" } as unknown as Song);
    }
    const album = song.album;
    if (album?.id && album.title && !albums.has(album.id)) {
      albums.set(album.id, { ...album, coverUrl: album.coverUrl || song.coverUrl, artist,
        artistName: artistName(song), isAlbum: true, type: "album" } as unknown as Song);
    }
  }
  const shelves: HomeShelf[] = [];
  const add = (id: string, title: string, items: Song[], type: HomeShelf["type"] = "tracks") => {
    if (items.length) shelves.push({id, title, items: items.slice(0, 24), type});
  };
  add("listen-again", "Listen Again", recent);
  add("recommendations", personal ? "Made for You" : "Songs to Explore", discovery);
  add("albums", "Albums for You", [...albums.values()], "albums");
  add("artists", personal ? "Your Artists & More" : "Artists to Explore", [...artists.values()], "artists");
  add("releases", personal ? "New from Your Artists" : "New Releases", matchingReleases);
  const picks: {item: Song; category: string}[] = [];
  const used = new Set<string>();
  const groups = [discovery, recent, matchingReleases];
  const labels = [personal ? "Made for You" : "Discover", "Listen Again", "New Release"];
  for (let i = 0; i < pool.length && picks.length < 7; i++) {
    for (const [index, group] of groups.entries()) {
      const item = group[i];
      if (!item || used.has(clean(item.title))) continue;
      used.add(clean(item.title));
      picks.push({item, category: labels[index]});
      if (picks.length === 7) break;
    }
  }
  return { shelves, picks, seed: pool[0] };
}
