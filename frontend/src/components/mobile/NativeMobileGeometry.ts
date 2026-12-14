// Port of Flutter MusicChromeMetrics and _PortraitAudioGeo (logical px).
export const clamp = (v: number, min: number, max: number) => Math.max(min, Math.min(max, v));
export function chromeMetrics(w: number) {
  const dock = clamp(w * .147, 48, 66), mini = clamp(w * .114, 42, 50);
  return { side: clamp(w * .047, 14, 24), dock, mini, art: mini - 12, gap: clamp(w * .017, 5, 8), bottom: 5 + dock + clamp(w * .017, 5, 8) };
}
export function portraitGeometry(w: number, h: number, safeTop=0, safeBottom=0) {
  const scale = clamp(Math.min(w/424,h/932), .72, 1.25);
  const inset = Math.max(w*.076,(w-420)/2,8);
  const toolsBottom = safeBottom+21*scale;
  const transportCenter = h-toolsBottom-22-112*scale;
  const transportH = 90*scale, seekTop = transportCenter-123*scale-25;
  const metaH = Math.max(50,50*scale), metaTop = Math.min(transportCenter-175*scale,seekTop-metaH/2-2)-metaH/2;
  const top = Math.max(safeTop+24*scale,h*.1165);
  const art = Math.max(1,Math.min(w*.888,480,metaTop-top-40*scale));
  return {scale,inset,toolsBottom,transportCenter,transportH,seekTop,metaH,metaTop,top,art,transportW:Math.min(w*.75,340),toolsW:Math.min(w*.486+44,260)};
}
// The shared progress bus drives the dock from the very same spring as the player.
import { motionValue } from "framer-motion";
export const mobileSheetProgress = motionValue(0);
