/** Home presentation only. Never modifies feed objects or fetches new data. */
import type { Track } from "@/store/player";

export interface HomeShelf {
  id?: string;
  type: string;
  title: string;
  items: Track[];
  isLoading?: boolean;
}
export interface HomePick { item: Track; category: string }

const priority: { types: string[]; category: string }[] = [
  { types: ["new_releases_lang", "new", "new_arrivals"], category: "New Release" },
  { types: ["recently_played", "continue_listening"], category: "Listen Again" },
  { types: ["made_for_you", "personalized", "because_you_like"], category: "Made for You" },
  { types: ["featured"], category: "Featured" },
  { types: ["genre_playlists", "top_albums"], category: "Album Picks" },
  { types: ["trending_now", "trending", "top_country"], category: "Trending" },
  { types: ["moods"], category: "Browse by Mood" },
];
const normalize = (type: string) => (type || "").replace(/-/g, "_");
// The personalized feed uses "tracks" for multiple shelves. Its IDs carry the distinction.
const feedTypes: Record<string, string> = {
  "jump-back-in": "recently_played",
  "recommended-for-you": "personalized",
  "because-you-listened": "because_you_like",
  "new-releases": "new_releases_lang",
  "trending-now": "trending_now",
  "albums-for-you": "top_albums",
  "top-charts": "top_country",
};

const feedType = (s: HomeShelf) => feedTypes[s.id || ""] || normalize(s.type);
const categoryFor = (type: string) => priority.find(p => p.types.includes(type))?.category || "Discover";

export function buildHomePicks(sections: HomeShelf[], limit = 7, desktop = false): HomePick[] {
  const picks: HomePick[] = [];
  const seen = new Set<string>();
  const typeFor = desktop ? feedType : (s: HomeShelf) => normalize(s.type);
  const ranked = priority.flatMap(p => sections.filter(s => p.types.includes(typeFor(s))));
  const sources = [...new Set([...ranked, ...sections])];
  const add = (s: HomeShelf) => {
    for (const item of s.items || []) {
      const media = item as Track & { isArtist?: boolean; isMood?: boolean; type?: string; name?: string };
      if (!media?.id || seen.has(media.id) || media.isArtist || media.type === "artist" || media.isMood || !(media.title || media.name)) continue;
      const title = (media.title || media.name || "").trim().toLowerCase();
      if (desktop && title && seen.has("title:" + title)) continue;
      seen.add(media.id);
      if (desktop && title) seen.add("title:" + title);
      picks.push({ item, category: categoryFor(typeFor(s)) });
      return true;
    }
    return false;
  };
  // First pass: variety across real feed categories. Then fill remaining slots.
  for (const s of sources) { if (picks.length >= limit) break; add(s); }
  for (const s of sources) { while (picks.length < limit && add(s)) { /* fill */ } }
  if (desktop && picks[0]?.category === "New Release" && picks.length > 1) {
    [picks[0], picks[1]] = [picks[1], picks[0]];
  }
  return picks;
}
export function orderHomeShelves(sections: HomeShelf[], desktop = false): HomeShelf[] {
  const isRecent = (s: HomeShelf) => (desktop ? feedType(s) : normalize(s.type)) === "recently_played";
  const recent = sections.filter(isRecent).map(s => desktop ? { ...s, title: "Recently Played" } : s);
  return [...recent, ...sections.filter(s => !isRecent(s))];
}
