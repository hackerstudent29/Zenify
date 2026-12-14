import { useCollectionFavourite } from "./useCollectionFavourite";

export function useAlbumLike(
  albumId?: string,
  albumData?: {
    title?: string;
    name?: string;
    coverUrl?: string;
    cover?: string;
    artist?: any;
    artistName?: string;
    year?: string;
    releaseDate?: string;
    trackCount?: number;
  }
) {
  return useCollectionFavourite("albums", albumId, albumData);
}
