"use client";

import React from "react";
import { useQuery } from "@tanstack/react-query";
import api from "@/lib/api";
import { SEO } from "@/components/shared/SEO";
import { LibrarySongs } from "@/components/shared/LibrarySongs";
import "@/components/shared/library.css";
import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import { useAuthStore } from "@/store/authStore";

export default function HistoryPage() {
  const { user, isAuthenticated } = useAuthStore();

  const { data: tracks = [], isLoading } = useQuery({
    queryKey: ["web-history", user?.id],
    queryFn: async () => {
      try {
        const res = await api.get("/me/history?limit=100");
        return Array.isArray(res.data) ? res.data : res.data?.items || res.data?.tracks || [];
      } catch {
        return [];
      }
    },
    enabled: !!isAuthenticated,
    staleTime: 60 * 1000,
  });

  return (
    <div className="min-h-screen px-4 sm:px-8 md:px-10 pt-8 pb-28 text-white">
      <SEO title="Listening History – Zenify" noindex={true} path="/history" />
      <h1 className="music-page-title mb-6 text-[#ededed]">Recently Played</h1>
      {isLoading ? (
        <div className="space-y-2">
          {Array.from({ length: 8 }).map((_, i) => (
            <div key={i} className="h-14 w-full rounded-lg zen-skeleton" />
          ))}
        </div>
      ) : (
        <LibrarySongs tracks={tracks} likedIds={likedTrackIdsFor(tracks)} />
      )}
    </div>
  );
}
