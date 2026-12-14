import { useCollectionFavourite } from "./useCollectionFavourite";

export function useArtistLike(
  artistId?: string,
  artistData?: { name?: string; title?: string; imageUrl?: string; image?: string; coverUrl?: string }
) {
  return useCollectionFavourite("artists", artistId, artistData);
}
