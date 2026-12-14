import { jiosaavnCatalog } from '../services/jiosaavn-catalog.service';

type Raw = Record<string, any>;
export function songs(rows: Raw[]) {
  return rows.flatMap((raw) => {
    const t = jiosaavnCatalog.normalizeTrack(raw);
    if (!t) return [];
    const artist = { ...t.primaryArtist, id: 'saavn-artist-' + t.primaryArtist.id };
    const albumId = t.albumId ? 'saavn-album-' + t.albumId : undefined;
    return [
      {
        ...t,
        id: 'saavn-' + t.id,
        source: 'jiosaavn',
        sourceId: t.id,
        artist,
        artistId: artist.id,
        artistName:
          t.artists
            .filter((a) => a.role === 'primary')
            .map((a) => a.name)
            .join(', ') || artist.name,
        albumId,
        album: albumId ? { id: albumId, title: t.albumTitle, coverUrl: t.coverUrl } : undefined,
        artwork: t.coverUrl,
        explicit: String(raw.explicit_content) === '1',
        isVirtual: true,
      },
    ];
  });
}
