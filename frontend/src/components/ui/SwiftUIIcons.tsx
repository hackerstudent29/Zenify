import React from "react";

export interface IconProps extends React.SVGProps<SVGSVGElement> {
  size?: number | string;
  className?: string;
  fill?: string;
}

/**
 * Apple Music Swift UI (SF Symbols) Play Icon: `play.fill`
 */
export function SwiftUIPlay({ size = 20, className = "", fill = "currentColor", ...props }: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      className={className}
      {...props}
    >
      <path d="M5.4 4.95c0-1.08 1.18-1.74 2.1-1.18l12.2 7.05c.92.53.92 1.83 0 2.36L7.5 20.23c-.92.56-2.1-.1-2.1-1.18V4.95z" />
    </svg>
  );
}
export const SFPlay = SwiftUIPlay;

/**
 * Apple Music Swift UI (SF Symbols) Pause Icon: `pause.fill`
 */
export function SwiftUIPause({ size = 20, className = "", fill = "currentColor", ...props }: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      className={className}
      {...props}
    >
      <rect x="5" y="3.8" width="5.2" height="16.4" rx="1.8" />
      <rect x="13.8" y="3.8" width="5.2" height="16.4" rx="1.8" />
    </svg>
  );
}
export const SFPause = SwiftUIPause;

/**
 * Apple Music Swift UI (SF Symbols) Forward / Next Track: `forward.fill`
 */
export function SwiftUIForward({ size = 20, className = "", fill = "currentColor", ...props }: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      className={className}
      {...props}
    >
      <path d="M4.65 5.518a1.2 1.2 0 0 0-1.85 1.025v10.914a1.2 1.2 0 0 0 1.85 1.025l8.15-5.457a1.2 1.2 0 0 0 0-2.05L4.65 5.518zm8.5 0a1.2 1.2 0 0 0-1.85 1.025v10.914a1.2 1.2 0 0 0 1.85 1.025l8.15-5.457a1.2 1.2 0 0 0 0-2.05l-8.15-5.457z" />
    </svg>
  );
}
export const SFForward = SwiftUIForward;

/**
 * Apple Music Swift UI (SF Symbols) Backward / Previous Track: `backward.fill`
 */
export function SwiftUIBackward({ size = 20, className = "", fill = "currentColor", ...props }: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      className={className}
      {...props}
    >
      <path d="M19.35 18.482a1.2 1.2 0 0 0 1.85-1.025V6.543a1.2 1.2 0 0 0-1.85-1.025l-8.15 5.457a1.2 1.2 0 0 0 0 2.05l8.15 5.457zm-8.5 0a1.2 1.2 0 0 0 1.85-1.025V6.543a1.2 1.2 0 0 0-1.85-1.025l-8.15 5.457a1.2 1.2 0 0 0 0 2.05l8.15 5.457z" />
    </svg>
  );
}
export const SFBackward = SwiftUIBackward;

/**
 * Apple Music Swift UI (SF Symbols) Shuffle: `shuffle`
 */
export function SwiftUIShuffle({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      className={className}
      {...props}
    >
      <path
        d="M3 7.2h2.8c1.9 0 3.2.8 4.4 2.4l3.6 4.8c1.2 1.6 2.5 2.4 4.4 2.4H19"
        stroke={stroke}
        strokeWidth={2}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <path
        d="M3 16.8h2.8c1.9 0 3.2-.8 4.4-2.4l3.6-4.8c1.2-1.6 2.5-2.4 4.4-2.4H19"
        stroke={stroke}
        strokeWidth={2}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <path d="M17.2 4.3L21.3 7.2l-4.1 2.9V4.3z" fill={stroke} />
      <path d="M17.2 13.9L21.3 16.8l-4.1 2.9v-5.8z" fill={stroke} />
    </svg>
  );
}
export const SFShuffle = SwiftUIShuffle;

/**
 * Apple Music Swift UI (SF Symbols) Repeat Loop: `repeat`
 */
