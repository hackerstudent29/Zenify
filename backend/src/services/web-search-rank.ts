type Item = {
  id: string;
  title?: string;
  name?: string;
  artist?: { name: string };
  artistName?: string;
  artistId?: string;
  duration?: number;
  isrc?: string;
  language?: string;
  coverUrl?: string;
  imageUrl?: string;
  user?: { name?: string };
};
export type Catalog = Record<'tracks' | 'artists' | 'albums' | 'playlists', Item[]>;
const norm = (s: string = '') =>
  s
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ')
    .trim();
const version = /\b(remix|karaoke|cover|reverb|slowed|tribute|instrumental|sped up|lofi|acoustic)\b/;

export function mergeCatalog(query: string, sources: Catalog[]): Catalog {
  const q = norm(query);
  const words = q.split(' ');
  const credits = new Map<string, number>();
  for (const { tracks } of sources)
    for (const { artistId } of tracks) if (artistId) credits.set(artistId, (credits.get(artistId) || 0) + 1);
  function rank(kind: keyof Catalog) {
    const seen = new Set<string>();
    const ids = new Set<string>();
    const durations = new Map<string, number[]>();
    const hits = sources
      .flatMap((source) => source[kind])
      .flatMap((item, index) => {
        const title = norm(item.title || item.name);
        if (!title || ids.has(item.id)) return [];
        ids.add(item.id);
        const artist = norm(item.artist?.name || item.artistName || item.user?.name);
        // Soundtrack singles often add a film credit that disappears on the album.
        const base =
          kind === 'tracks' ? norm(item.title?.replace(/\s*\(from\s+[^)]+\)(?:\s*\([^)]+\))?\s*$/i, '')) : title;
        const key = (base || title) + '|' + artist + '|' + norm(item.language);
        if (kind === 'tracks') {
          if (item.isrc && seen.has(item.isrc)) return [];
          const lengths = durations.get(key) ?? [];
          const duration = item.duration || 0;
          if (lengths.some((n) => Math.abs(n - duration) <= 3)) return [];
          lengths.push(duration);
          durations.set(key, lengths);
          if (item.isrc) seen.add(item.isrc);
        } else if (kind === 'albums') {
          if (seen.has(key)) return [];
          seen.add(key);
        }
        const haystack = title + ' ' + artist;
        const score =
          (title === q ? 100 : title.startsWith(q) ? 65 : title.includes(q) ? 40 : 0) +
          (kind === 'artists' && title.startsWith(q) ? Math.min(48, (credits.get(item.id) || 0) * 8) : 0) +
          words.filter((w) => haystack.includes(w)).length * 12 +
          (item.imageUrl || item.coverUrl ? 6 : kind === 'artists' ? -45 : 0) -
          (kind === 'artists' && / feat\.? | & |, /i.test(item.name || '') && title !== q ? 28 : 0) -
          (version.test(title) && !version.test(q) ? 55 : 0);
        return [{ item, score, index }];
      });
    return hits
      .sort((a, b) => b.score - a.score || a.index - b.index)
      .map((h) => h.item)
      .slice(0, kind === 'tracks' ? 36 : 18);
  }
  return {
    tracks: rank('tracks'),
    artists: rank('artists'),
    albums: rank('albums'),
    playlists: rank('playlists'),
  };
}
