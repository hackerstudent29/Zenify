"use client";

import React, { useEffect, useRef, useState } from "react";

const FALLBACK_COLORS = [
  "#2a2630",
  "#242c30",
  "#2d2825",
  "#262b27",
  "#2b252b",
  "#232732",
  "#2e2526",
  "#232a2c",
];

function seedColor(seed?: string): string {
  if (!seed) return "transparent";
  let h = 0;
  for (let i = 0; i < seed.length; i++) {
    h = (h * 31 + seed.charCodeAt(i)) | 0;
  }
  return FALLBACK_COLORS[Math.abs(h) % FALLBACK_COLORS.length];
}

export interface ViewportLazyProps {
  children: React.ReactNode;
  /** Minimum height reserved before the section/card enters the viewport. */
  minHeight?: number | string;
  /** Optional width reserved for horizontal carousel cards. */
  minWidth?: number | string;
  /** Optional rootMargin (defaults to '0px' so only visible items mount). */
  rootMargin?: string;
  /** Optional color seed or explicit hex for cached-color placeholder. */
  placeholderColor?: string;
  colorSeed?: string;
  className?: string;
  /** Keep mounted once revealed (default true). */
  once?: boolean;
}

/**
 * Mounts heavy sections and cards only when they actually enter the visible
 * viewport. Immediately disconnects the IntersectionObserver once visible so
 * steady-state scrolling overhead stays near zero across mobile, tablet, and desktop.
 */
export const ViewportLazy = React.memo(function ViewportLazy({
  children,
  minHeight = 160,
  minWidth,
  rootMargin = "0px",
  placeholderColor,
  colorSeed,
  className,
  once = true,
}: ViewportLazyProps) {
  const ref = useRef<HTMLDivElement>(null);
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (visible && once) return;
    if (typeof IntersectionObserver === "undefined") {
      setVisible(true);
      return;
    }

    const observer = new IntersectionObserver(
      (entries) => {
        const entry = entries[0];
        if (!entry) return;
        if (entry.isIntersecting) {
          setVisible(true);
          if (once) observer.disconnect();
        } else if (!once) {
          setVisible(false);
        }
      },
      { rootMargin, threshold: 0.01 }
    );

    observer.observe(el);
    return () => observer.disconnect();
  }, [once, rootMargin, visible]);

  if (visible) {
    return (
      <div
        ref={once ? undefined : ref}
        className={className}
        style={{
          contentVisibility: "auto",
          containIntrinsicSize:
            typeof minHeight === "number" ? `auto ${minHeight}px` : undefined,
        }}
      >
        {children}
      </div>
    );
  }

  return (
    <div
      ref={ref}
      className={className}
      aria-hidden="true"
      style={{
        minHeight,
        minWidth,
        backgroundColor: placeholderColor ?? seedColor(colorSeed),
        borderRadius: colorSeed || placeholderColor ? 10 : undefined,
      }}
    />
  );
});