export function SwiftUIRepeat({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M4 11v-1a3 3 0 0 1 3-3h12.2" />
      <path d="M16.4 4.4L19.4 7l-3 2.6" />
      <path d="M20 13v1a3 3 0 0 1-3 3H4.8" />
      <path d="M7.6 14.4L4.6 17l3 2.6" />
    </svg>
  );
}
export const SFRepeat = SwiftUIRepeat;

/**
 * Apple Music Swift UI (SF Symbols) Repeat One: `repeat.1`
 */
export function SwiftUIRepeatOne({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M4 11v-1a3 3 0 0 1 3-3h12.2" />
      <path d="M16.4 4.4L19.4 7l-3 2.6" />
      <path d="M20 13v1a3 3 0 0 1-3 3H4.8" />
      <path d="M7.6 14.4L4.6 17l3 2.6" />
      <path d="M11 10.5h1.5v4" strokeWidth="2" />
    </svg>
  );
}
export const SFRepeatOne = SwiftUIRepeatOne;

/**
 * Apple Music Swift UI (SF Symbols) Queue: `music.note.list`
 */
export function SwiftUIQueue({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <line x1="8" y1="6" x2="21" y2="6" />
      <line x1="8" y1="12" x2="21" y2="12" />
      <line x1="8" y1="18" x2="21" y2="18" />
      <path d="M3 6h.01" strokeWidth="3" />
      <path d="M3 12h.01" strokeWidth="3" />
      <path d="M3 18h.01" strokeWidth="3" />
    </svg>
  );
}
export const SFQueue = SwiftUIQueue;

/**
 * Apple Music Swift UI (SF Symbols) Lyrics: `quote.bubble`
 */
export function SwiftUILyrics({ size = 20, filled = false, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string; filled?: boolean }) {
  const maskId = React.useId();
  if (filled) {
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" fill={stroke} className={className} {...props}>
        <defs>
          <mask id={maskId}>
            <rect width="24" height="24" fill="white" />
            <path
              d="M7.4 8h3.5v3.2c0 2-1.1 3.2-3 3.7l-.6-1.2c1.1-.4 1.5-1 1.5-1.8H7.4V8Zm5.8 0h3.5v3.2c0 2-1.1 3.2-3 3.7l-.6-1.2c1.1-.4 1.5-1 1.5-1.8h-1.4V8Z"
              fill="black"
            />
          </mask>
        </defs>
        <path
          d="M5.5 3.8h13a3.1 3.1 0 0 1 3.1 3.1v8a3.1 3.1 0 0 1-3.1 3.1h-5.8L8 21.4V18H5.5a3.1 3.1 0 0 1-3.1-3.1v-8a3.1 3.1 0 0 1 3.1-3.1Z"
          mask={`url(#${maskId})`}
        />
      </svg>
    );
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" className={className} {...props}>
      <path
        d="M5.5 3.8h13a3.1 3.1 0 0 1 3.1 3.1v8a3.1 3.1 0 0 1-3.1 3.1h-5.8L8 21.4V18H5.5a3.1 3.1 0 0 1-3.1-3.1v-8a3.1 3.1 0 0 1 3.1-3.1Z"
        stroke={stroke}
        strokeWidth={1.9}
        strokeLinejoin="round"
      />
      <path
        d="M7.4 8h3.5v3.2c0 2-1.1 3.2-3 3.7l-.6-1.2c1.1-.4 1.5-1 1.5-1.8H7.4V8Zm5.8 0h3.5v3.2c0 2-1.1 3.2-3 3.7l-.6-1.2c1.1-.4 1.5-1 1.5-1.8h-1.4V8Z"
        fill={stroke}
      />
    </svg>
  );
}
export const SFLyrics = SwiftUILyrics;

/**
 * Apple Music Swift UI (SF Symbols) Studio FX / Equalizer / Sliders: `slider.horizontal.3`
 */
