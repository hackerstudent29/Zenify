"use client";

import { MiniTransport, MiniSpeaker } from "./MiniPlayerIcons";
import { GlobalTooltip } from "@/components/shared/GlobalTooltip";
import { TrackActionsDropdown } from "@/components/shared/TrackActionsDropdown";

import { usePlayerStore } from "@/store/player";
import { useUIStore } from "@/store/ui";
import {
  SFShuffle,
  SFRepeat,
  SFFx,
  SFExpand,
} from "@/components/ui/SwiftUIIcons";
import { cn, cleanTitle, getTrackCover, formatDisplayTitle } from "@/lib/utils";
import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, MotionConfig, type HTMLMotionProps } from "framer-motion";
import * as Slider from "@radix-ui/react-slider";
import { audioEngine } from "@/lib/audio-engine";
import { useRouter } from "next/navigation";
import { ArtistLinks } from "@/components/shared/ArtistLinks";

/* ------------------------------------------------------------------ */
/*  Tokens                                                             */
/* ------------------------------------------------------------------ */
const SPRING = { type: "spring", stiffness: 560, damping: 32, mass: 0.7 } as const;
const SPRING_SOFT = { type: "spring", stiffness: 340, damping: 32, mass: 0.85 } as const;
const SPRING_BOUNCE = { type: "spring", stiffness: 520, damping: 18, mass: 0.7 } as const;
// Apple's ease-out curve. Used for CSS transitions, which run off the React render path.
const EASE = "cubic-bezier(0.32, 0.72, 0, 1)";
const FONT_STACK =
  'var(--font-ui)';

// Song change: details slide out one side and the next song springs in from the other
const SLIDE_SPRING = { type: "spring", stiffness: 320, damping: 32, mass: 0.8 } as const;
const trackSlide = {
  enter: (d: number) => ({ x: d * 46, opacity: 0, scale: 0.97 }),
  center: { x: 0, opacity: 1, scale: 1 },
  exit: (d: number) => ({ x: -d * 46, opacity: 0, scale: 0.97 }),
};

const formatDuration = (s?: number | null) => {
  if (!s || isNaN(s)) return "0:00";
  const mins = Math.floor(s / 60);
  const secs = Math.floor(s % 60);
  return `${mins}:${secs.toString().padStart(2, "0")}`;
};



/* ------------------------------------------------------------------ */
/*  Spring button                                                      */
/* ------------------------------------------------------------------ */
function SpringButton({ className, title, ...props }: HTMLMotionProps<"button">) {
  const btn = (
    <motion.button
      aria-label={title}
      whileTap={{ scale: 0.9 }}
      transition={SPRING}
      className={cn("flex items-center justify-center outline-none cursor-pointer", className)}
      {...props}
    />
  );

  if (title) {
    return (
      <GlobalTooltip content={title} side="top" sideOffset={10}>
        {btn}
      </GlobalTooltip>
    );
  }

  return btn;
}

/* ------------------------------------------------------------------ */
/*  Marquee                                                            */
/*  Long text rests at its default position, then travels forward      */
/*  (right-to-left) only, with a second copy following it, so it       */
/*  lands back on the default position without ever moving in reverse. */
/*  One pass per song. Web Animations API, transform only, so it runs  */
/*  on the compositor thread and never touches React.                  */
/* ------------------------------------------------------------------ */
const GAP = 36; // space between the text and its trailing copy while it travels

