import type { CSSProperties } from "react";

/**
 * Apple "liquid glass" tokens — crystal-clear optical glass with real refractions.
 * High transparency and blur allow underlying artwork and content to vividly shine through.
 * Inspired by Flutter player_shell.dart glass morphism design.
 */
export const GLASS_BLUR = "blur(16px) saturate(200%)";

// Crystal-clear liquid glass tint: ultra-thin top specular sheen over transparent smoky body
// Enhanced with Flutter-inspired depth and luminosity
const GLASS_BG =
  "linear-gradient(180deg, rgba(255,255,255,0.10) 0%, rgba(255,255,255,0.02) 100%), rgba(18,18,20,0.18)";

// Specular rim light: crisp top lit edge, subtle lateral highlights, soft inner ambient glow
// Flutter-inspired enhanced rim lighting for depth perception
const GLASS_RIM = [
  "inset 0 1px 0.5px rgba(255,255,255,0.40)",
  "inset 0 -0.5px 0 rgba(255,255,255,0.06)",
  "inset 0.5px 0 0 rgba(255,255,255,0.10)",
  "inset -0.5px 0 0 rgba(255,255,255,0.10)",
  "inset 0 0 14px rgba(255,255,255,0.04)",
].join(", ");

export const GLASS_DROP = "0 10px 32px rgba(0,0,0,0.35), 0 3px 8px rgba(0,0,0,0.20)";

/** Glass without the outer shadow (used where the shadow is drawn by a separate layer) */
export const glassInset: CSSProperties = {
  background: GLASS_BG,
  backdropFilter: GLASS_BLUR,
  WebkitBackdropFilter: GLASS_BLUR,
  boxShadow: GLASS_RIM,
};

/** Full glass surface: material + rim light + drop shadow */
export const glassSurface: CSSProperties = {
  ...glassInset,
  boxShadow: `${GLASS_RIM}, ${GLASS_DROP}`,
};

/** The sliding "lens" behind the active tab — water-drop liquid refraction with Apple Red glow */
export const lensSurface: CSSProperties = {
  background:
    "linear-gradient(180deg, rgba(255,255,255,0.22) 0%, rgba(225,29,72,0.14) 60%, rgba(225,29,72,0.06) 100%)",
  boxShadow:
    "inset 0 1px 0.5px rgba(255,255,255,0.45), inset 0 -0.5px 0 rgba(225,29,72,0.25), 0 2px 10px rgba(0,0,0,0.24)",
};

// Default dark material shared by the floating music controls.
export const mobileChromeSurface: CSSProperties = {
  background: "rgba(12,12,14,.88)",
  backdropFilter: "blur(10px) saturate(115%)",
  WebkitBackdropFilter: "blur(10px) saturate(115%)",
  boxShadow: "inset 0 0 0 1px #ffffff21, 0 6px 20px #0005",
};
