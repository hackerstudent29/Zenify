import { useEffect, useMemo, useReducer } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useAuthStore } from "@/store/authStore";
import type { Track } from "@/store/player";
import api from "@/lib/api";
import { primaryCredit, normalizeMedia } from "@/lib/mediaIdentity";
import { composeHome, language, moods, songLanguage, songsInLanguages, type HomeShelf } from "@/lib/homeLayout";
import { getClientLanguages } from "./useHomepageData";

function readList<T>(key: string): T[] {
  try {
    const rows = JSON.parse(localStorage.getItem(key) || "[]");
    return Array.isArray(rows) ? rows : [];
  } catch { return []; }
}

export function usePersonalHome(selected: string | null) {
  const user = useAuthStore(s => s.user);
  const uid = user?.id || "guest";
  const client = useQueryClient();
  const [revision, refresh] = useReducer(n => n + 1, 0);
  const prefs = useQuery({
    queryKey: ["home-feed", uid, "preferences"], enabled: !!user,
    queryFn: async ({signal}) => (await api.get("/preferences", {signal})).data,
    staleTime: 300000, retry: false, refetchOnWindowFocus: false,
  });
  const personalize = !user || (prefs.isSuccess && prefs.data?.personalizationEnabled !== false);
  const history = useQuery({
    queryKey: ["home-recent", uid], enabled: !!user && !prefs.isLoading && personalize,
    queryFn: async ({signal}): Promise<Track[]> =>
      (await api.get("/homepage/recently-played", {signal})).data?.items || [],
    staleTime: 60000, retry: false, refetchOnWindowFocus: false,
  });
  useEffect(() => {
    if (!selected) refresh();
    const changed = () => {
      refresh();
      client.invalidateQueries({ queryKey: ["home-feed", uid, "preferences"] });
    };
    const played = (event: Event) => {
      if (!selected && (event as CustomEvent).detail?.userId === uid) refresh();
    };
    window.addEventListener("zenify:track-played", played);
    window.addEventListener("zenify:preferences-updated", changed);
    window.addEventListener("zenify:country-language-changed", changed);
    return () => {
      window.removeEventListener("zenify:track-played", played);
      window.removeEventListener("zenify:preferences-updated", changed);
      window.removeEventListener("zenify:country-language-changed", changed);
    };
  }, [client, uid, selected]);

  const local = useMemo(() => personalize ? readList<Track>("zenify_recently_played_tracks_" + uid).filter(t => t?.id) : [],
    [uid, revision, personalize]);
  const languages = useMemo(() => {
    const explicit: string[] = user
      ? (prefs.data?.languages?.length ? prefs.data.languages : user.preferences?.languages || [])
      : readList("zenify_guest_languages");
    const chosen = explicit.map(language).filter(Boolean);
    const heard = [...local, ...(personalize ? history.data || [] : [])].map(songLanguage).filter(Boolean);
    return [...new Set(chosen.length ? chosen : heard.length ? heard : getClientLanguages([]))].slice(0, 6);
  }, [user, prefs.data, local, history.data, personalize]);
  const feed = useQuery({
    queryKey: ["home-feed", uid, "for-you", languages],
    enabled: !prefs.isLoading,
    queryFn: async ({signal}): Promise<HomeShelf[]> => {
      const res = await api.get("/homepage/feed", {params: {languages: languages.join(",")}, signal});
      return res.data?.sections || [];
    },
    staleTime: 180000, retry: 1, refetchOnWindowFocus: false,
  });
  const recent = useMemo(() => {
    if (!personalize) return [];
    const remote = [...(history.data || []), ...(feed.data?.find(s => s.id === "jump-back-in")?.items || [])];
    const byId = new Map(remote.filter(primaryCredit).map(t => [t.id, t]));
    const restored = local.map(t => {
      const item = { ...t };
      normalizeMedia(item);
      return primaryCredit(item) ? item : byId.get(t.id) || item;
    });
    return songsInLanguages([...restored, ...remote], languages);
  }, [local, history.data, feed.data, languages, personalize]);
  const favorites = useMemo(() => personalize ? (prefs.data?.favoriteArtists || user?.preferences?.favoriteArtists || [])
    .map((artist: {name: string} | string) => typeof artist === "string" ? artist : artist.name) : [], [personalize, prefs.data, user]);
  const base = useMemo(() => composeHome(feed.data || [], recent, [], languages, favorites),
    [feed.data, recent, languages, favorites]);
  const mood = moods.find(m => selected === "mood-" + m.id);
  const seed = mood ? base.seed : recent[0];
  const radio = useQuery({
    queryKey: ["home-radio", uid, seed?.id, seed && songLanguage(seed), mood?.id],
    enabled: !!seed && !prefs.isLoading,
    queryFn: async ({signal}): Promise<Track[]> => {
      if (!seed) return [];
      const params = {seedType:"track", seedId:seed.id, title:seed.title, artist:seed.artist?.name || seed.artistName,
        language:songLanguage(seed), mood:mood?.id || seed.aura_vibe, limit:20};
      const {data} = await api.get("/queue/radio", {params, signal});
      return data.tracks || [];
    },
    staleTime: 600000, retry: false, refetchOnWindowFocus: false,
  });
  const home = useMemo(() => radio.data?.length && !mood
    ? composeHome(feed.data || [], recent, radio.data, languages, favorites) : base,
    [feed.data, recent, radio.data, mood, languages, favorites, base]);
  const loading = prefs.isLoading || feed.isLoading || history.isLoading;
  return { ...home, mood, moodTracks: mood ? songsInLanguages(radio.data || [], languages) : [],
    isLoading: loading || (radio.isLoading && (!!selected || !home.picks.length)),
    isError: mood ? radio.isError || !seed && feed.isError : feed.isError && !home.picks.length,
    retry: () => { if (mood && seed) void radio.refetch(); else void feed.refetch(); } };
}