function Marquee({
  children,
  rest = 7,
  speed = 42, // px per second
}: {
  children: React.ReactNode;
  rest?: number;
  speed?: number;
}) {
  const boxRef = useRef<HTMLDivElement>(null);
  const copyRef = useRef<HTMLSpanElement>(null);
  const trackRef = useRef<HTMLSpanElement>(null);
  const [distance, setDistance] = useState(0); // 0 = the text fits, nothing to scroll

  useEffect(() => {
    const box = boxRef.current;
    const copy = copyRef.current;
    if (!box || !copy) return;
    const measure = () => {
      setDistance(copy.offsetWidth > box.clientWidth + 1 ? copy.offsetWidth + GAP : 0);
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(box);
    ro.observe(copy);
    return () => ro.disconnect();
  }, []);

  useEffect(() => {
    const track = trackRef.current;
    if (!track || distance <= 0) return;
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) return;

    const move = Math.max(2, distance / speed);
    const total = rest + move;
    const ease = "cubic-bezier(0.45, 0, 0.25, 1)";
    // rest -> glide forward by exactly one text-width + gap. At the end the trailing copy sits
    // exactly where the original started, so the reset to 0 is invisible. No reverse movement.
    const anim = track.animate(
      [
        { transform: "translate3d(0,0,0)", offset: 0, easing: ease },
        { transform: "translate3d(0,0,0)", offset: rest / total, easing: ease },
        { transform: `translate3d(${-distance}px,0,0)`, offset: 1 },
      ],
      { duration: total * 1000, iterations: Infinity }
    );
    return () => anim.cancel();
  }, [distance, rest, speed]);

  const overflowing = distance > 0;
  // Fade ONLY right edge when overflowing. Never fade left edge so the first letter is never clipped or hidden.
  const mask = overflowing
    ? "linear-gradient(90deg, #000 0, #000 calc(100% - 14px), transparent 100%)"
    : undefined;

  return (
    <div
      ref={boxRef}
      className="flex w-full overflow-hidden justify-start text-left pl-0.5"
      style={{ maskImage: mask, WebkitMaskImage: mask }}
    >
      <span
        ref={trackRef}
        className="inline-flex shrink-0 whitespace-nowrap text-left"
        style={{ willChange: overflowing ? "transform" : undefined }}
      >
        <span ref={copyRef} className="inline-flex shrink-0 text-left">
          {children}
        </span>
        {overflowing && (
          <>
            <span className="shrink-0" style={{ width: GAP }} />
            <span aria-hidden className="inline-flex shrink-0 text-left">
              {children}
            </span>
          </>
        )}
      </span>
    </div>
  );
}

