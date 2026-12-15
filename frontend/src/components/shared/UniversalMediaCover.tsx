"use client";

import { getArtistProfileImage } from "@/lib/utils";
import React, { useState, useRef, useEffect } from "react";
import { Music } from "lucide-react";
import { cn, getMediaUrl, getTrackCover, coverCandidates } from "@/lib/utils";

const APPLE_PLACEHOLDER_COLORS = [
  "#2a2630",
  "#242c30",
  "#2d2825",
  "#262b27",
  "#2b252b",
  "#232732",
  "#2e2526",
  "#232a2c",
];

function getPlaceholderColor(seed: string, palette?: any): string {
  const palColor = palette?.dominant || palette?.vibrant || palette?.darkVibrant;
  if (typeof palColor === "string" && /^#[0-9a-f]{3,8}$/i.test(palColor)) {
    return palColor;
  }
  let h = 0;
  for (let i = 0; i < seed.length; i++) {
    h = (h * 31 + seed.charCodeAt(i)) | 0;
  }
  return APPLE_PLACEHOLDER_COLORS[Math.abs(h) % APPLE_PLACEHOLDER_COLORS.length];
}

function ColoredImage({
  src,
  alt,
  seed,
  palette,
  priority,
  className,
}: {
  src: string;
  alt: string;
  seed: string;
  palette?: any;
  priority?: boolean;
  className?: string;
}) {
  const [loaded, setLoaded] = useState(false);
  const imgRef = useRef<HTMLImageElement>(null);
  const bg = getPlaceholderColor(seed, palette);

  useEffect(() => {
    if (imgRef.current?.complete && imgRef.current.naturalWidth > 0) {
      setLoaded(true);
    } else {
      setLoaded(false);
    }
  }, [src]);

  return (
    <div className="relative w-full h-full overflow-hidden" style={{ backgroundColor: bg }}>
      <img
        ref={imgRef}
        sizes={priority ? undefined : "auto, (max-width: 767px) 45vw, 280px"}
        srcSet={priority ? undefined : coverCandidates(src)}
        src={src}
        alt={alt}
        loading={priority ? "eager" : "lazy"}
        decoding="async"
        fetchPriority={priority ? "high" : "auto"}
        onLoad={() => setLoaded(true)}
        onError={(e) => {
          if (!e.currentTarget.src.endsWith("/logo.png")) {
            e.currentTarget.removeAttribute("srcset");
            e.currentTarget.src = "/logo.png";
          }
          setLoaded(true);
        }}
        className={cn(
          "w-full h-full object-cover transition-opacity duration-300",
          loaded ? "opacity-100" : "opacity-0",
          className
        )}
      />
    </div>
  );
}