export function SwiftUIFx({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2}
      strokeLinecap="round"
      className={className}
      {...props}
    >
      <path d="M4 7h9M17 7h3M4 17h3M11 17h9" />
      <circle cx="15" cy="7" r="2" />
      <circle cx="9" cy="17" r="2" />
    </svg>
  );
}
export const SFFx = SwiftUIFx;

/**
 * Apple Music Swift UI (SF Symbols) Speaker / Volume: `speaker.wave.2.fill`
 */
export function SwiftUISpeaker({
  size = 20,
  level = 1,
  className = "",
  stroke = "currentColor",
  fill = "currentColor",
  ...props
}: IconProps & { level?: number; stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z" fill={fill} />
      {level === 0 ? (
        <path d="M16 9.5l5 5M21 9.5l-5 5" />
      ) : (
        <>
          <path d="M15.5 9a4 4 0 0 1 0 6" />
          {level > 0.5 && <path d="M18.2 6.5a8 8 0 0 1 0 11" />}
        </>
      )}
    </svg>
  );
}
export const SFSpeaker = SwiftUISpeaker;

/**
 * Apple Music Swift UI (SF Symbols) Expand / Fullscreen: `arrow.up.left.and.arrow.down.right`
 */
export function SwiftUIExpand({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M14 4h6v6M10 20H4v-6M20 4l-7 7M4 20l7-7" />
    </svg>
  );
}
export const SFExpand = SwiftUIExpand;

/**
 * Apple Music Swift UI (SF Symbols) Info: `info.circle`
 */
export function SwiftUIInfo({ size = 20, className = "", stroke = "currentColor", ...props }: IconProps & { stroke?: string }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={stroke}
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <circle cx="12" cy="12" r="10" />
      <line x1="12" y1="16" x2="12" y2="12" />
      <line x1="12" y1="8" x2="12.01" y2="8" strokeWidth={2.5} />
    </svg>
  );
}
export const SFInfo = SwiftUIInfo;

/**
 * Apple Music Swift UI More Options: `ellipsis`
 */
export function SwiftUIEllipsis({ size = 20, className = "", fill = "currentColor", ...props }: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      className={className}
      {...props}
    >
      <circle cx="5" cy="12" r="2" />
      <circle cx="12" cy="12" r="2" />
      <circle cx="19" cy="12" r="2" />
    </svg>
  );
}
export const SFEllipsis = SwiftUIEllipsis;

/**
 * Apple Music Swift UI (SF Symbols) Heart: `heart` / `heart.fill`
 * Universal heart symbol used across the global player and everywhere in Zenify.
 */
export function SwiftUIHeart({
  size = 20,
  filled,
  className = "",
  fill,
  stroke = "currentColor",
  strokeWidth = 2,
  ...props
}: IconProps & { filled?: boolean; stroke?: string; strokeWidth?: number }) {
  const isFilled = filled !== undefined ? filled : (fill && fill !== "none") || (className && className.includes("fill-"));
  const finalFill = isFilled ? (fill && fill !== "none" ? fill : "currentColor") : (fill || "none");
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={finalFill}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M12 21s-7-4.35-9.5-9C.9 8.6 2.6 4.5 6.5 4.5c2.1 0 3.9 1.1 5.5 3.2 1.6-2.1 3.4-3.2 5.5-3.2 3.9 0 5.6 4.1 4 7.5-2.5 4.65-9.5 9-9.5 9z" />
    </svg>
  );
}
export const SFHeart = SwiftUIHeart;

/**
 * Apple Music Swift UI (SF Symbols) Home: `house.fill` / `house`
 */
export function SwiftUIHome({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M3 10.5L12 3l9 7.5V20a1.5 1.5 0 0 1-1.5 1.5h-4.5a1 1 0 0 1-1-1v-4.5a1 1 0 0 0-1-1h-2a1 1 0 0 0-1 1V20a1 1 0 0 1-1 1H4.5A1.5 1.5 0 0 1 3 20v-9.5z" />
    </svg>
  );
}
export const SFHome = SwiftUIHome;