/* ------------------------------------------------------------------ */
/*  Seekbar                                                            */
/*  Lives in its own component so the per-tick currentTime updates     */
/*  re-render only this small tree, not the whole player bar.          */
/*  It stays anchored at the bottom of the track area. On hover/drag   */
/*  it gets thicker in place and the times fade in above it.           */
/* ------------------------------------------------------------------ */
function Seekbar({ onActiveChange }: { onActiveChange: (active: boolean) => void }) {
  const currentTime = usePlayerStore((s) => s.currentTime);
  const duration = usePlayerStore((s) => s.duration);
  const setCurrentTime = usePlayerStore((s) => s.setCurrentTime);

  const [localTime, setLocalTime] = useState(currentTime);
  const lastSeekTime = useRef(0);
  const [hover, setHover] = useState(false);
  const [drag, setDrag] = useState(false);
  const active = hover || drag;

  useEffect(() => {
    if (Date.now() - lastSeekTime.current > 400) setLocalTime(currentTime);
  }, [currentTime]);

  useEffect(() => {
    onActiveChange(active);
  }, [active, onActiveChange]);

  // Release the drag even if the pointer lets go outside the slider
  useEffect(() => {
    if (!drag) return;
    const end = () => setDrag(false);
    window.addEventListener("pointerup", end);
    window.addEventListener("pointercancel", end);
    return () => {
      window.removeEventListener("pointerup", end);
      window.removeEventListener("pointercancel", end);
    };
  }, [drag]);

  const performSeek = (targetSec: number) => {
    lastSeekTime.current = Date.now();
    if (!duration || duration <= 0) return;
    const clamped = Math.max(0, Math.min(targetSec, Math.max(0, duration - 1.0)));
    setLocalTime(clamped);
    setCurrentTime(clamped);

    const audio = audioEngine.getActiveAudioElement();
    if (audio) {
      try {
        audio.currentTime = clamped;
        audioEngine.setVolume(usePlayerStore.getState().volume ?? 1);
      } catch (e) {
        console.warn("Seek error:", e);
      }
    }
  };

  const safeMax = duration && duration > 0 ? duration : 1;
  const remaining = Math.max(0, (duration || 0) - localTime);

  const labelStyle = (side: "left" | "right"): React.CSSProperties => ({
    opacity: active ? 1 : 0,
    transform: active ? "translate3d(0,0,0)" : "translate3d(0,5px,0)",
    transition: `opacity 260ms ${EASE}, transform 360ms ${EASE}`,
    [side]: 0,
  });

  return (
    <div
      className="zmini-seekbar"
      onMouseEnter={() => setHover(true)}
      onMouseLeave={() => setHover(false)}
      onPointerDown={() => setDrag(true)}
    >
      <span
        className="absolute bottom-full mb-[1px] text-[11.5px] font-medium tabular-nums text-white/90 pointer-events-none select-none"
        style={labelStyle("left")}
      >
        {formatDuration(localTime)}
      </span>
      <span
        className="absolute bottom-full mb-[1px] text-[11.5px] font-medium tabular-nums text-white/90 pointer-events-none select-none"
        style={labelStyle("right")}
      >
        -{formatDuration(remaining)}
      </span>

      <Slider.Root
        className="slider-root relative flex items-center select-none touch-none w-full h-full cursor-pointer"
        value={[Math.min(localTime, safeMax)]}
        max={safeMax}
        step={0.1}
        onValueChange={(val) => {
          setLocalTime(val[0]);
          lastSeekTime.current = Date.now();
        }}
        onValueCommit={(val) => {
          performSeek(val[0]);
          setDrag(false);
        }}
      >
        <Slider.Track
          className="relative grow rounded-full overflow-hidden"
          style={{
            height: active ? 5 : 1.6,
            background: active ? "rgba(255,255,255,0.28)" : "rgba(255,255,255,0.16)",
            transition: `height 280ms ${EASE}, background-color 220ms ${EASE}`,
          }}
        >
          <div
            className="absolute inset-0 origin-left rounded-full bg-white pointer-events-none"
            style={{
              transform: "scaleX(" + Math.min(1, Math.max(0, localTime / safeMax)) + ")",
              transition: drag ? "none" : "transform 260ms linear",
            }}
          />
        </Slider.Track>
        <Slider.Thumb
          aria-label="Playback position"
          className="block h-px w-px opacity-0 pointer-events-none"
        />
      </Slider.Root>
    </div>
  );
}

function MiniLyricsIcon({ size = 22 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      aria-hidden="true"
    >
      <path
        d="M5.5 3.8h13a3.1 3.1 0 0 1 3.1 3.1v8
        a3.1 3.1 0 0 1-3.1 3.1h-5.8L8 21.4V18H5.5
        a3.1 3.1 0 0 1-3.1-3.1v-8
        a3.1 3.1 0 0 1 3.1-3.1Z"
        stroke="currentColor"
        strokeWidth="1.7"
        strokeLinejoin="round"
      />
      <path
        d="M7.4 8h3.5v3.2c0 2-1.1 3.2-3 3.7
        l-.6-1.2c1.1-.4 1.5-1 1.5-1.8H7.4V8Z
        M13.2 8h3.5v3.2c0 2-1.1 3.2-3 3.7
        l-.6-1.2c1.1-.4 1.5-1 1.5-1.8h-1.4V8Z"
        fill="currentColor"
      />
    </svg>
  );
}

