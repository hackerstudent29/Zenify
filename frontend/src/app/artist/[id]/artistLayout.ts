/** Source-backed artist editorial layout: never invent releases, dates or descriptions. */
export type ArtistShelfKind = "album" | "essential" | "artist" | "playlist" | "video";
export type ArtistShelfData = { title: string; items: any[]; kind: ArtistShelfKind };
export function uniqueItems(items: any[] = []) {
  const seen = new Set<string>();
  return items.filter(item => {
    if (!item || !item.id || !(item.title || item.name)) return false;
    const key = String(item.id);
    if (seen.has(key)) return false;
    seen.add(key); return true;
  });
}
function array(value: any): any[] { return Array.isArray(value) ? value : []; }
export function yearOf(item: any): string {
  const value = item?.year ?? item?.releaseDate ?? item?.album?.releaseDate;
  if (value == null) return "";
  const match = String(value).match(/^\d{4}(?:$|[-/T])/);
  if (match) return match[0].slice(0,4);
  return "";
}
export function releaseDate(item: any): string {
  const value = item?.releaseDate;
  if (typeof value === "string" && /^\d{4}-\d{2}-\d{2}/.test(value)) {
    const date = new Date(value);
    if (!Number.isNaN(date.getTime())) return date.toLocaleDateString("en-GB", {day:"numeric",month:"short",year:"numeric",timeZone:"UTC"});
  }
  return yearOf(item);
}
export function artistTracks(artist: any) { return uniqueItems([...array(artist?.topTracks), ...array(artist?.topSongs)]); }
export function releaseHref(item: any, kind: ArtistShelfKind = "album") {
  const id = encodeURIComponent(String(item.id));
  if (kind === "artist" || item.isArtist || item.type === "artist") return `/artist/${id}`;
  if (kind === "playlist" || item.isPlaylist || item.type === "playlist" || String(item.id).startsWith("saavn-playlist-")) return `/playlist/${id}`;
  if (kind === "video" || item.type === "song" || item.type === "track") return `/track/${id}`;
  return `/album/${id}`;
}
export function latestRelease(artist: any) {
  const supplied = uniqueItems([artist?.latestRelease, ...array(artist?.latestReleases)]);
  // Latest release is editorial provider data, not an arbitrary popular song.
  return supplied[0] || null;
}
export function artistSections(artist: any): ArtistShelfData[] {
  const albumItems = uniqueItems([...array(artist?.studioAlbums), ...array(artist?.albums), ...array(artist?.topAlbums)]);
  const isSingle = (a: any) => a.isSingle || /\b(single|ep)$/i.test(String(a.type || a.title || "")) || Number(a.trackCount ?? a.songCount ?? 2) === 1;
  const singles = uniqueItems([...array(artist?.singlesAndEPs), ...array(artist?.singles), ...albumItems.filter(isSingle)]);
  const latest = latestRelease(artist);
  const sections: ArtistShelfData[] = [
    {title:"Essential Albums", items:uniqueItems(array(artist?.essentialAlbums)), kind:"essential"},
    {title:"Albums", items:albumItems.filter(a => !isSingle(a)), kind:"album"},
    {title:"Singles & EPs", items:singles, kind:"album"},
    {title:"Latest Releases", items:uniqueItems(array(artist?.latestReleases)).filter(a=>a.id!==latest?.id && !albumItems.some(b=>b.id===a.id) && !singles.some(b=>b.id===a.id)), kind:"album"},
    {title:`Just ${artist?.name || "the Artist"}`, items:uniqueItems(array(artist?.dedicatedPlaylists)), kind:"playlist"},
    {title:"Featured In", items:uniqueItems(array(artist?.featuredInPlaylists)), kind:"playlist"},
    {title:"Appears On", items:uniqueItems([...array(artist?.appearsOn), ...array(artist?.compilations)]), kind:"album"},
    {title:"Music Videos", items:uniqueItems([...array(artist?.musicVideos), ...array(artist?.videos)]), kind:"video"},
    {title:"Similar Artists", items:uniqueItems(array(artist?.relatedArtists)).filter(a=>a.id!==artist?.id), kind:"artist"},
  ];
  return sections.filter(s=>s.items.length>0);
}
