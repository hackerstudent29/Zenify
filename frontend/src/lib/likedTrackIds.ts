// The player and catalogue may refer to one persisted song by different IDs.
export function likedTrackIdsFor(rows: {id: string; provider?: string; providerId?: string; youtubeId?: string}[]) {
  const ids = new Set<string>();
  for (const t of rows) {
    ids.add(String(t.id));
    if (t.youtubeId) ids.add(t.youtubeId);
    if (!t.providerId) continue;
    ids.add(t.providerId);
    if (t.provider === "jiosaavn" || t.provider === "saavn") {
      const key = t.providerId.replace(/^(?:jiosaavn-|saavn-)+/, "");
      ids.add("saavn-" + key);
      ids.add("jiosaavn-" + key);
    }
  }
  return [...ids];
}
