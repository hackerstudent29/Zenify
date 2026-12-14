"use client";

import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { Track } from "@/store/player";
import { useParams } from "next/navigation";
import { ShelfPage } from "@/components/shared/ShelfPage";

export default function ExploreSectionPage() {
  const params = useParams();
  const id = Array.isArray(params.id) ? params.id[0] : (params.id as string);

  const { data: allTracks, isLoading, isError, refetch } = useQuery({
    queryKey: ["tracks-explore"],
    queryFn: async () => {
      const res = await api.get("tracks");
      return res.data.items as Track[];
    },
  });

  const tracksArray = Array.isArray(allTracks) ? allTracks : [];
  let sectionTracks: Track[] = [];
  let title = "";

  switch (id) {
    case "deep-focus":
      sectionTracks = tracksArray.filter(t => t.genre?.toLowerCase() === 'lofi' || t.genre?.toLowerCase() === 'ambient').slice(0, 50);
      title = "Deep Focus";
      break;
    case "new-arrivals":
      sectionTracks = tracksArray.slice().sort((a: any, b: any) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime()).slice(0, 50);
      title = "New Arrivals";
      break;
    case "trending":
      sectionTracks = tracksArray.filter(t => t.isTrending).slice(0, 50);
      title = "Trending Now";
      break;
    case "made-for-you":
      sectionTracks = tracksArray.slice(Math.max(0, tracksArray.length - 20), tracksArray.length).reverse();
      title = "Made for You";
      break;
    case "most-played":
      sectionTracks = tracksArray.slice().sort((a, b) => (b.streams || 0) - (a.streams || 0)).slice(0, 50);
      title = "Most Played";
      break;
    default:
      sectionTracks = tracksArray;
      title = "Explore Section";
  }

  return <ShelfPage title={title} items={sectionTracks} loading={isLoading} error={isError} retry={refetch} parentHref="/search"/>;
}
