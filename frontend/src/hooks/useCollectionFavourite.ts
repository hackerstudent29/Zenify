import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import api from "@/lib/api";
import { useAuthStore } from "@/store/authStore";
import notify from "@/lib/notify";

export function useCollectionFavourite(kind: "albums" | "artists", id?: string, item: any = {}) {
  const client = useQueryClient();
  const userId = useAuthStore(s => s.user?.id);
  const key = ["liked-" + kind, userId];
  const album = kind === "albums";
  const name = (album ? item?.title || item?.name : item?.name || item?.title)?.trim();
  const { data = [] } = useQuery<any[]>({
    queryKey: key, enabled: !!userId && !!id, staleTime: 60000,
    queryFn: async ({signal}) => (await api.get(kind + "/liked", {signal})).data,
  });
  const isLiked = !!id && data.some(x => String(x.id) === String(id) ||
    (name && (x.title || x.name)?.trim().toLowerCase() === name.toLowerCase() && (!album || !x.id)));
  const mutation = useMutation({
    mutationFn: async () => {
      const coverUrl = item?.coverUrl || item?.imageUrl || item?.image || item?.artwork || item?.cover;
      const body = album ? { title: name, coverUrl, artistName: item?.artist?.name || item?.artistName ||
        (typeof item?.artist === "string" ? item.artist : undefined), year: item?.year || item?.releaseDate,
        trackCount: item?.trackCount ?? item?.tracks?.length } : { name, imageUrl: coverUrl };
      return (await api.post(kind + "/" + encodeURIComponent(String(id)) + "/like", body)).data;
    },
    onSuccess: async result => {
      await client.cancelQueries({queryKey:key});
      const items = result[album ? "favoriteAlbums" : "favoriteArtists"];
      if (Array.isArray(items)) client.setQueryData(key, items);
      notify(result.liked ? "Added to Favourites" : "Removed from Favourites", "success");
    },
    onError: () => notify("Could not save favourite. Please try again.", "error"),
    onSettled: () => {
      for (const prefix of ["liked-" + kind, "my-" + kind, "library-overview", "search-library"])
        client.invalidateQueries({queryKey:[prefix]});
    },
  });
  return {isLiked, isLoading: mutation.isPending, toggleLike: (e?: React.MouseEvent) => {
    e?.stopPropagation?.();
    if (!userId) return notify("Sign in to save favourites", "info");
    if (id && !mutation.isPending) mutation.mutate();
  }};
}
