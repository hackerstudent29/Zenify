"use client";
import { useParams } from "next/navigation";
import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { useHomepageData, getClientLanguages } from "@/hooks/useHomepageData";
import { useAuthStore } from "@/store/authStore";
import { ShelfPage } from "@/components/shared/ShelfPage";

// Preserve older bookmarks. Only request actual, known homepage endpoints.
const legacy: Record<string, { endpoint: string; title: string; kind?: string; ids?: string[] }> = {
  "new-arrivals": {endpoint:"new-arrivals",title:"New Arrivals",ids:["new-releases"]},
  "new-releases-lang": {endpoint:"new-releases-lang",title:"New Releases",ids:["new-releases"]},
  "trending": {endpoint:"trending",title:"Trending & Charts",ids:["trending-now"]},
  "trending-now": {endpoint:"trending-now",title:"Trending Now",ids:["trending-now"]},
  "featured": {endpoint:"featured",title:"Featured Now"},
  "recently-played": {endpoint:"recently-played",title:"Recently Played",ids:["jump-back-in"]},
  "continue-listening": {endpoint:"continue-listening",title:"Continue Listening"},
  "recommendations": {endpoint:"recommendations",title:"Made For You",ids:["recommended-for-you"]},
  "made-for-you": {endpoint:"made-for-you",title:"Made for You",ids:["recommended-for-you"]},
  "top-artists": {endpoint:"top-artists",title:"Top Artists",kind:"artist"},
  "popular-artists-lang": {endpoint:"popular-artists-lang",title:"Popular Artists",kind:"artist",ids:["artists-you-may-like"]},
  "top-albums": {endpoint:"top-albums",title:"Top Albums",kind:"album"},
  "moods": {endpoint:"moods",title:"Browse by Mood"},
  "top-country": {endpoint:"top-country",title:"Top Country"},
  "genre-playlists": {endpoint:"genre-playlists",title:"Genre Playlists",kind:"playlist"},
  "because-you-like": {endpoint:"because-you-like",title:"Because You Like",ids:["because-you-listened"]},
};
const aliases: Record<string,string> = {new:"new-arrivals",newarrivals:"new-arrivals",charts:"trending","trending-charts":"trending","featured-now":"featured",history:"recently-played",continue:"continue-listening",personalized:"recommendations",genres:"moods"};
export default function SectionPage() {
  const params = useParams() as { type?: string };
  const raw = String(params?.type || "").toLowerCase().replace(/_/g,"-");
  const key = aliases[raw] || raw;
  const info = legacy[key];
  const home = useHomepageData();
  const prefs = useAuthStore(s=>s.user?.preferences?.languages);
  const languages = getClientLanguages(prefs).join(",");
  const matches = home.sections.filter(s=>!s.isLoading && (s.id === key || info?.ids?.includes(s.id) || s.type.replace(/_/g,"-") === key));
  // Generic legacy types are ambiguous: don't silently pick another shelf.
  const match = matches.length === 1 ? matches[0] : undefined;
  const query = useQuery({queryKey:["legacy-shelf",key,languages],enabled:!!info && !match && !home.isLoading,
    queryFn:async({signal})=>{const {data}=await api.get(`/homepage/${info.endpoint}`,{params:{languages},signal});return Array.isArray(data)?data:data?.items || data?.tracks || [];},retry:1,staleTime:180000});
  return <ShelfPage title={match?.title || info?.title || "Collection"} items={match?.items || query.data || []} kind={match?.type || info?.kind} loading={home.isLoading || (!!info && !match && query.isPending)} error={!match && (!info || query.isError)} retry={info?query.refetch:home.refetchAll} parentHref="/"/>;
}
