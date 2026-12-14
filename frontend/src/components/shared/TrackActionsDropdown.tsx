import { likedTrackIdsFor } from "@/lib/likedTrackIds";
import { Sparkles } from "lucide-react";
import { useSleepTimerStore } from '@/store/sleepTimerStore';
"use client";

/**
 * TrackActionsDropdown — compact Apple Music style menu with in-place drill-down.
 *
 *  • small, compact rows (32px desktop / 44px phone), ~184px wide
 *  • rows with more options (Go to ▸, Share ▸, Admin ▸) open a sub-menu IN THE SAME
 *    PANEL: the content slides, the panel height springs to fit, a back row returns
 *  • result states on the rows that need them: Plays next · Added to queue · Liked ·
 *    Link copied · Playing · Shuffling  (icon + label swap with spring physics)
 *  • lighter glass: less blur, more transparency, so the page behind shows through
 *  • phones (< 640px): same views in a floating bottom sheet (drag to dismiss)
 *
 * Public props are unchanged, so existing callers keep working.
 */

import React, {
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import { createPortal } from "react-dom";
import {
  AnimatePresence,
  motion,
  useDragControls,
  useReducedMotion,
  type DragControls,
  type Variants,
} from "framer-motion";
import {
  Download,
  User,
  Music,
  Mic,
  RefreshCw,
  ListMusic,
  ScrollText,
  Share2,
  Moon,
  Car,
  Star, Radio, Share,
  Info,
  Play,
  Disc,
  FileText,
  Check,
  ChevronRight,
  ChevronLeft,
  Link2,
  ShieldCheck,
} from "lucide-react";
import { SwiftUIShuffle, SwiftUIEllipsis } from "@/components/ui/SwiftUIIcons";
import { useRouter, usePathname } from "next/navigation";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import api from "@/lib/api";
import { usePlayerStore, extractTrackVibeParams } from "@/store/player";
import { useUIStore } from "@/store/ui";
import { useCollectionFavourite } from "@/hooks/useCollectionFavourite";
import { useAuthStore } from "@/store/authStore";
import { useRefetchAudio } from "@/hooks/useRefetchAudio";
import { useRefetchLyrics, LYRICS_PROVIDERS } from "@/hooks/useRefetchLyrics";
import { getLyricsProvider } from "@/lib/nativeLyrics";
import type { AnimatedMenuItem } from "@/components/ui/animated-dropdown";
import { cn, getArtistTarget, getMediaUrl, getTrackCover } from "@/lib/utils";

/* ──────────────────────────────────────────────────────────────────────────
   Types
   ────────────────────────────────────────────────────────────────────────── */

export type TrackActionsContext =
  | "player"
  | "track-page"
  | "album"
  | "playlist"
  | "card"
  | "row"
  | "artist";

export interface MenuItem {
  id: string;
  label?: React.ReactNode;
  icon?: React.ReactNode;
  onClick?: (e?: any) => void | Promise<void>;
  isSeparator?: boolean;
  disabled?: boolean;
  className?: string;
  hint?: string;
  /** Opens these items in the same panel (drill-down) */
  children?: MenuItem[];
  /** After the click, the row shows this text + a check, then the menu closes */
  doneLabel?: string;
  doneIcon?: React.ReactNode;
}

export interface TrackActionsDropdownProps {
  track?: any;
  items?: MenuItem[];
  trigger?: React.ReactNode;
  align?: "start" | "center" | "end";
  side?: "top" | "bottom" | "left" | "right";
  size?: number;
  /** true = clearer glass (even more of the background shows through) */
  glass?: boolean;
  extraItems?: AnimatedMenuItem[];
  hideItems?: string[];
  onShare?: () => Promise<void> | void;
  isLyricsOpen?: boolean;
  onLyricsToggle?: () => void;
  context?: TrackActionsContext;
  triggerClassName?: string;
  showToast?: (msg: string, type?: "success" | "error") => void;
}

/* ──────────────────────────────────────────────────────────────────────────
   Constants & helpers
   ────────────────────────────────────────────────────────────────────────── */

const useIsoLayoutEffect = typeof window !== "undefined" ? useLayoutEffect : useEffect;

const Z = 10050;
const GAP = 6;
const MARGIN = 8;
const SHEET_QUERY = "(max-width: 639px)";
const DONE_MS = 800;

/* Springs */
const SPRING_POP = { type: "spring", stiffness: 560, damping: 36, mass: 0.6 } as const;
const SPRING_HEIGHT = { type: "spring", stiffness: 520, damping: 40, mass: 0.7 } as const;
const SPRING_VIEW = { type: "spring", stiffness: 560, damping: 38, mass: 0.55 } as const;
const SPRING_ICON = { type: "spring", stiffness: 720, damping: 20, mass: 0.5 } as const;
const SPRING_SHEET = { type: "spring", stiffness: 380, damping: 38, mass: 0.9 } as const;

const clamp = (v: number, min: number, max: number) => Math.min(Math.max(v, min), max);

/** Translucent neutral glass with contrast over bright artwork. */
export function glassSurface(clear = false, sheet = false): React.CSSProperties {
  const blur = "blur(22px) saturate(135%)";
  return {
    backgroundColor: sheet ? "rgba(36,34,36,.86)" : clear ? "rgba(41,39,41,.76)" : "rgba(39,37,39,.82)",
    backdropFilter: blur,
    WebkitBackdropFilter: blur,
    boxShadow: "inset 0 0 0 1px #ffffff32, 0 12px 32px #0004",
    fontFamily: "var(--font-ui)",
  };
}


function trackMeta(track: any) {
  const title: string = track?.title ?? track?.name ?? "Unknown track";
  const artist: string =
    track?.artist?.name ??
    (typeof track?.artist === "string" ? track.artist : undefined) ??
    track?.artist_name ??
    track?.artistName ??
    track?.artists?.[0]?.name ??
    "";
  const rawCover =
    track?.cover_url ??
    track?.coverUrl ??
    track?.cover ??
    track?.image ??
    track?.thumbnail ??
    track?.album?.cover_url ??
    track?.album?.cover ??
    null;
  let cover: string | null = null;
  if (rawCover) {
    try {
      cover = getMediaUrl(rawCover) || rawCover;
    } catch {
      cover = rawCover;
    }
  }
  return { title, artist, cover };
}

type Placement = "top" | "bottom" | "left" | "right";
interface Pos {
  x: number;
  y: number;
  /** distance from the viewport bottom — used when the menu opens upward */
  by: number;
  maxH: number;
  originX: number;
  originY: number;
  place: Placement;
}

function computePosition(
  rect: DOMRect,
  w: number,
  h: number,
  side: Placement = "bottom",
  align: "start" | "center" | "end" = "end",
  vw: number,
  vh: number
): Pos {
  const spaceB = vh - rect.bottom - MARGIN - GAP;
  const spaceT = rect.top - MARGIN - GAP;
  const spaceR = vw - rect.right - MARGIN - GAP;
  const spaceL = rect.left - MARGIN - GAP;

  let place: Placement = side;
  if (place === "bottom" && h > spaceB && spaceT > spaceB) place = "top";
  else if (place === "top" && h > spaceT && spaceB > spaceT) place = "bottom";
  else if (place === "right" && w > spaceR && spaceL > spaceR) place = "left";
  else if (place === "left" && w > spaceL && spaceR > spaceL) place = "right";

  let x: number;
  let y: number;
  if (place === "top" || place === "bottom") {
    y = place === "bottom" ? rect.bottom + GAP : rect.top - GAP - h;
    x =
      align === "start"
        ? rect.left
        : align === "center"
        ? rect.left + rect.width / 2 - w / 2
        : rect.right - w;
  } else {
    x = place === "right" ? rect.right + GAP : rect.left - GAP - w;
    y =
      align === "start"
        ? rect.top
        : align === "center"
        ? rect.top + rect.height / 2 - h / 2
        : rect.bottom - h;
  }

  const maxH = vh - MARGIN * 2;
  const hh = Math.min(h, maxH);
  x = clamp(x, MARGIN, Math.max(MARGIN, vw - w - MARGIN));
  y = clamp(y, MARGIN, Math.max(MARGIN, vh - hh - MARGIN));

  const cx = rect.left + rect.width / 2;
  const cy = rect.top + rect.height / 2;
  return {
    x,
    y,
    by: vh - (y + hh),
    maxH,
    place,
    originX: clamp(cx - x, 0, w),
    originY: place === "top" ? hh : place === "bottom" ? 0 : clamp(cy - y, 0, hh),
  };
}

function usePanelVariants(reduce: boolean | null, sheet: boolean) {
  return useMemo(() => {
    const panel: Variants = reduce
      ? {
          closed: { opacity: 0 },
          open: { opacity: 1, transition: { duration: 0.1 } },
          exit: { opacity: 0, transition: { duration: 0.08 } },
        }
      : sheet
      ? {
          closed: { y: "110%" },
          open: { y: 0, transition: SPRING_SHEET },
          exit: {
            y: "110%",
            transition: { type: "spring", stiffness: 420, damping: 44, mass: 0.8 },
          },
        }
      : {
          closed: { opacity: 0, scale: 0.9 },
          open: {
            opacity: 1,
            scale: 1,
            transition: { ...SPRING_POP, opacity: { duration: 0.12 } },
          },
          exit: {
            opacity: 0,
            scale: 0.96,
            transition: { duration: 0.1, ease: [0.4, 0, 1, 1] },
          },
        };
    return panel;
  }, [reduce, sheet]);
}

/* ──────────────────────────────────────────────────────────────────────────
   View stack — animates between root / sub-menus inside ONE panel
   ────────────────────────────────────────────────────────────────────────── */

interface ViewProps {
  viewKey: string;
  dir: 1 | -1;
  title: React.ReactNode;
  onBack?: () => void;
  groups: MenuItem[][];
  doneId: string | null;
  onSelect: (item: MenuItem) => void;
}

function QueueSymbol({ action }: { action: "playlist" | "next" | "last" }) {
  return <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <g transform={action === "last" ? "translate(0 20) scale(1 -1)" : undefined}>
      <path d="M12 3h7M12 7.7h7M1 12.5h18M1 17.2h18"/>
      {action === "playlist" ? <>
        <circle cx="5" cy="5.3" r="4" fill="currentColor" stroke="none"/>
        <path d="M5 3.4v3.8M3.1 5.3h3.8" stroke="#29272a" strokeWidth="1.25"/>
      </> : <path d="M1.2 8V6q0-1.5 1.6-1.5H9m-3-2.2L9 4.5 6 7"/>}
    </g>
  </svg>;
}

function Row({
  item,
  sheet,
  done,
  onSelect,
}: {
  item: MenuItem;
  sheet: boolean;
  done: boolean;
  onSelect: (item: MenuItem) => void;
}) {
  const hasSub = Boolean(item.children?.length);
  return (
    <button
      type="button"
      role="menuitem"
      data-menu-item
      data-sub={hasSub ? "" : undefined}
      tabIndex={-1}
      disabled={item.disabled}
      onClick={() => onSelect(item)}
      className={cn(
        "relative flex w-full cursor-pointer select-none items-center justify-between gap-3 text-left font-medium text-white outline-none transition-colors duration-150",
        "hover:bg-white/[0.12] active:bg-white/[0.20] focus-visible:bg-white/[0.12]",
        "disabled:cursor-not-allowed disabled:opacity-40 disabled:hover:bg-transparent",
        sheet
          ? "h-11 rounded-[10px] px-3.5 text-[15px] tracking-[-0.011em]"
          : "h-8 px-2.5 text-[13px] tracking-[-0.012em] text-white/90",
        item.className
      )}
    >
      <span className="relative min-w-0 flex-1">
        <AnimatePresence mode="popLayout" initial={false}>
          <motion.span
            key={done ? "done" : "idle"}
            initial={{ opacity: 0, y: 7 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -7 }}
            transition={SPRING_VIEW}
            className="block truncate"
          >
            {done ? item.doneLabel : item.label}
          </motion.span>
        </AnimatePresence>
      </span>

      <span
        className={cn(
          "relative flex shrink-0 items-center gap-1.5 text-white/95",
          sheet ? "[&_svg]:size-[19px]" : "[&_svg]:size-4",
          "[&_svg]:stroke-[1.8]"
        )}
      >
        {item.hint && <span className="text-[11px] text-white/45">{item.hint}</span>}
        {hasSub && !item.icon ? (
          <ChevronRight className="text-white/75" />
        ) : (
          <AnimatePresence mode="popLayout" initial={false}>
            <motion.span
              key={done ? "done" : "idle"}
              initial={{ scale: 0.3, opacity: 0, rotate: -30 }}
              animate={{ scale: 1, opacity: 1, rotate: 0 }}
              exit={{ scale: 0.3, opacity: 0 }}
              transition={SPRING_ICON}
              className={cn("flex", done && "text-brand")}
            >
              {done ? item.doneIcon ?? <Check strokeWidth={2.6} /> : item.icon}
            </motion.span>
          </AnimatePresence>
        )}
      </span>
    </button>
  );
}

function ViewStack({
  view,
  sheet,
  maxH,
}: {
  view: ViewProps;
  sheet: boolean;
  maxH: number | string;
}) {
  const reduce = useReducedMotion();
  const innerRef = useRef<HTMLDivElement>(null);
  const [h, setH] = useState<number | null>(null);

  // Track the natural height of whichever view is showing; the panel springs to it.
  useIsoLayoutEffect(() => {
    const el = innerRef.current;
    if (!el) return;
    const measure = () => setH(el.offsetHeight);
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const viewVariants: Variants = {
    enter: (d: number) => ({ opacity: 0, x: reduce ? 0 : d * 22 }),
    center: { opacity: 1, x: 0, transition: reduce ? { duration: 0.1 } : SPRING_VIEW },
    exit: (d: number) => ({
      opacity: 0,
      x: reduce ? 0 : d * -22,
      transition: { duration: 0.08, ease: [0.4, 0, 1, 1] },
    }),
  };

  return (
    <motion.div
      initial={false}
      animate={h == null ? undefined : { height: h }}
      transition={reduce ? { duration: 0 } : SPRING_HEIGHT}
      style={{ overflow: "hidden" }}
    >
      <div ref={innerRef}>
        <AnimatePresence mode="wait" initial={false} custom={view.dir}>
          <motion.div
            key={view.viewKey}
            custom={view.dir}
            variants={viewVariants}
            initial="enter"
            animate="center"
            exit="exit"
            style={{ maxHeight: maxH }}
            className={cn(
              "no-scrollbar relative overflow-y-auto overscroll-contain",
              sheet ? "p-2" : "p-0"
            )}
          >
            {view.onBack && (
              <>
                <button
                  type="button"
                  role="menuitem"
                  data-menu-item
                  tabIndex={-1}
                  onClick={view.onBack}
                  className={cn(
                    "relative flex w-full cursor-pointer select-none items-center gap-1.5 text-left font-semibold text-white outline-none transition-colors duration-150 hover:bg-white/[0.12] active:bg-white/[0.20] focus-visible:bg-white/[0.12]",
                    sheet
                      ? "h-11 rounded-[10px] px-2.5 text-[15px]"
                      : "h-8 px-1.5 text-[13px]"
                  )}
                >
                  <ChevronLeft className={sheet ? "size-5" : "size-4"} strokeWidth={2.2} />
                  <span className="truncate">{view.title}</span>
                </button>
              </>
            )}

            {view.groups.map((group, gi) => (
              <React.Fragment key={gi}>

                {group.map((item) => (
                  <Row
                    key={item.id}
                    item={item}
                    sheet={sheet}
                    done={view.doneId === item.id && Boolean(item.doneLabel)}
                    onSelect={view.onSelect}
                  />
                ))}
              </React.Fragment>
            ))}
          </motion.div>
        </AnimatePresence>
      </div>
    </motion.div>
  );
}

/* ──────────────────────────────────────────────────────────────────────────
   Popover (desktop / tablet)
   ────────────────────────────────────────────────────────────────────────── */

function Popover({
  view,
  anchorRef,
  side,
  align,
  clear,
  focusFirst,
  onClose,
}: {
  view: ViewProps;
  anchorRef: React.RefObject<HTMLElement | null>;
  side?: Placement;
  align: "start" | "center" | "end";
  clear: boolean;
  focusFirst: boolean;
  onClose: (returnFocus?: boolean) => void;
}) {
  const wrapRef = useRef<HTMLDivElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState<Pos | null>(null);
  const reduce = useReducedMotion();
  const panel = usePanelVariants(reduce, false);

  // Measure before paint so the menu never flashes in the wrong place.
  useIsoLayoutEffect(() => {
    const a = anchorRef.current;
    const w = wrapRef.current;
    if (!a || !w) return;
    const rect = a.getBoundingClientRect();
    // Overlap the mini-player trigger while keeping the menu inside the viewport.
    const anchor = a.closest(".zmini-menu")
      ? new DOMRect(rect.left + rect.width / 2 - 7, rect.top + rect.height / 2 + 8 + GAP, 0, 0)
      : rect;
    setPos(
      computePosition(
        anchor,
        w.offsetWidth,
        w.offsetHeight,
        side,
        align,
        window.innerWidth,
        window.innerHeight
      )
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Keyboard users: land on the first row of every view
  useEffect(() => {
    const el = panelRef.current;
    if (!el) return;
    const t = window.setTimeout(() => {
      if (focusFirst) {
        el.querySelector<HTMLElement>("[data-menu-item]:not([disabled])")?.focus({ preventScroll: true });
      } else if (!el.contains(document.activeElement)) {
        el.focus({ preventScroll: true });
      }
    }, view.viewKey === "root" ? 0 : 140);
    return () => window.clearTimeout(t);
  }, [focusFirst, view.viewKey]);

  const onKeyDown = (e: React.KeyboardEvent) => {
    const els = Array.from(
      panelRef.current?.querySelectorAll<HTMLElement>("[data-menu-item]:not([disabled])") ?? []
    );
    if (!els.length) return;
    const cur = document.activeElement as HTMLElement;
    const i = els.indexOf(cur);
    let next: number | null = null;
    if (e.key === "ArrowDown") next = i < 0 ? 0 : (i + 1) % els.length;
    else if (e.key === "ArrowUp") next = i < 0 ? els.length - 1 : (i - 1 + els.length) % els.length;
    else if (e.key === "Home") next = 0;
    else if (e.key === "End") next = els.length - 1;
    else if (e.key === "ArrowRight" && cur?.hasAttribute("data-sub")) {
      e.preventDefault();
      cur.click();
      return;
    } else if (e.key === "ArrowLeft" && view.onBack) {
      e.preventDefault();
      view.onBack();
      return;
    } else if (e.key === "Tab") {
      e.preventDefault();
      onClose(true);
      return;
    }
    if (next !== null) {
      e.preventDefault();
      els[next].focus({ preventScroll: true });
      els[next].scrollIntoView({ block: "nearest" });
    }
  };

  const up = pos?.place === "top";

  return (
    <div
      ref={wrapRef}
      style={{
        position: "fixed",
        left: pos?.x ?? 0,
        // opening upward? keep the bottom edge fixed so growing views extend up
        ...(up ? { bottom: pos!.by } : { top: pos?.y ?? 0 }),
        width: "min(184px, calc(100vw - 16px))",
        zIndex: Z,
        visibility: pos ? "visible" : "hidden",
      }}
    >
      <motion.div
        ref={panelRef}
        role="menu"
        aria-label="Actions"
        tabIndex={-1}
        variants={panel}
        initial="closed"
        animate="open"
        exit="exit"
        onKeyDown={onKeyDown}
        className="zen-action-panel overflow-hidden rounded-[6px] outline-none"
        style={{
          ...glassSurface(clear),
          transformOrigin: pos ? `${pos.originX}px ${up ? "100%" : pos.originY + "px"}` : "top right",
          maxHeight: pos?.maxH,
          willChange: "transform, opacity",
        }}
      >
        <ViewStack view={view} sheet={false} maxH={pos?.maxH ?? "80vh"} />
      </motion.div>
    </div>
  );
}

/* ──────────────────────────────────────────────────────────────────────────
   Sheet (phones)
   ────────────────────────────────────────────────────────────────────────── */

function Artwork({ src }: { src: string | null }) {
  const [failed, setFailed] = useState(false);
  if (!src || failed) {
    return (
      <div className="flex size-10 shrink-0 items-center justify-center rounded-[7px] bg-white/10 text-white/60">
        <Music size={18} />
      </div>
    );
  }
  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={src}
      alt=""
      draggable={false}
      onError={() => setFailed(true)}
      className="size-10 shrink-0 rounded-[7px] object-cover shadow-[0_4px_14px_rgba(0,0,0,0.4)]"
    />
  );
}

function Sheet({
  view,
  track,
  clear,
  onClose,
}: {
  view: ViewProps;
  track?: any;
  clear: boolean;
  onClose: (returnFocus?: boolean) => void;
}) {
  const reduce = useReducedMotion();
  const controls: DragControls = useDragControls();
  const panel = usePanelVariants(reduce, true);
  const meta = track ? trackMeta(track) : null;
  const showHeader = Boolean(meta && (meta.title !== "Unknown track" || meta.artist));

  return (
    <div className="fixed inset-0" style={{ zIndex: Z }}>
      <motion.div
        className="absolute inset-0 bg-black/35"
        style={{ touchAction: "none" }}
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        exit={{ opacity: 0 }}
        transition={{ duration: 0.2 }}
        onClick={() => onClose(false)}
      />

      <motion.div
        role="menu"
        aria-label="Actions"
        variants={panel}
        initial="closed"
        animate="open"
        exit="exit"
        drag="y"
        dragControls={controls}
        dragListener={false}
        dragConstraints={{ top: 0, bottom: 0 }}
        dragElastic={{ top: 0.04, bottom: 0.7 }}
        onDragEnd={(_, info) => {
          if (info.offset.y > 100 || info.velocity.y > 650) onClose(false);
        }}
        className="absolute left-2 right-2 mx-auto flex max-h-[80dvh] max-w-[420px] flex-col overflow-hidden rounded-[16px] zen-action-panel"
        style={{
          ...glassSurface(clear, true),
          bottom: "calc(env(safe-area-inset-bottom, 0px) + 8px)",
          willChange: "transform",
        }}
      >
        {/* Drag handle (+ compact track header) */}
        <div
          className={cn("shrink-0 cursor-grab touch-none px-4 active:cursor-grabbing", showHeader ? "pb-2.5 pt-2" : "py-2.5")}
          onPointerDown={(e) => controls.start(e)}
        >
          <div className={cn("mx-auto h-[4px] w-9 rounded-full bg-white/35", showHeader && "mb-2.5")} />
          {showHeader && meta && (
            <div className="flex items-center gap-2.5">
              <Artwork src={meta.cover} />
              <div className="min-w-0">
                <p className="truncate text-[15px] font-semibold leading-tight tracking-[-0.012em] text-white">
                  {meta.title}
                </p>
                {meta.artist && <p className="mt-0.5 truncate text-[12.5px] text-white/65">{meta.artist}</p>}
              </div>
            </div>
          )}
        </div>

        <div className="h-px shrink-0 bg-white/[0.12]" />

        <ViewStack view={view} sheet maxH="calc(80dvh - 96px)" />
      </motion.div>
    </div>
  );
}

/* ──────────────────────────────────────────────────────────────────────────
   Main component
   ────────────────────────────────────────────────────────────────────────── */

export function TrackActionsDropdown({
  track,
  items,
  trigger,
  align = "end",
  side,
  size = 18,
  glass = false,
  extraItems = [],
  hideItems = [],
  onShare,
  isLyricsOpen,
  onLyricsToggle,
  context = "row",
  triggerClassName,
  showToast: externalShowToast,
}: TrackActionsDropdownProps) {
  const router = useRouter();
  const pathname = usePathname() || "";
  const { user } = useAuthStore();
  const queryClient = useQueryClient();
  const openDownloadModal = useUIStore((s) => s.openDownloadModal);
  const openAddToPlaylistModal = useUIStore((s) => s.openAddToPlaylistModal);
  const { refetchTrackAudio, isRefetching } = useRefetchAudio();
  const { refetchTrackLyrics } = useRefetchLyrics();

  const [open, setOpen] = useState(false);
  const [isSheet, setIsSheet] = useState(false);
  const [openedByKeyboard, setOpenedByKeyboard] = useState(false);
  const [path, setPath] = useState<string[]>([]);
  const [dir, setDir] = useState<1 | -1>(1);
  const [doneId, setDoneId] = useState<string | null>(null);
  const anchorRef = useRef<HTMLSpanElement>(null);
  const timerRef = useRef<number | null>(null);
  const pathRef = useRef<string[]>([]);
  pathRef.current = path;

  const internalShowToast = (msg: string, type: "success" | "error" = "success") => {
    useUIStore.getState().showToast(msg, type);
  };
  const showToast = externalShowToast ?? internalShowToast;

  const clearTimer = () => {
    if (timerRef.current) {
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
    }
  };
  useEffect(() => clearTimer, []);

  /* ── Open / close ── */
  const close = useCallback((returnFocus = false) => {
    clearTimer();
    setOpen(false);
    if (returnFocus) {
      requestAnimationFrame(() => {
        anchorRef.current
          ?.querySelector<HTMLElement>("button, a, [tabindex]")
          ?.focus({ preventScroll: true });
      });
    }
  }, []);

  const goBack = useCallback(() => {
    setDir(-1);
    setPath((p) => p.slice(0, -1));
  }, []);

  const handleTriggerClick = (e: React.MouseEvent) => {
    // Capture phase: runs before parent row/card/link handlers so opening
    // the menu never plays the track or navigates.
    e.preventDefault();
    e.stopPropagation();
    if (!open) {
      clearTimer();
      setPath([]);
      setDoneId(null);
      setDir(1);
      setIsSheet(window.matchMedia(SHEET_QUERY).matches);
      setOpenedByKeyboard(e.detail === 0);
    }
    setOpen((o) => !o);
  };

  useEffect(() => {
    if (!open) return;

    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        if (pathRef.current.length) goBack();
        else close(true);
      }
    };
    const onPointerDown = (e: PointerEvent) => {
      const t = e.target as Node;
      if (anchorRef.current?.contains(t)) return;
      if ((t as HTMLElement).closest?.("[role='menu']")) return;
      close(false);
    };
    const onScroll = (e: Event) => {
      if (isSheet) return;
      if ((e.target as HTMLElement)?.closest?.("[role='menu']")) return;
      close(false);
    };
    const onResize = () => close(false);

    document.addEventListener("keydown", onKey, true);
    document.addEventListener("pointerdown", onPointerDown, true);
    window.addEventListener("scroll", onScroll, true);
    window.addEventListener("resize", onResize);
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.removeEventListener("pointerdown", onPointerDown, true);
      window.removeEventListener("scroll", onScroll, true);
      window.removeEventListener("resize", onResize);
    };
  }, [open, isSheet, close, goBack]);

  /* ── Context & entity detection ── */
  const onArtistPage = pathname.startsWith("/artist");
  const onAlbumPage = pathname.startsWith("/album");
  const onTrackPage = pathname.startsWith("/track");
  const onPlaylistPage = pathname.startsWith("/playlist");

  const isAdmin = user?.role === "ADMIN" || (user as any)?.role === "admin";

  const explicitSong = context === "track-page" || context === "player" || track?.type === "song" || track?.type === "track";
  const isArtist = !explicitSong && (
    context === "artist" ||
    track?.type === "artist" ||
    Boolean(track?.isArtist) ||
    Boolean(track?.artistRole) ||
    (Boolean(track?.bio) && !track?.albumId && !track?.streamUrl));

  const isAlbum = !explicitSong && (
    context === "album" ||
    track?.type === "album" ||
    Boolean(track?.isAlbum) ||
    Boolean(track?.albumType) ||
    (track?.totalTracks !== undefined && !track?.playlistId));

  const isPlaylist = !explicitSong && (
    context === "playlist" ||
    track?.type === "playlist" ||
    Boolean(track?.isPlaylist) ||
    (track?.trackCount !== undefined && !track?.albumType && track?.totalTracks === undefined));

  const isSong = !isArtist && !isAlbum && !isPlaylist;
  const collection = useCollectionFavourite(isArtist ? "artists" : "albums",
    open && (isArtist || isAlbum) ? track?.id || track?.name || track?.title : undefined, track);

  /* ── Liked state (songs) ── */
  const { data: likedTrackIds } = useQuery({
    queryKey: ["liked-track-ids"],
    queryFn: async () => {
      const res = await api.get("tracks/liked");
      const arr = Array.isArray(res.data) ? res.data : res.data?.items || [];
      return likedTrackIdsFor(arr);
    },
    staleTime: 1000 * 60 * 5,
    enabled: Boolean(open && user && track?.id && isSong && !hideItems.includes("like")),
  });

  const isLiked = track?.id ? likedTrackIds?.includes(track.id) : false;

  const toggleLikeMutation = useMutation({
    mutationFn: () => api.post(`/tracks/${encodeURIComponent(String(track?.id))}/like`, track),
    onSuccess: ({data}) => {
      if (data.liked) showToast("Added to Favourites");
      else useUIStore.getState().showToastWithUndo("Removed from Favourites", () => toggleLikeMutation.mutate());
    },
    onError: () => showToast("Failed to update favourite", "error"),
    onSettled: () => {
      queryClient.invalidateQueries({ queryKey: ["liked-track-ids"] });
      queryClient.invalidateQueries({ queryKey: ["liked-tracks"] });
      queryClient.invalidateQueries({ queryKey: ["search-library"] });
    },
  });

  /* ── Share helpers ── */
  const shareId = String(track?.id || track?.name || "");
  const sharePath = isArtist
    ? getArtistTarget(track) || `/artist/${encodeURIComponent(shareId)}`
    : isAlbum
    ? (track as any)?.href || `/album/${encodeURIComponent(shareId)}`
    : isPlaylist
    ? `/playlist/${encodeURIComponent(shareId)}`
    : `/track/${encodeURIComponent(shareId)}`;
  const shareTitle = track?.title || track?.name || "Music on Zenify";
  const canNativeShare = typeof navigator !== "undefined" && typeof navigator.share === "function";

  const copyLink = async () => {
    try {
      await navigator.clipboard.writeText(new URL(sharePath, window.location.origin).href);
      showToast("Link copied");
    } catch {
      showToast("Failed to copy", "error");
    }
  };
  const nativeShare = async () => {
    try {
      await navigator.share({ title: shareTitle, url: `${window.location.origin}${sharePath}` });
    } catch (e) {
      if ((e as Error).name !== "AbortError") showToast("Error sharing", "error");
    }
  };

  const handleGoToArtist = () => {
    const target = getArtistTarget(track);
    if (target) router.push(target);
    else showToast("Artist information not available", "error");
  };

  /* ── Item builders ── */
  const hide = new Set(hideItems);


  const clean = (arr: (MenuItem | false | null | undefined)[]) => arr.filter(Boolean) as MenuItem[];
  const sep = (id: string): MenuItem => ({ id, isSeparator: true });

  /** One entry → shown directly. Several → a "Go to ▸" sub-menu. */
  const goTo = (list: MenuItem[]): MenuItem | false => {
    if (list.length === 0) return false;
    if (list.length === 1) return { ...list[0], label: `Go to ${list[0].label}` };
    return { id: "goto", label: "Go to", children: list };
  };

  const shareItems = (): MenuItem[] => {
    if (hide.has("share") || !shareId) return [];
    return clean([
      (onShare || canNativeShare) && {
        id: "share", icon: <Share />, label: "Share", onClick: onShare || nativeShare,
      },
      { id: "copy-link", icon: <Link2 />, label: "Copy Link", onClick: copyLink },
    ]);
  };

  let rawItems: (MenuItem | false | null | undefined)[] = [];

  if (items && items.length > 0) {
    rawItems = [...items, ...(extraItems as unknown as MenuItem[])];
  } else if (isArtist) {
    const artistId = track?.id || track?.name || track?.title || "Artist";
    const artistTarget = getArtistTarget(track) || `/artist/${encodeURIComponent(String(artistId))}`;

    const loadArtistTracks = async () => {
      const data = track?.topTracks?.length
        ? track
        : (await api.get(`/artists/${encodeURIComponent(String(artistId))}`)).data;
      return [...(data?.topTracks || data?.topSongs || [])];
    };

    rawItems = [
      !hide.has("like") && {
        id: "like", icon: <Star fill={collection.isLiked ? "currentColor" : "none"} />,
        label: collection.isLiked ? "Unfavourite" : "Favourite",
        onClick: () => collection.toggleLike(),
      },
      !hide.has("play") && {
        id: "play-top",
        icon: <Play />,
        label: "Play Top Songs",
        doneLabel: "Playing",
        onClick: async () => {
          try {
            const tracks = await loadArtistTracks();
            if (tracks.length) {
              usePlayerStore.getState().setTrack(tracks[0], tracks);
              useUIStore.getState().setPlayerMinimized(false);
            } else showToast("No tracks found for this artist", "error");
          } catch {
            showToast("Failed to play artist tracks", "error");
          }
        },
      },
      !hide.has("shuffle") && {
        id: "shuffle-artist",
        icon: <SwiftUIShuffle size={15} />,
        label: "Shuffle",
        doneLabel: "Shuffling",
        onClick: async () => {
          try {
            const tracks = (await loadArtistTracks()).sort(() => Math.random() - 0.5);
            if (tracks.length) {
              usePlayerStore.getState().setTrack(tracks[0], tracks);
              useUIStore.getState().setPlayerMinimized(false);
            } else showToast("No tracks found for this artist", "error");
          } catch {
            showToast("Failed to shuffle artist tracks", "error");
          }
        },
      },
      sep("s1"),
      !hide.has("artist") &&
        !onArtistPage && {
          id: "view-artist",
          icon: <User />,
          label: "Go to Artist",
          onClick: () => router.push(artistTarget),
        },
      ...(extraItems as unknown as MenuItem[]),
      ...shareItems(),
    ];
  } else if (isAlbum) {
    const albumTitle = track?.title || track?.name || "Album";
    const albumId = track?.id || albumTitle;
    const albumTarget = (track as any)?.href || `/album/${encodeURIComponent(String(albumId))}`;
    const artistTarget = getArtistTarget(track);

    const loadAlbum = async () =>
      track?.tracks?.length ? track : (await api.get(`/albums/${track?.id}`)).data;

    rawItems = [
      !hide.has("like") && {
        id: "like", icon: <Star fill={collection.isLiked ? "currentColor" : "none"} />,
        label: collection.isLiked ? "Unfavourite" : "Favourite",
        onClick: () => collection.toggleLike(),
      },
      !hide.has("play") && {
        id: "play-album",
        icon: <Play />,
        label: "Play Album",
        doneLabel: "Playing",
        onClick: async () => {
          try {
            const albumData = await loadAlbum();
            const albumTracks = (albumData?.tracks || []).filter(Boolean);
            if (albumTracks.length) {
              const first = {
                ...albumTracks[0],
                artwork:
                  albumTracks[0].artwork ||
                  albumTracks[0].coverUrl ||
                  albumTracks[0].image ||
                  getTrackCover(track),
                streamUrl: albumTracks[0].streamUrl || albumTracks[0].audioUrl,
              };
              usePlayerStore.getState().setTrack(first, albumTracks);
              useUIStore.getState().setPlayerMinimized(false);
            } else showToast("Album has no tracks", "error");
          } catch {
            showToast("Failed to play album", "error");
          }
        },
      },
      !hide.has("queue") && {
        id: "queue-album",
        icon: <QueueSymbol action="last" />,
        label: "Play Last",
        doneLabel: "Added to queue",
        onClick: async () => {
          try {
            const albumData = await loadAlbum();
            if (albumData?.tracks?.length) {
              usePlayerStore.getState().addToUserQueue(albumData.tracks, { contextName: albumTitle });
            } else showToast("Album has no tracks", "error");
          } catch {
            showToast("Failed to queue album", "error");
          }
        },
      },
      sep("s1"),
      goTo(
        clean([
          !hide.has("artist") &&
            artistTarget &&
            !onArtistPage && { id: "artist", icon: <User />, label: "Artist", onClick: () => router.push(artistTarget) },
          !hide.has("view-album") &&
            !onAlbumPage && { id: "view-album", icon: <Disc />, label: "Album", onClick: () => router.push(albumTarget) },
        ])
      ),
      ...(extraItems as unknown as MenuItem[]),
      ...shareItems(),
    ];
  } else if (isPlaylist) {
    const playlistTitle = track?.name || track?.title || "Playlist";
    const playlistId = track?.id;

    const loadPlaylistTracks = async () => {
      const pl = track?.tracks?.length ? track : (await api.get(`/playlists/${playlistId}`)).data;
      return (pl?.tracks || []).map((t: any) => t.track || t).filter(Boolean);
    };

    rawItems = [
      !hide.has("play") && {
        id: "play-playlist",
        icon: <Play />,
        label: "Play Playlist",
        doneLabel: "Playing",
        onClick: async () => {
          try {
            const tracks = await loadPlaylistTracks();
            if (tracks.length) {
              const first = {
                ...tracks[0],
                artwork: tracks[0].artwork || tracks[0].coverUrl || tracks[0].image || getTrackCover(track),
                streamUrl: tracks[0].streamUrl || tracks[0].audioUrl,
              };
              usePlayerStore.getState().setTrack(first, tracks);
              useUIStore.getState().setPlayerMinimized(false);
            } else showToast("Playlist has no tracks", "error");
          } catch {
            showToast("Failed to play playlist", "error");
          }
        },
      },
      !hide.has("queue") && {
        id: "queue-playlist",
        icon: <QueueSymbol action="last" />,
        label: "Play Last",
        doneLabel: "Added to queue",
        onClick: async () => {
          try {
            const tracks = await loadPlaylistTracks();
            if (tracks.length) usePlayerStore.getState().addToUserQueue(tracks, { contextName: playlistTitle });
            else showToast("Playlist has no tracks", "error");
          } catch {
            showToast("Failed to queue playlist", "error");
          }
        },
      },
      sep("s1"),
      !hide.has("view-playlist") &&
        !onPlaylistPage && {
          id: "view-playlist",
          icon: <ListMusic />,
          label: "View Playlist",
          onClick: () => router.push(`/playlist/${playlistId}`),
        },
      ...(extraItems as unknown as MenuItem[]),
      ...shareItems(),
    ];
  } else {
    /* Song / track */
    const albumId = track?.album?.id || track?.albumId || track?.collectionId;
    const albumTitle = track?.album?.title || track?.albumTitle || track?.collectionName;
    const isSingleOrVirtual =
      track?.isSingle ||
      !albumTitle ||
      albumTitle.toLowerCase() === "single" ||
      albumTitle.toLowerCase() === "unknown" ||
      albumTitle.toLowerCase() === "undefined" ||
      albumTitle.toLowerCase().includes("youtube release") ||
      (albumId && (String(albumId).startsWith("yt-album-") || String(albumId) === "yt-undefined")) ||
      albumTitle.toLowerCase().trim() === (track?.title || "").toLowerCase().trim() ||
      albumTitle.toLowerCase().endsWith(" - single");

    const albumTarget = (!isSingleOrVirtual && albumId)
      ? `/album/${encodeURIComponent(String(albumId))}`
      : (!isSingleOrVirtual && albumTitle)
      ? `/album/${encodeURIComponent(String(albumTitle))}`
      : null;
    const artistTarget = getArtistTarget(track);

    const downloadItem: MenuItem | false = !hide.has("download") && {
      id: "download",
      icon: <Download />,
      label: "Download",
      onClick: () => openDownloadModal(track),
    };


    const credits = [
      ["Artist", track?.artistName || track?.artist?.name],
      ["Vocals", track?.singers],
      ["Music", track?.composers || track?.musicDirector || track?.music],
      ["Lyrics", track?.lyricists || track?.lyricist],
      ["Label", track?.label],
    ].flatMap(([role, value]) => typeof value === "string" && value.trim() ? [{
      id: "credit-" + role,
      label: <span title={value}>{role} · {value}</span>,
      icon: <Link2 />,
      onClick: async () => {
        try { await navigator.clipboard.writeText(value); showToast("Credit copied"); }
        catch { showToast("Could not copy credit", "error"); }
      },
    }] : []);
    const startStation = async () => {
      try {
        const { data } = await api.get("/queue/radio", { params: extractTrackVibeParams(track, 25) });
        const related = (data.tracks || []).filter((t: any) => t?.id && t.id !== track.id);
        if (!related.length) return showToast("No related songs available", "error");
        usePlayerStore.getState().setTrack(track, [track, ...related], track.title + " Radio");
        useUIStore.getState().setPlayerMinimized(false);
      } catch { showToast("Could not start this station", "error"); }
    };
    rawItems = [
      user && !hide.has("add-to-playlist") && {
        id: "add-to-playlist", icon: <QueueSymbol action="playlist" />, label: "Add to Playlist",
        onClick: () => openAddToPlaylistModal(track),
      },
      !hide.has("play-next") && {
        id: "play-next", icon: <QueueSymbol action="next" />, label: "Play Next", doneLabel: "Plays next",
        onClick: () => {
          const player = usePlayerStore.getState();
          if (player.currentTrack) player.playNextTrack(track);
          else player.setTrack(track);
        },
      },
      !hide.has("queue") && {
        id: "queue", icon: <QueueSymbol action="last" />, label: "Play Last", doneLabel: "Added to queue",
        onClick: () => usePlayerStore.getState().addToUserQueue(track),
      },
      user && !hide.has("station") && {
        id: "station", icon: <Radio />, label: "Create Station", onClick: startStation,
      },
      !hide.has("like") && {
        id: "like", icon: <Star fill={isLiked ? "currentColor" : "none"} />,
        label: isLiked ? "Unfavourite" : "Favourite",
        onClick: () => { if (!user) showToast("Sign in to save favourites", "error"); else if (!toggleLikeMutation.isPending) toggleLikeMutation.mutate(); },
      },
      credits.length > 0 && { id: "credits", label: "View Credits", icon: <Info />, children: credits },
      /* navigate */
      !hide.has("lyrics") &&
        onLyricsToggle && {
          id: "lyrics",
          icon: <ScrollText />,
          label: isLyricsOpen ? "Close Lyrics" : "View Lyrics",
          onClick: () => {
            const store = usePlayerStore.getState();
            if (!store.currentTrack || store.currentTrack?.id !== track.id) {
              store.setTrack(track, [track]);
              useUIStore.getState().setPlayerMinimized(false);
            }
            onLyricsToggle();
          },
        },
      goTo(
        clean([
          !hide.has("album") &&
            albumTarget &&
            !onAlbumPage && { id: "album", icon: <Disc />, label: "Album", onClick: () => router.push(albumTarget) },
          !hide.has("artist") &&
            artistTarget &&
            !onArtistPage && { id: "artist", icon: <User />, label: "Artist", onClick: handleGoToArtist },
          !hide.has("view-details") &&
            context !== "track-page" &&
            !onTrackPage &&
            track?.id && {
              id: "view-details",
              icon: <Info />,
              label: "Details",
              onClick: () => router.push(`/track/${track.id}`),
            },
          !hide.has("refetch-lyrics") && (context === "player" || context === "track-page" || onLyricsToggle) && track?.id && {
            id:"refetch-lyrics",icon:<FileText/>,label:"Lyrics Source",
            children:LYRICS_PROVIDERS.map(p=>({id:`lyrics-${p.id}`,label:p.label,icon:getLyricsProvider(track.id)===p.id?<Check/>:<Music/>,onClick:async()=>{await refetchTrackLyrics(track,p.id,showToast);}})),
          },
        ])
      ),

      ...extraItems,
      downloadItem,
      ...shareItems(),
    ];
  }

  const itemsFiltered = clean(rawItems);

  /* ── Resolve the current view from the drill-down path ── */
  let currentItems = itemsFiltered;
  let viewTitle: React.ReactNode = null;
  const validPath: string[] = [];
  for (const id of path) {
    const it = currentItems.find((i) => i.id === id);
    if (!it?.children?.length) break;
    currentItems = it.children;
    viewTitle = it.label;
    validPath.push(id);
  }
  const groups = buildGroups(currentItems);

  /* ── Selecting a row ── */
  const handleSelect = (item: MenuItem) => {
    if (item.disabled) return;

    // drill into a sub-menu, in the same panel
    if (item.children?.length) {
      setDir(1);
      setPath((p) => [...p, item.id]);
      return;
    }

    item.onClick?.();

    // rows with a visible result: show it, then close
    if (item.doneLabel) {
      setDoneId(item.id);
      clearTimer();
      timerRef.current = window.setTimeout(() => close(false), DONE_MS);
    } else if (item.id === "like") {
      clearTimer();
      timerRef.current = window.setTimeout(() => close(false), 650);
    } else {
      close(false);
    }
  };

  const view: ViewProps = {
    viewKey: validPath.length ? validPath.join("/") : "root",
    dir,
    title: viewTitle,
    onBack: validPath.length ? goBack : undefined,
    groups,
    doneId,
    onSelect: handleSelect,
  };

  /* ── Default trigger ── */
  const defaultTrigger = (
    <motion.button
      whileTap={{ scale: 0.9 }}
      transition={{ type: "spring", stiffness: 420, damping: 22 }}
      className={cn(
        "flex cursor-pointer items-center justify-center rounded-full text-white/70 outline-none transition-colors hover:text-white",
        triggerClassName ?? "h-9 w-9 border border-white/15 bg-white/10 backdrop-blur-md hover:bg-white/20"
      )}
      title="More options"
      type="button"
      aria-haspopup="menu"
      aria-expanded={open}
    >
      <SwiftUIEllipsis size={size} fill="currentColor" />
    </motion.button>
  );

  return (
    <>
      <span
        ref={anchorRef}
        className="inline-flex cursor-pointer items-center justify-center"
        onClick={handleTriggerClick}
        onPointerDown={(e) => {
          e.stopPropagation();
        }}
      >
        {trigger ?? defaultTrigger}
      </span>

      {typeof document !== "undefined" &&
        createPortal(
          <AnimatePresence>
            {open && (
              <div
                key="track-actions-layer"
                // Portals bubble React events to ancestors (rows, cards, links).
                onClick={(e) => e.stopPropagation()}
                onPointerDown={(e) => e.stopPropagation()}
                onMouseDown={(e) => e.stopPropagation()}
                onDoubleClick={(e) => e.stopPropagation()}
                onContextMenu={(e) => e.stopPropagation()}
              >
                {isSheet ? (
                  <Sheet view={view} track={track} clear={glass} onClose={close} />
                ) : (
                  <Popover
                    view={view}
                    anchorRef={anchorRef}
                    side={side}
                    align={align}
                    clear={glass}
                    focusFirst={openedByKeyboard}
                    onClose={close}
                  />
                )}
              </div>
            )}
          </AnimatePresence>,
          document.body
        )}
    </>
  );
}

/* ──────────────────────────────────────────────────────────────────────────
   Grouping helper
   ────────────────────────────────────────────────────────────────────────── */

function buildGroups(items: MenuItem[]): MenuItem[][] {
  const groups: MenuItem[][] = [[]];
  for (const it of items) {
    if (it.isSeparator) {
      if (groups[groups.length - 1].length) groups.push([]);
    } else {
      groups[groups.length - 1].push(it);
    }
  }
  return groups.filter((g) => g.length > 0);
}

export default TrackActionsDropdown;
