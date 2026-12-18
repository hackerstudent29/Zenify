// Keep the artist's ID paired with the name it came from, including legacy library rows.
export function realCredit(value: unknown): value is string {
  return typeof value === "string" && !!value.trim() &&
    !/^(?:unknown(?: artist)?|artist|undefined|null|\[object Object\])$/i.test(value.trim());
}

export function primaryCredit(row: any): { name: string; id?: string; imageUrl?: string } | undefined {
  if (!row) return;
  const info = row.more_info;
  const candidates = [row.artist, row.primaryArtist, row.artistName, row.artist_name,
    row.artists?.primary, row.primaryArtists, row.primary_artists, info?.artistMap?.primary_artists,
    row.artists?.items, row.artists, row.trackArtists, info?.primary_artists, row.singers,
    info?.singers, row.musicDirector, row.composers, row.albumArtist, row.album?.artist,
    row.album?.artistName, row.by];
  for (const entry of candidates) {
    for (const item of Array.isArray(entry) ? entry : [entry]) {
      const artist = item?.profile || item?.artist || item;
      const name = typeof artist === "string" ? artist : artist?.name;
      if (!realCredit(name)) continue;
      const id = artist?.id ?? artist?._id ??
        (entry === row.artist || (entry === row.artistName && !row.artist) ? row.artistId : undefined);
      return {name: name.trim(), id: id != null ? String(id) : undefined, imageUrl: artist?.imageUrl};
    }
  }
}

export function releaseId(track: any): string | undefined {
  const raw = track?.album?.id || track?.albumId || track?.album_id || track?.more_info?.album_id;
  const collection = track?.collectionId;
  if (!raw && collection && /^\d+$/.test(String(collection))) return "itunes-album-" + collection;
  const id = String(raw || "").trim();
  if (!id || /^(?:single|unknown|undefined|null|yt-undefined|\[object Object\])$/i.test(id)) return;
  if (/^saavn-album-/.test(id) && !/^saavn-album-\d+$/.test(id)) return;
  if (/^\d+$/.test(id)) {
    if (String(collection) === id || track.provider === "itunes") return "itunes-album-" + id;
    if (/saavn/.test(track.provider || track.id) || track.more_info?.album_id) return "saavn-album-" + id;
  }
  return id;
}

export function matchesRelease(requested: string, album: any) {
  if (!album?.id || !Array.isArray(album.tracks)) return false;
  if (String(album.id) === requested) return true;
  const saavn = /^(?:saavn-album-|saavn-)?(\d+)$/.exec(requested);
  return !!saavn && album.provider === "jiosaavn" && String(album.providerId) === saavn[1];
}

// Only walk media containers, never lyrics, analytics or arbitrary account objects.
export function normalizeMedia(row: any): void {
  if (!row || typeof row !== "object") return;
  if (Array.isArray(row)) { row.forEach(normalizeMedia); return; }
  for (const key of ["items","sections","tracks","track","songs","results","topSongs","albums","singles","releases","latestRelease","data"]) {
    if (row[key]) normalizeMedia(row[key]);
  }
  if (!row.id || !(row.title || row.name) || row.isPlaylist || row.type === "playlist") return;
  let artist = primaryCredit(row);
  if (!artist && Array.isArray(row.tracks) && row.title && !row.user) {
    const credits = row.tracks.map((t: any) => primaryCredit(t.track || t)).filter(Boolean);
    if (credits.length && credits.every((a: any) => a.name === credits[0].name)) artist = credits[0];
  }
  if (artist && !realCredit(row.artist?.name)) {
    row.artist = artist;
    row.artistId = artist.id;
  }
  if (artist && !realCredit(row.artistName)) row.artistName = artist.name;
  if (row.album || row.albumId || row.collectionId || row.more_info?.album_id) {
    const id = releaseId(row);
    const title = row.album?.title || row.album?.name || (typeof row.album === "string" && row.album) ||
      row.albumTitle || row.collectionName || row.more_info?.album;
    if (id && title) {
      row.albumId = id;
      row.album = { ...(typeof row.album === "object" ? row.album : {}), id, title };
    }
  }
}