/* ------------------------------------------------------------------ */
/*  Player                                                             */
/* ------------------------------------------------------------------ */
export function PCPlayerBar() {
  const router = useRouter();
  const currentTrack = usePlayerStore((state) => state.currentTrack);
  const isPlaying = usePlayerStore((state) => state.isPlaying);
  const togglePlay = usePlayerStore((state) => state.togglePlay);
  const playNext = usePlayerStore((state) => state.playNext);
  const playPrev = usePlayerStore((state) => state.playPrev);
  const volume = usePlayerStore((state) => state.volume);
  const setVolume = usePlayerStore((state) => state.setVolume);
  const isShuffled = usePlayerStore((state) => state.isShuffled);
  const toggleShuffle = usePlayerStore((state) => state.toggleShuffle);
  const repeatMode = usePlayerStore((state) => state.repeatMode);
  const toggleRepeat = usePlayerStore((state) => state.toggleRepeat);

  // Selectors, so unrelated UI store changes (toasts, page covers...) don't re-render the player
  const setPlayerMinimized = useUIStore((s) => s.setPlayerMinimized);
  const setFullScreenPlayerOpen = useUIStore((s) => s.setFullScreenPlayerOpen);
  const isAudioFxOpen = useUIStore((s) => s.isAudioFxOpen);
  const setAudioFxOpen = useUIStore((s) => s.setAudioFxOpen);
  const isQueueOpen = useUIStore((s) => s.isQueueOpen);
  const setIsQueueOpen = useUIStore((s) => s.setIsQueueOpen);
  const isLyricsOpen = useUIStore((s) => s.isLyricsOpen);
  const setIsLyricsOpen = useUIStore((s) => s.setIsLyricsOpen);

  const transportRef = useRef<HTMLDivElement>(null);
  const [compact, setCompact] = useState(false);
  useEffect(() => {
    const node = transportRef.current;
    if (!node) return;
    const observer = new ResizeObserver(() => setCompact(node.clientWidth < 120));
    observer.observe(node);
    return () => observer.disconnect();
  }, [!!currentTrack]);

  const dirRef = useRef(1);

  // Seekbar hover/drag: blurs the track info behind it
  const [scrubActive, setScrubActive] = useState(false);

  // Volume: hover or drag expands a slider pill over the right-hand buttons
  const [isVolHover, setIsVolHover] = useState(false);
  const [isVolDrag, setIsVolDrag] = useState(false);
  const [isVolFocus, setIsVolFocus] = useState(false);
  const volExpanded = isVolHover || isVolDrag || isVolFocus;

  useEffect(() => {
    if (!isVolDrag) return;
    const end = () => setIsVolDrag(false);
    window.addEventListener("pointerup", end);
    window.addEventListener("pointercancel", end);
    return () => {
      window.removeEventListener("pointerup", end);
      window.removeEventListener("pointercancel", end);
    };
  }, [isVolDrag]);



  const handleHidePlayer = (e: React.MouseEvent) => {
    const target = e.target as HTMLElement;
    const interactive =
      target.closest("button") ||
      target.closest('[role="slider"]') ||
      target.closest("a") ||
      target.closest(".slider-root");
    if (interactive) return;
    setPlayerMinimized(true);
  };

  const openFullScreen = () => {
    setFullScreenPlayerOpen(true);
    setPlayerMinimized(false);
  };

  // +1 = next (new song enters from the right), -1 = previous (enters from the left)
  const handleNext = () => {
    dirRef.current = 1;
    playNext(true);
  };
  const handlePrev = () => {
    dirRef.current = -1;
    playPrev();
  };
  useEffect(() => {
    // after every song change go back to the default direction (auto-advance = next)
    dirRef.current = 1;
  }, [currentTrack?.id]);

  return (
    <MotionConfig reducedMotion="user">
      <AnimatePresence>
        {currentTrack && (
          <motion.div
            key="pc-player-bar"
            className="zmini-player"
            initial={{ opacity: 0, scale: 0.98 }}
            animate={{ opacity: 1, scale: 1 }}
            exit={{ opacity: 0, scale: 0.98 }}
            transition={{
              scale: SPRING_SOFT,
              opacity: { duration: 0.2 },
            }}
            onClick={handleHidePlayer}
          >
            {/* LEFT — Playback controls */}
            <div
              className="zmini-transport" ref={transportRef}
              onClick={(e) => e.stopPropagation()}
            >
              <SpringButton
                title="Shuffle"
                aria-label="Shuffle"
                aria-pressed={isShuffled}
                onClick={toggleShuffle}
                className={cn(
                  "zmini-button zmini-secondary",
                  isShuffled && "zmini-active"
                )}
              >
                <MiniTransport action="shuffle" />
              </SpringButton>

              <SpringButton
                title="Previous"
                onClick={handlePrev}
                className="zmini-button"
              >
                <MiniTransport action="previous" />
              </SpringButton>

              <SpringButton
                title={isPlaying ? "Pause" : "Play"}
                onClick={togglePlay}
                className="zmini-button zmini-play"
              >
                <AnimatePresence
                  mode="popLayout"
                  initial={false}
                >
                  <motion.span
                    key={isPlaying ? "pause" : "play"}
                    className="absolute flex items-center justify-center"
                    initial={{ scale: 0.82, opacity: 0 }}
                    animate={{ scale: 1, opacity: 1 }}
                    exit={{ scale: 0.82, opacity: 0 }}
                    transition={SPRING}
                  >
                    {isPlaying ? (
                      <MiniTransport action="pause" />
                    ) : (
                      <MiniTransport action="play" />
                    )}
                  </motion.span>
                </AnimatePresence>
              </SpringButton>

              <SpringButton
                title="Next"
                onClick={handleNext}
                className="zmini-button"
              >
                <MiniTransport action="next" />
              </SpringButton>

              <SpringButton
                title={`Repeat: ${repeatMode}`}
                onClick={toggleRepeat}
                className={cn(
                  "zmini-button zmini-secondary relative",
                  repeatMode !== "off" && "zmini-active"
                )}
              >
                <MiniTransport action="repeat" />

                {(repeatMode === "one" ||
                  repeatMode === "two") && (
                  <span className="zmini-repeat-count">
                    {repeatMode === "one" ? "1" : "2"}
                  </span>
                )}
              </SpringButton>
            </div>

            {/* CENTRE — Artwork, metadata and seekbar */}
            <div
              className="zmini-track" data-scrubbing={scrubActive}
              onClick={(e) => e.stopPropagation()}
            >
              <div
                className="zmini-info"
              >
                <AnimatePresence
                  mode="popLayout"
                  initial={false}
                  custom={dirRef.current}
                >
                  <motion.div
                    key={currentTrack.id}
                    custom={dirRef.current}
                    variants={trackSlide}
                    initial="enter"
                    animate="center"
                    exit="exit"
                    transition={{
                      x: SLIDE_SPRING,
                      scale: SLIDE_SPRING,
                      opacity: { duration: 0.24 },
                    }}
                    className="zmini-track-content"
                  >
                    <motion.button
                      onClick={openFullScreen}
                      whileTap={{ scale: 0.94 }}
                      transition={SPRING}
                      title="Open full screen player"
                      className="zmini-artwork group/art"
                    >
                      <img
                        src={getTrackCover(currentTrack)}
                        alt="Album artwork"
                        draggable={false}
                      />

                      <span className="zmini-artwork-overlay">
                        <SFExpand size={19} />
                      </span>
                    </motion.button>

                    <div className="zmini-metadata">
                      <Marquee>
                        <span
                          className="zmini-title"
                          onClick={(e) => {
                            e.stopPropagation();
                            router.push(
                              `/track/${currentTrack.id}`
                            );
                          }}
                        >
                          {formatDisplayTitle(
                            cleanTitle(currentTrack.title)
                          )}
                          {"explicit" in currentTrack && currentTrack.explicit === true &&
                            <span className="zmini-explicit" aria-label="Explicit">E</span>}
                        </span>
                      </Marquee>

                      <Marquee>
                        <span className="zmini-artist">
                          <ArtistLinks
                            track={currentTrack}
                            maxArtists={8}
                            showRoles={false}
                            linkClassName="hover:underline"
                          />

                          {currentTrack.album?.title && (
                            <span>
                              {" — "}
                              {currentTrack.album.title}
                            </span>
                          )}
                        </span>
                      </Marquee>
                    </div>
                  </motion.div>
                </AnimatePresence>
              </div>

              {/* Apple-style three-dot menu */}
              <div className="zmini-menu">
                <TrackActionsDropdown
                  track={currentTrack}
                  context="player"
                  align="start"
                  side="top"
                  glass
                  size={21}
                  triggerClassName="zmini-button zmini-more"
                  extraItems={[
                    {
                      id: "mini-studio-fx",
                      label: "Studio FX",
                      icon: <SFFx size={18} />,
                      onClick: () =>
                        setAudioFxOpen(!isAudioFxOpen),
                    },
                    ...(compact ? [{
                      id: "mini-shuffle",
                      label: isShuffled
                        ? "Turn Shuffle Off"
                        : "Turn Shuffle On",
                      icon: <SFShuffle size={18} />,
                      onClick: toggleShuffle,
                    },
                    {
                      id: "mini-repeat",
                      label: `Repeat: ${repeatMode}`,
                      icon: <SFRepeat size={18} />,
                      onClick: toggleRepeat,
                    }] : []),
                  ]}
                />
              </div>

              <Seekbar onActiveChange={setScrubActive} />
            </div>

            {/* RIGHT — Lyrics, queue and volume */}
            <div
              className="zmini-right"
              onClick={(e) => e.stopPropagation()}
            >
              <div
                className="zmini-right-actions"
                style={{
                  opacity: volExpanded ? 0 : 1,
                  transform: volExpanded
                    ? "translateX(-5px) scale(0.95)"
                    : "translateX(0) scale(1)",
                  pointerEvents: volExpanded
                    ? "none"
                    : "auto",
                }}
              >
                <SpringButton
                  id="tour-lyrics"
                  data-tour="lyrics"
                  title="Lyrics"
                  aria-pressed={isLyricsOpen}
                  onClick={() =>
                    setIsLyricsOpen(!isLyricsOpen)
                  }
                  className={cn(
                    "zmini-button",
                    isLyricsOpen && "zmini-selected"
                  )}
                >
                  <MiniLyricsIcon size={17} />
                </SpringButton>

                <SpringButton
                  title="Playing Next"
                  aria-pressed={isQueueOpen}
                  onClick={() =>
                    setIsQueueOpen(!isQueueOpen)
                  }
                  className={cn(
                    "zmini-button",
                    isQueueOpen && "zmini-selected"
                  )}
                >
                  <MiniTransport action="queue" />
                </SpringButton>
              </div>

              {/* Expandable volume control */}
              <div
                className={cn(
                  "zmini-volume",
                  volExpanded && "zmini-volume-expanded"
                )}
                onMouseEnter={() => setIsVolHover(true)}
                onMouseLeave={() => setIsVolHover(false)}
                onFocus={() => setIsVolFocus(true)}
                onBlur={(e) => {
                  if (!e.currentTarget.contains(e.relatedTarget)) {
                    setIsVolFocus(false);
                  }
                }}
              >
                <div
                  className="zmini-volume-slider"
                  style={{
                    opacity: volExpanded ? 1 : 0,
                    pointerEvents: volExpanded
                      ? "auto"
                      : "none",
                    visibility: volExpanded
                      ? "visible"
                      : "hidden",
                  }}
                >
                  <Slider.Root
                    className="relative flex items-center
                               w-full h-7 touch-none
                               select-none cursor-pointer"
                    value={[volume * 100]}
                    max={100}
                    step={1}
                    onValueChange={([v]) =>
                      setVolume(v / 100)
                    }
                    onPointerDown={() => setIsVolDrag(true)}
                  >
                    <Slider.Track
                      className="relative grow h-[4px]
                                 rounded-full bg-white/25"
                    >
                      <Slider.Range
                        className="absolute h-full
                                   rounded-full bg-white"
                      />
                    </Slider.Track>

                    <Slider.Thumb
                      aria-label="Volume"
                      className="block w-[11px] h-[11px]
                                 rounded-full bg-white
                                 outline-none shadow-md"
                    />
                  </Slider.Root>
                </div>

                <SpringButton
                  title={volume === 0 ? "Unmute" : "Mute"}
                  onClick={() =>
                    setVolume(volume === 0 ? 0.8 : 0)
                  }
                  className="zmini-button zmini-volume-button"
                >
                  <MiniSpeaker volume={volume} />
                </SpringButton>
              </div>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </MotionConfig>
  );
}
