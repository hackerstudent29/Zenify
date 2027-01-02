"use client";

import { getTrackCover, cn } from "@/lib/utils";
import React, { Component } from "react";
import { useQuery } from "@tanstack/react-query";
import { motion } from "framer-motion";
import { Play, Download, Music2, Clock, User, Sparkles } from "lucide-react";
import { SwiftUIHeart } from "@/components/ui/SwiftUIIcons";
import api from "@/lib/api";

interface AnalyticsData {
  overview: {
    totalReleases: number;
    totalStreams: number;
    totalDownloads: number;
    averageRating: number;
    type: "ARTIST" | "LISTENER";
  };
  topTracks: Array<{
    id: string;
    title: string;
    coverUrl: string;
    streams: number;
    downloads: number;
    engagementRatio: string;
    rating: string;
  }>;
  trends: number[];
  feedback: Array<{
    id: string;
    value: number;
    comment: string;
    createdAt: string;
    user: { name: string; username: string; avatarUrl: string | null };
    track: { title: string };
  }>;
  demographics: {
    topCountries: Array<string | { name: string; count?: number }>;
    ageBrackets: Record<string, number>;
    topGenres: Array<string | { name?: string; genre?: string; count?: number }>;
    aiPersona?: {
      archetype?: string;
      description?: string;
      dominantMood?: string;
      focusLevel?: string;
      primaryGenre?: string;
      topArtist?: string;
    } | null;
  };
}