/**
 * Apple Music Swift UI (SF Symbols) Discover / Safari: `safari` / `compass`
 */
export function SwiftUICompass({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <circle cx="12" cy="12" r="9.5" />
      <polygon
        points="15.8 8.2 13.5 13.5 8.2 15.8 10.5 10.5 15.8 8.2"
        fill={fill !== "none" ? fill : "currentColor"}
        fillOpacity={fillOpacity !== undefined ? fillOpacity : 0.3}
      />
    </svg>
  );
}
export const SFCompass = SwiftUICompass;

/**
 * Apple Music Swift UI (SF Symbols) Playlists: `music.note.list`
 */
export function SwiftUIPlaylists({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <line x1="3" y1="6" x2="13" y2="6" />
      <line x1="3" y1="12" x2="10" y2="12" />
      <line x1="3" y1="18" x2="10" y2="18" />
      <path d="M16 17a2.5 2.5 0 1 0-2.5-2.5" />
      <path d="M16 14.5V4a1 1 0 0 1 1-1h3" />
    </svg>
  );
}
export const SFPlaylists = SwiftUIPlaylists;

/**
 * Apple Music Swift UI (SF Symbols) Artists: `person.2.fill` / `person.crop.circle`
 * Distinctive multi-artist / musician avatar silhouette replacing generic microphone.
 */
export function SwiftUIArtist({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <circle cx="9" cy="7.5" r="3.75" />
      <path d="M2.5 19.5c0-3.6 2.9-6.5 6.5-6.5s6.5 2.9 6.5 6.5" />
      <path d="M15.5 4.5a3.75 3.75 0 0 1 0 7" />
      <path d="M21.5 19.5c0-3.1-2.2-5.6-5.2-6.2" />
    </svg>
  );
}
export const SFArtist = SwiftUIArtist;

/**
 * Apple Music Swift UI (SF Symbols) Device / Storage: `internaldrive`
 */
export function SwiftUIDevice({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <rect x="3" y="5" width="18" height="14" rx="2.5" />
      <line x1="7" y1="15" x2="7.01" y2="15" strokeWidth={2.5} />
      <line x1="16" y1="15" x2="18" y2="15" />
    </svg>
  );
}
export const SFDevice = SwiftUIDevice;

/**
 * Apple Music Swift UI (SF Symbols) Settings: `gearshape.fill`
 */
export function SwiftUISettings({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z" />
      <circle cx="12" cy="12" r="3" />
    </svg>
  );
}
export const SFSettings = SwiftUISettings;

/**
 * Apple Music Swift UI (SF Symbols) Shield / Admin: `shield.checkered`
 */
export function SwiftUIAdmin({
  size = 20,
  className = "",
  fill = "none",
  fillOpacity,
  stroke = "currentColor",
  strokeWidth = 1.8,
  ...props
}: IconProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={fill}
      fillOpacity={fillOpacity}
      stroke={stroke}
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
      <path d="M9 12l2 2 4-4" />
    </svg>
  );
}
export const SFAdmin = SwiftUIAdmin;

/**
 * Authentic Apple Music Dock SF Symbols
 */
export function SFAppleHome({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  if (filled) {
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
        <path d="M12.7 2.37a1 1 0 0 0-1.4 0l-8.5 7.73a1 1 0 0 0-.3.74V19a2 2 0 0 0 2 2h4.5a1 1 0 0 0 1-1v-4.5a1 1 0 0 1 1-1h1a1 1 0 0 1 1 1V20a1 1 0 0 0 1 1H19a2 2 0 0 0 2-2v-8.16a1 1 0 0 0-.3-.74l-8-7.73z" />
      </svg>
    );
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M3 10.5L12 3l9 7.5V19a2 2 0 0 1-2 2h-4.5a1 1 0 0 1-1-1v-4.5a1 1 0 0 0-1-1h-1a1 1 0 0 0-1 1V20a1 1 0 0 1-1 1H5a2 2 0 0 1-2-2v-8.5z" />
    </svg>
  );
}

