"use client";

import React from "react";

export function ReleasePageSkeleton() {
  return (
    <div className="release-page">
      <div className="release-detail">
        <header className="release-hero">
          <div className="aspect-square w-[min(240px,70vw)] sm:w-[250px] md:w-[270px] shrink-0 rounded-[12px] zen-skeleton" />
          <div className="release-info w-full">
            <div className="space-y-3">
              <div className="h-8 w-64 max-w-full rounded-md zen-skeleton" />
              <div className="h-6 w-44 max-w-full rounded-md zen-skeleton" />
              <div className="h-4 w-32 rounded-md zen-skeleton" />
            </div>
            <div className="space-y-2 max-w-md pt-2">
              <div className="h-3.5 w-full rounded zen-skeleton" />
              <div className="h-3.5 w-4/5 rounded zen-skeleton" />
            </div>
            <div className="release-actions pt-2">
              <div className="h-11 w-11 rounded-full zen-skeleton" />
              <div className="h-11 w-40 rounded-full zen-skeleton" />
              <div className="h-11 w-11 rounded-full zen-skeleton" />
            </div>
          </div>
        </header>
        <div className="space-y-2 pt-2">
          {Array.from({ length: 8 }).map((_, i) => (
            <div key={i} className="flex items-center justify-between h-14 px-3 rounded-lg border-t border-white/[0.08]">
              <div className="flex items-center gap-4">
                <div className="h-4 w-4 rounded zen-skeleton" />
                <div className="h-4 w-48 sm:w-64 rounded zen-skeleton" />
              </div>
              <div className="h-4 w-10 rounded zen-skeleton" />
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

export function ArtistPageSkeleton() {
  return (
    <div className="zen-artist">
      <div className="zen-artist-hero zen-artist-hero-profile">
        <div className="zen-artist-hero-identity">
          <div className="zen-artist-portrait zen-skeleton" />
          <div className="h-12 w-64 max-w-[80vw] rounded-lg zen-skeleton" />
          <div className="zen-artist-actions">
            <div className="h-[46px] w-[46px] rounded-full zen-skeleton" />
            <div className="h-[70px] w-[70px] rounded-full zen-skeleton" />
            <div className="h-[46px] w-[46px] rounded-full zen-skeleton" />
          </div>
        </div>
      </div>
      <div className="zen-artist-content">
        <div className="zen-artist-overview has-latest">
          <div className="space-y-4">
            <div className="h-6 w-36 rounded zen-skeleton" />
            <div className="flex items-center gap-5">
              <div className="w-[150px] sm:w-[180px] aspect-square rounded-lg zen-skeleton shrink-0" />
              <div className="space-y-2 flex-1">
                <div className="h-4 w-24 rounded zen-skeleton" />
                <div className="h-5 w-44 rounded zen-skeleton" />
                <div className="h-4 w-20 rounded zen-skeleton" />
              </div>
            </div>
          </div>
          <div className="space-y-4">
            <div className="h-6 w-32 rounded zen-skeleton" />
            <div className="grid grid-cols-1 md:grid-cols-2 gap-x-6 gap-y-3">
              {Array.from({ length: 6 }).map((_, i) => (
                <div key={i} className="flex items-center gap-4 h-16 border-b border-white/[0.08]">
                  <div className="h-12 w-12 rounded-md zen-skeleton shrink-0" />
                  <div className="space-y-2 flex-1">
                    <div className="h-4 w-40 rounded zen-skeleton" />
                    <div className="h-3.5 w-24 rounded zen-skeleton" />
                  </div>
                </div>
              ))}
            </div>
          </div>
        </div>
        <div className="px-[var(--artist-gutter)] space-y-4">
          <div className="h-6 w-40 rounded zen-skeleton" />
          <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-5 gap-6">
            {Array.from({ length: 5 }).map((_, i) => (
              <div key={i} className="space-y-2">
                <div className="aspect-square w-full rounded-lg zen-skeleton" />
                <div className="h-4 w-3/4 rounded zen-skeleton" />
                <div className="h-3.5 w-1/2 rounded zen-skeleton" />
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