const AnalyticsContent = () => {
  const { data, isLoading } = useQuery({
    queryKey: ["user-analytics"],
    queryFn: async () => {
      const res = await api.get("analytics");
      return res.data as AnalyticsData;
    },
    staleTime: 1000 * 60 * 15,
    gcTime: 1000 * 60 * 30,
  });

  if (isLoading) {
    return (
      <div className="animate-pulse space-y-8">
        <div className="grid grid-cols-2 gap-6 border-b border-white/[0.07] pb-6 sm:grid-cols-4">
          {[1, 2, 3, 4].map((i) => (
            <div key={i} className="space-y-2">
              <div className="h-3 w-20 rounded bg-white/[0.07]" />
              <div className="h-7 w-16 rounded bg-white/[0.1]" />
            </div>
          ))}
        </div>
        <div className="h-44 rounded-xl bg-white/[0.04]" />
      </div>
    );
  }

  if (!data) {
    return <p className="py-8 text-[13.5px] text-white/45">Unable to load listening analytics.</p>;
  }

  const maxTrend = Math.max(...data.trends, 1);
  const isListener = data.overview.type === "LISTENER";

  const metrics = isListener
    ? [
        { label: "Streams", value: data.overview.totalStreams, icon: Play },
        { label: "Minutes", value: data.overview.totalDownloads, icon: Clock },
        { label: "Artists", value: data.overview.totalReleases, icon: User },
        { label: "Saved", value: data.overview.averageRating, icon: SwiftUIHeart },
      ]
    : [
        { label: "Streams", value: data.overview.totalStreams, icon: Play },
        { label: "Downloads", value: data.overview.totalDownloads, icon: Download },
        { label: "Releases", value: data.overview.totalReleases, icon: Music2 },
      ];

  const extractLabel = (item: any): string => {
    if (!item) return "";
    if (typeof item === "string") return item;
    if (typeof item === "object") return item.name || item.genre || item.title || "";
    return String(item);
  };

  const extractCount = (item: any, fallback: number): number => {
    if (typeof item === "object" && item !== null && typeof item.count === "number") {
      return item.count;
    }
    return fallback;
  };

  const hasListeningHistory = Boolean(Number(data.overview.totalStreams) > 0 && data.demographics.aiPersona);
  const aiPersona = data.demographics.aiPersona;
  const ageBrackets = data.demographics.ageBrackets || {};
  const primaryGenre =
    aiPersona?.primaryGenre ||
    extractLabel(data.demographics.topGenres?.[0]) ||
    (isListener ? "" : "Emerging");

  return (
    <div className="space-y-9">
      {/* Open hairline metrics strip */}
      <div
        className={cn(
          "grid grid-cols-2 divide-x divide-y divide-white/[0.07] border-b border-white/[0.08] pb-6 sm:divide-y-0",
          isListener ? "sm:grid-cols-4" : "sm:grid-cols-3"
        )}
      >
        {metrics.map((stat, i) => (
          <div
            key={stat.label}
            className={cn(
              "py-2",
              i % 2 === 0 ? "pr-4 sm:px-5" : "pl-4 sm:px-5",
              i === 0 && "sm:pl-0",
              i === metrics.length - 1 && "sm:pr-0"
            )}
          >
            <div className="flex items-center gap-1.5 text-[11.5px] font-medium text-white/45">
              <stat.icon size={13} className="text-white/35" />
              <span>{stat.label}</span>
            </div>
            <p className="mt-1.5 text-[28px] font-semibold leading-none tracking-[-0.03em] tabular-nums text-white">
              {Number(stat.value || 0).toLocaleString()}
            </p>
          </div>
        ))}
      </div>

      {/* Activity bar chart — clean Apple Music Replay style */}
      <section className="space-y-3 border-b border-white/[0.07] pb-8">
        <div className="flex items-baseline justify-between">
          <h3 className="text-[15px] font-semibold tracking-[-0.015em] text-white">
            {isListener ? "Minutes Listened" : "Activity"}
          </h3>
          <span className="text-[12px] text-white/40">Last 30 days</span>
        </div>

        <div className="flex h-36 items-end gap-[3px] pt-2 sm:h-44">
          {data.trends.map((val, i) => (
            <motion.div
              key={i}
              initial={{ height: 0 }}
              animate={{ height: `${Math.max(val > 0 ? 4 : 1, (val / maxTrend) * 100)}%` }}
              transition={{ delay: i * 0.012, duration: 0.4, ease: [0.22, 1, 0.36, 1] }}
              title={isListener ? `${val} minutes` : `${val} streams`}
              className="flex-1 rounded-t-[3px] bg-white/[0.14] transition-colors hover:bg-[#fa233b]"
            />
          ))}
        </div>
      </section>

      {/* Two-column editorial split: Top Tracks + Sound Profile */}
      <div className="grid grid-cols-1 gap-9 lg:grid-cols-12">
        <section className="lg:col-span-7">
          <h3 className="mb-3 text-[15px] font-semibold tracking-[-0.015em] text-white">
            {isListener ? "Most Played" : "Top Tracks"}
          </h3>
          {data.topTracks.length > 0 ? (
            <ul className="divide-y divide-white/[0.06] border-y border-white/[0.07]">
              {data.topTracks.map((track: any, i) => (
                <li
                  key={track.id}
                  className="flex items-center gap-3 py-2.5 transition-colors hover:bg-white/[0.02]"
                >
                  <span className="w-5 text-center text-[12px] tabular-nums text-white/35">
                    {i + 1}
                  </span>
                  <img
                    src={getTrackCover(track) || "/logo.png"}
                    alt={track.title || "Track"}
                    width={40}
                    height={40}
                    loading="lazy"
                    decoding="async"
                    className="h-10 w-10 shrink-0 rounded-md bg-white/[0.05] object-cover"
                  />
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-[13.5px] font-medium text-white">{track.title}</p>
                    <p className="truncate text-[12px] text-white/45">
                      {isListener ? track.artistName : `${Number(track.streams || 0).toLocaleString()} streams`}
                    </p>
                  </div>
                  <span className="shrink-0 text-[12px] tabular-nums text-white/50">
                    {isListener ? `${Math.round((track.downloads || 0) / 60)}m` : track.downloads}
                  </span>
                </li>
              ))}
            </ul>
          ) : (
            <p className="border-y border-white/[0.07] py-8 text-center text-[13px] text-white/40">
              No listening history yet.
            </p>
          )}
        </section>

        <section className="space-y-6 lg:col-span-5">
          {/* Top Artists / Regions */}
          <div>
            <h3 className="mb-2.5 text-[15px] font-semibold tracking-[-0.015em] text-white">
              {isListener ? "Top Artists" : "Top Regions"}
            </h3>
            {data.demographics.topCountries.length > 0 ? (
              <ul className="divide-y divide-white/[0.06] border-y border-white/[0.07]">
                {data.demographics.topCountries.slice(0, 5).map((c, idx) => {
                  const label = extractLabel(c);
                  const count = extractCount(c, (5 - idx) * 12);
                  return (
                    <li key={label || idx} className="flex items-center justify-between py-2.5 text-[13px]">
                      <span className="truncate text-white/85">{label}</span>
                      <span className="tabular-nums text-white/45">
                        {isListener ? `${count} plays` : `${count}%`}
                      </span>
                    </li>
                  );
                })}
              </ul>
            ) : (
              <p className="text-[13px] text-white/40">No data yet.</p>
            )}
          </div>

          {/* Genres */}
          {data.demographics.topGenres.length > 0 && (
            <div>
              <h3 className="mb-2.5 text-[13px] font-semibold text-white/80">Top Genres</h3>
              <div className="flex flex-wrap gap-1.5">
                {data.demographics.topGenres.map((g, idx) => {
                  const label = extractLabel(g);
                  return (
                    <span
                      key={label || idx}
                      className="rounded-full bg-white/[0.06] px-3 py-1 text-[12px] font-medium text-white/75"
                    >
                      {label}
                    </span>
                  );
                })}
              </div>
            </div>
          )}

          {/* Listening Persona */}
          {hasListeningHistory && (
            <div className="border-t border-white/[0.07] pt-5">
              <div className="flex items-center gap-1.5 text-[12px] font-medium text-[#fa233b]">
                <Sparkles size={13} />
                <span>Listening Profile</span>
              </div>
              <p className="mt-1.5 text-[15px] font-semibold text-white">
                {aiPersona?.archetype || (primaryGenre ? `${primaryGenre} Enthusiast` : "Sonic Explorer")}
              </p>
              {aiPersona?.description && (
                <p className="mt-1 text-[12.5px] leading-relaxed text-white/50">
                  {aiPersona.description}
                </p>
              )}
              {Object.keys(ageBrackets).length > 0 && (
                <div className="mt-4 space-y-2.5">
                  {Object.entries(ageBrackets).map(([key, rawVal]) => {
                    const val = typeof rawVal === "number" ? rawVal : extractCount(rawVal, 0);
                    return (
                      <div key={key} className="space-y-1">
                        <div className="flex justify-between text-[11.5px] text-white/55">
                          <span>{key}</span>
                          <span className="tabular-nums">{val}%</span>
                        </div>
                        <div className="h-1 rounded-full bg-white/[0.08]">
                          <div
                            className="h-full rounded-full bg-white/75"
                            style={{ width: `${Math.min(100, Math.max(0, val))}%` }}
                          />
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          )}
        </section>
      </div>
    </div>
  );
};

class AnalyticsErrorBoundary extends Component<{ children: React.ReactNode }, { hasError: boolean }> {
  state = { hasError: false };
  static getDerivedStateFromError() {
    return { hasError: true };
  }
  componentDidCatch(err: any) {
    console.warn("AnalyticsSection error caught:", err);
  }
  render() {
    if (this.state.hasError) {
      return (
        <div className="border-y border-white/[0.07] py-10 text-center">
          <p className="text-[14px] font-medium text-white">Analytics are updating</p>
          <p className="mt-1 text-[12.5px] text-white/45">Please check back shortly.</p>
        </div>
      );
    }
    return this.props.children;
  }
}

export const AnalyticsSection = () => (
  <AnalyticsErrorBoundary>
    <AnalyticsContent />
  </AnalyticsErrorBoundary>
);