export function SFAppleGrid({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth={filled ? 0 : 2} className={className} {...props}>
      <rect x="3.75" y="3.75" width="7" height="7" rx="2" />
      <rect x="13.25" y="3.75" width="7" height="7" rx="2" />
      <rect x="3.75" y="13.25" width="7" height="7" rx="2" />
      <rect x="13.25" y="13.25" width="7" height="7" rx="2" />
    </svg>
  );
}

export function SFAppleLibrary({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  if (filled) {
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" fill="none" className={className} {...props}>
        <path d="M7 3.5h10M5.5 5.5h13" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" />
        <rect x="3.5" y="7.5" width="17" height="13.5" rx="3.5" fill="currentColor" />
        <path d="M11.5 15.75a1.75 1.75 0 1 1-1.5-1.73v-3.77a.75.75 0 0 1 .75-.75h3a.75.75 0 0 1 .75.75v1.25a.75.75 0 0 1-.75.75h-2.25v3.5z" fill="white" />
      </svg>
    );
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M7 3.5h10M5.5 5.5h13" strokeWidth={1.8} />
      <rect x="3.5" y="7.5" width="17" height="13.5" rx="3.5" />
      <circle cx="10" cy="16" r="1.5" fill="currentColor" stroke="none" />
      <path d="M11.5 16v-4.5a.5.5 0 0 1 .5-.5h2" strokeWidth={1.8} />
    </svg>
  );
}

export function SFAppleRadio({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={2.2}
      strokeLinecap="round"
      strokeLinejoin="round"
      className={className}
      {...props}
    >
      <circle cx="12" cy="12" r={filled ? 2.5 : 2} fill="currentColor" stroke="none" />
      <path d="M8.5 8.5a5 5 0 0 0 0 7" />
      <path d="M15.5 8.5a5 5 0 0 1 0 7" />
      <path d="M5.5 5.5a9.2 9.2 0 0 0 0 13" />
      <path d="M18.5 5.5a9.2 9.2 0 0 1 0 13" />
    </svg>
  );
}

export function SFAppleSearch({ size = 24, className = "", strokeWidth = 2.4, ...props }: IconProps & { strokeWidth?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={strokeWidth} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <circle cx="10.8" cy="10.8" r="6.8" />
      <path d="M15.8 15.8L21 21" />
    </svg>
  );
}

export function SwiftUITogether({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  if (filled) {
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
        <path d="M15.5 13.5a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zm-7 0a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zm7 1.5c-2.33 0-7 1.17-7 3.5V20h14v-1.5c0-2.33-4.67-3.5-7-3.5zm-7 .5c-.29 0-.62.02-.97.06A4.57 4.57 0 0 0 6 18.5V20H1v-1.5c0-2.33 4.67-3.5 7-3.5.17 0 .34 0 .5.01z" />
      </svg>
    );
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
      <circle cx="9" cy="7" r="4" />
      <path d="M22 21v-2a4 4 0 0 0-3-3.87" />
      <path d="M16 3.13a4 4 0 0 1 0 7.75" />
    </svg>
  );
}

export function SFAppleBlend({ size = 24, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth={filled ? 0 : 2} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M12 3l1.8 4.2L18 9l-4.2 1.8L12 15l-1.8-4.2L6 9l4.2-1.8L12 3z" />
      <path d="M19 16l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9.9-2.1z" />
    </svg>
  );
}

export function SFAppleHistory({ size = 24, className = "", ...props }: IconProps) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8" />
      <path d="M3 3v5h5" />
      <path d="M12 7v5l3 3" />
    </svg>
  );
}

export function SFStar({ size = 18, filled = false, className = "", ...props }: IconProps & { filled?: boolean }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth={filled ? 0 : 1.9} strokeLinecap="round" strokeLinejoin="round" className={className} {...props}>
      <path d="M12 2.75l2.74 5.56 6.13.89-4.44 4.32 1.05 6.11L12 16.75l-5.48 2.88 1.05-6.11-4.44-4.32 6.13-.89L12 2.75z" />
    </svg>
  );
}