export function UniversalMediaCover({ 
  track, 
  className,
  priority = false
}: { 
  track: any; 
  className?: string;
  priority?: boolean;
}) {
  if (!track) {
    return (
      <div className={cn("w-full h-full flex items-center justify-center bg-zinc-800 text-white/10", className)}>
        <Music size={40} />
      </div>
    );
  }

  const mediaTitle = track.title || track.name || "Music Cover";

  if (track.isArtist || track.type === "artist") {
    return (
      <ColoredImage
        src={getArtistProfileImage(track)}
        alt={mediaTitle}
        seed={mediaTitle}
        palette={track.palette}
        priority={priority}
        className={className}
      />
    );
  }

  if (track.coverUrl && track.coverUrl.startsWith("gradient:")) {
    const gradientName = track.coverUrl.replace("gradient:", "");
    const gradientMap: Record<string, string> = {
      mist: "linear-gradient(to bottom right, #e2e8f0, #94a3b8)",
      rose: "linear-gradient(to bottom right, #fecdd3, #fda4af)",
      ocean: "linear-gradient(to bottom right, #bae6fd, #7dd3fc)",
      dusk: "linear-gradient(to bottom right, #c7d2fe, #a5b4fc)",
      sunset: "linear-gradient(to bottom right, #fed7aa, #fdba74)",
      midnight: "linear-gradient(to bottom right, #1e293b, #0f172a)"
    };
    const background = gradientMap[gradientName] || gradientMap.mist;
    return (
      <div className={cn("w-full h-full flex items-center justify-center shadow-inner", className)} style={{ background }}>
        <Music size={40} className="text-black/20" />
      </div>
    );
  }

  const isPlaylist = track.isPlaylist || track.type === "playlist" || (!!track.user && !track.isAlbum && !track.audioUrl && !track.artist);
  if (!isPlaylist && !track.isMood && track.type !== "category") {
    return <ColoredImage src={getTrackCover(track)} alt={mediaTitle} seed={mediaTitle}
      palette={track.palette} priority={priority} className={className} />;
  }
  const mediaImage = [track.coverUrl, track.imageUrl, track.image, track.artwork, track.cover]
    .find(src => typeof src === "string" && src && !/logo\.png|\/albums\/artwork\?/i.test(src));
  if (mediaImage) {
    const isYtImg = typeof mediaImage === 'string' && mediaImage.includes('ytimg.com');
    return (
      <ColoredImage
        src={getMediaUrl(mediaImage, 'image') || '/logo.png'}
        alt={mediaTitle}
        seed={mediaTitle}
        palette={track.palette}
        priority={priority}
        className={cn(isYtImg ? "scale-[1.35]" : "", className)}
      />
    );
  }


  if (isPlaylist) {
    const uniqueCovers: string[] = [];
    
    // 1. From track.covers (homepage formatting)
    if (track.covers && Array.isArray(track.covers)) {
      for (let i = track.covers.length - 1; i >= 0; i--) {
        const c = track.covers[i];
        if (c && !uniqueCovers.includes(c)) {
          uniqueCovers.push(c);
        }
      }
    }
    
    // 2. From track.tracks (playlist API formatting)
    if (track.tracks && Array.isArray(track.tracks) && uniqueCovers.length < 4) {
      for (let i = track.tracks.length - 1; i >= 0; i--) {
        const item = track.tracks[i];
        const cover = getTrackCover(item.track || item);
        if (cover && cover !== '/logo.png' && !uniqueCovers.includes(cover)) {
          uniqueCovers.push(cover);
          if (uniqueCovers.length === 4) break;
        }
      }
    }

    if (uniqueCovers.length >= 4) {
      return (
        <div className={cn("w-full h-full grid grid-cols-2 grid-rows-2", className)}>
          {uniqueCovers.slice(0, 4).map((cover, i) => {
            const isYtImg = cover.includes('ytimg.com');
            return (
              <img 
                key={i} 
                src={getMediaUrl(cover) || '/logo.png'} 
                alt={`${mediaTitle} mosaic cover ${i + 1}`} 
                loading="lazy"
                decoding="async"
                className={cn("w-full h-full object-cover", isYtImg ? "scale-[1.35]" : "")} 
              />
            );
          })}
        </div>
      );
    } else if (uniqueCovers.length > 0) {
      const isYtImg = uniqueCovers[0].includes('ytimg.com');
      return (
        <img 
          src={getMediaUrl(uniqueCovers[0]) || '/logo.png'} 
          alt={mediaTitle} 
          loading={priority ? "eager" : "lazy"}
          decoding="async"
          fetchPriority={priority ? "high" : "auto"}
          onError={(e) => {
            if (!e.currentTarget.src.endsWith('/logo.png')) {
              e.currentTarget.src = '/logo.png';
            }
          }}
          className={cn("w-full h-full object-cover", isYtImg ? "scale-[1.35]" : "")} 
        />
      );
    } else {
      return (
        <div className={cn("w-full h-full flex items-center justify-center bg-zinc-800 text-white/10", className)}>
          <Music size={40} />
        </div>
      );
    }
  }

  return (
    <img
      src={getTrackCover(track)}
      alt={mediaTitle}
      loading={priority ? "eager" : "lazy"}
      decoding="async"
      fetchPriority={priority ? "high" : "auto"}
      onError={(e) => {
        if (!e.currentTarget.src.endsWith('/logo.png')) {
          e.currentTarget.src = '/logo.png';
        }
      }}
      className={cn("w-full h-full object-cover", className)}
    />
  );
}
