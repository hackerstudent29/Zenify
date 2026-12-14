"use client";

import { ChevronLeft, ChevronRight } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { MediaCard } from "./MediaCard";
import { UniversalMediaCover } from "./UniversalMediaCover";
import type { Track } from "@/store/player";
import { cn } from "@/lib/utils";
import "@/app/home-layout.css";

interface ContentRowProps {
  title: string;
  subtitle?: string;
  items: Track[];
  className?: string;
  seeAllHref?: string;
  isLoading?: boolean;
  variant?: "artwork" | "featured";
  categories?: string[];
  dailyFlow?: boolean;
  dailyFirst?: boolean;
}

/** Container-relative shelf, shared by phone and desktop. Only presentation changes. */
export function ContentRow({ title, subtitle, items, className, seeAllHref, isLoading, variant = "artwork", categories, dailyFlow, dailyFirst }: ContentRowProps) {
  const scrollRef = useRef<HTMLDivElement>(null);
  const [canLeft, setCanLeft] = useState(false);
  const [canRight, setCanRight] = useState(false);
  const featured = variant === "featured";
  const checkScroll = useCallback(() => {
    const el = scrollRef.current;
    if (!el) return;
    setCanLeft(el.scrollLeft > 2);
    setCanRight(el.scrollLeft < el.scrollWidth - el.clientWidth - 2);
  }, []);
  useEffect(() => {
    checkScroll();
    const el = scrollRef.current;
    if (!el || typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(checkScroll);
    observer.observe(el);
    return () => observer.disconnect();
  }, [items, isLoading, dailyFlow, checkScroll]);
  const scroll = (direction: number) => {
    const el = scrollRef.current;
    if (!el) return;
    const gutter = parseFloat(getComputedStyle(el).paddingLeft) || 0;
    el.scrollBy({ left: direction * Math.max(el.clientWidth - gutter * 2, 150), behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  };
  if (!items.length && !isLoading && !dailyFlow) return null;
  // Never pass collection/artist navigation objects into the playback queue.
  const playbackTracks = items.filter(item => {
    const media = item as Track & { isArtist?: boolean; isAlbum?: boolean; isPlaylist?: boolean; isMood?: boolean; type?: string };
    return !media.isArtist && !media.isAlbum && !media.isPlaylist && !media.isMood && !["artist", "album", "playlist"].includes(media.type || "");
  });
  return (
    <section className={cn("zen-home-shelf", featured && "zen-home-shelf-featured", className)} aria-label={title}>
      <div className="zen-home-section-heading">
        <h2>{seeAllHref ? <Link href={seeAllHref} state={seeAllHref.includes("shelf=") ? { shelfFrom: true } : undefined}>{title}<ChevronRight size={20} strokeWidth={2.6} aria-hidden="true" /></Link> : title}</h2>
        {subtitle && <p>{subtitle}</p>}
      </div>
      <div className="zen-home-shelf-wrap">
        {canLeft && <button type="button" className="zen-home-arrow zen-home-arrow-left" aria-label={`Scroll ${title} left`} onClick={() => scroll(-1)}><ChevronLeft size={24} /></button>}
        {canRight && <button type="button" className="zen-home-arrow zen-home-arrow-right" aria-label={`Scroll ${title} right`} onClick={() => scroll(1)}><ChevronRight size={24} /></button>}
        <div ref={scrollRef} onScroll={checkScroll} className="zen-home-scroll no-scrollbar" aria-busy={!!isLoading}>
          {isLoading ? Array.from({ length: featured ? 4 : 6 }, (_, i) => (
            <div className="zen-home-cell zen-home-placeholder" key={i} aria-hidden="true"><div /><span /><span /></div>
          )) : <>
            {Array.from({ length: items.length + (dailyFlow ? 1 : 0) }, (_, position) => {
              const flowAt = dailyFirst ? 0 : Math.min(3, items.length);
              if (dailyFlow && position === flowAt) return <div key="daily-flow" className="zen-home-cell"><Link href="/day-mix" className="zen-home-daily">
                <div className="zen-home-daily-art" aria-hidden="true"><span/><span/><span/><span/></div>
                <div className="zen-home-daily-info"><p className="zen-home-category">Made for You</p><p className="zen-home-daily-title">Your Daily Flow</p><p>Music for your morning, afternoon, evening and night.</p></div>
              </Link></div>;
              const index = dailyFlow && position > flowAt ? position - 1 : position;
              const item = items[index];
              const portrait = dailyFirst && featured && index === 0 && item.artist?.name;
              return <div className="zen-home-cell" key={`${item.id}-${index}`}>
                <MediaCard track={item} index={index} contextTracks={playbackTracks} appearance={featured ? "home-featured" : "home-artwork"} category={categories?.[index]} />
                {portrait && (
                  <div className="zen-home-portrait" aria-hidden="true">
                    <UniversalMediaCover track={{...item.artist, isArtist:true}} />
                  </div>
                )}
              </div>;
            })}
          </>}
        </div>
      </div>
    </section>
  );
}