/* Native Zenify Mobile App Dock Glyphs (exact apple_glass.dart / reference_music_dock.dart geometry) */
export function MobileHomeIcon({ size = 20, className = "", fill: _f, fillOpacity: _fo, strokeWidth: _sw, ...props }: IconProps & { fillOpacity?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
      <path fillRule="evenodd" d="M3.07 12Q3.07 11.73 3.5 11.35L11.45 4.82Q12 4.37 12.55 4.82L20.5 11.35Q20.93 11.73 20.93 12V21.65Q20.93 22.8 19.78 22.8H4.22Q3.07 22.8 3.07 21.65ZM9.33 22.8V16.27Q9.33 15.87 9.73 15.87H14.28Q14.68 15.87 14.68 16.27V22.8Z" />
    </svg>
  );
}

export function MobileNewIcon({ size = 20, className = "", fill: _f, fillOpacity: _fo, strokeWidth: _sw, ...props }: IconProps & { fillOpacity?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
      {[3.8, 12.7].flatMap((x) =>
        [5.15, 14.1].map((y) => (
          <rect key={`${x}-${y}`} x={x} y={y} width="7.5" height="7.5" rx="1.67" />
        ))
      )}
    </svg>
  );
}

export function MobileRadioIcon({ size = 20, className = "", fill: _f, fillOpacity: _fo, strokeWidth: _sw, ...props }: IconProps & { fillOpacity?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
      <circle cx="12" cy="13.149" r="1.577" />
      {[4.204, 7.399, 10.662].flatMap((r) =>
        [0, Math.PI].map((a) => {
          const h = (45.7 * Math.PI) / 180;
          return (
            <path
              key={`${r}-${a}`}
              d={`M${12 + r * Math.cos(a - h)} ${13.149 + r * Math.sin(a - h)} A${r} ${r} 0 0 1 ${12 + r * Math.cos(a + h)} ${13.149 + r * Math.sin(a + h)}`}
              stroke="currentColor"
              strokeWidth="1.618"
              strokeLinecap="round"
              fill="none"
            />
          );
        })
      )}
    </svg>
  );
}

export function MobileLibraryIcon({ size = 20, className = "", fill: _f, fillOpacity: _fo, strokeWidth: _sw, ...props }: IconProps & { fillOpacity?: number }) {
  const maskId = React.useId();
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" className={className} {...props}>
      <defs>
        <mask id={maskId}>
          <rect width="24" height="24" fill="white" />
          <g fill="black">
            <path d="M9.87 11.35L14.82 9.85V12.2L14.08 12.46L10.58 13.62Z" />
            <rect x="9.87" y="11.35" width=".71" height="6.44" />
            <rect x="14.08" y="10.2" width=".74" height="6.19" />
            <ellipse cx="9.21" cy="18.05" rx="1.45" ry="1.1" transform="rotate(-30 9.21 18.05)" />
            <ellipse cx="13.45" cy="16.65" rx="1.45" ry="1.1" transform="rotate(-30 13.45 16.65)" />
          </g>
        </mask>
      </defs>
      <rect x="8.17" y="2" width="7.64" height="1.08" rx=".8" />
      <rect x="6.43" y="4.24" width="11.14" height="1.39" rx="1" />
      <rect x="4.54" y="6.91" width="14.92" height="15.09" rx="2.55" mask={`url(#${maskId})`} />
    </svg>
  );
}

export function MobileSearchIcon({ size = 20, className = "", fill: _f, fillOpacity: _fo, strokeWidth: _sw, ...props }: IconProps & { fillOpacity?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" className={className} {...props}>
      <circle cx="10.454" cy="11.547" r="6.019" stroke="currentColor" strokeWidth="1.555" />
      <path d="M15.118 16.212L19.242 20.336" stroke="currentColor" strokeWidth="2.319" strokeLinecap="round" />
    </svg>
  );
}


