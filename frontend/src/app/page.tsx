"use client";

import { useHomepageData } from "@/hooks/useHomepageData";
import { useAuthStore } from "@/store/authStore";
import { usePlayerStore } from "@/store/player";
import { Button } from "@/components/ui/button";
import { motion, MotionConfig } from "framer-motion";
import { useRouter } from "next/navigation";
import { ContentRow } from "@/components/shared/ContentRow";
import { TopBar } from "@/components/top-bar";
import { buildHomePicks, orderHomeShelves } from "@/lib/homeLayout";
import "./home-layout.css";
import { ShelfPage } from "@/components/shared/ShelfPage";
import { useShelfNavigation, homeShelfKey } from "@/lib/shelfNavigation";
import { useIsMobile } from "@/hooks/useIsMobile";
import discoveryMetadata from "@/lib/discoveryMetadata.json";
import { SEO } from "@/components/shared/SEO";
import { homeJsonLd } from "@/lib/homeSeo";

// Kept so existing imports of HOMEPAGE_FAQS from this file don't break.
export { HOMEPAGE_FAQS } from "@/lib/homeSeo";

const FOOTER_LINKS = [
  { label: "Features and FAQ", href: "/faq" },
  { label: "About Zenify", href: "/about-zenify" },
  { label: "Creator", href: "/about" },
];

export default function Home() {
  const isMobile = useIsMobile();
  const shelf = useShelfNavigation();
  const router = useRouter();
  const { user } = useAuthStore();
  const currentTrack = usePlayerStore((state) => state.currentTrack);
  const { sections, isLoading: isAllLoading, isError: fetchError, refetchAll } = useHomepageData();

  const picks = buildHomePicks(sections || [], 7, !isMobile);
  const shelves = orderHomeShelves(sections || [], !isMobile);
  const hasAnyItems = sections?.some((s: any) => s.items && s.items.length > 0);
  const isError = !isAllLoading && !hasAnyItems && !currentTrack && fetchError;
  const isAdmin = user?.role === "ADMIN";

  const go = (href: string) => (e: React.MouseEvent) => {
    e.preventDefault();
    router.push(href);
  };

  if (shelf.selected !== null) {
    const selected = shelves.find(section => homeShelfKey(section) === shelf.selected);
    return <ShelfPage title={selected?.title || "Collection"} items={selected?.items || []} kind={selected?.type} loading={isAllLoading} error={fetchError || (!isAllLoading && !selected)} parentHref={shelf.parentHref} retry={refetchAll}/>;
  }
  return (
    <MotionConfig reducedMotion="user">
      <SEO
        {...discoveryMetadata["/"]}
        path="/"
        jsonLd={homeJsonLd}
      />

      {/* Visually hidden heading and summary: kept for screen readers and crawlers on every viewport. */}
      <h1 className="sr-only">Zenify for Android and Web</h1>
      <p className="sr-only">
        Zenify is a free, open-source web music player. Stream ad-free, tune the sound with a 3-band equalizer, and follow synced lyrics in 50+ global languages with local file playback.
      </p>

      {isError ? (
        <motion.div
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ type: "spring", stiffness: 300, damping: 28 }}
          className="flex h-[80vh] flex-col items-center justify-center gap-5 px-6 text-center"
        >
          {!isMobile && <div className="absolute top-4 right-6 zen-home-tools"><TopBar /></div>}
          <div className="space-y-2">
            <h2 className="text-xl font-semibold tracking-tight text-white">Can’t reach the server</h2>
            <p className="mx-auto max-w-xs text-sm leading-relaxed text-white/50">
              Check your connection and try again.
            </p>
            {import.meta.env.DEV && (
              <p className="pt-2 font-mono text-xs text-white/25">
                {import.meta.env.VITE_API_URL || import.meta.env.NEXT_PUBLIC_API_URL || "Local engine (3000)"}
              </p>
            )}
          </div>
          <motion.div whileTap={{ scale: 0.95 }} whileHover={{ scale: 1.03 }} transition={{ type: "spring", stiffness: 420, damping: 24 }}>
            <Button
              variant="outline"
              onClick={() => window.location.reload()}
              className="rounded-full border-white/15 bg-transparent px-7 hover:bg-white/[0.06]"
            >
              Try again
            </Button>
          </motion.div>
        </motion.div>
      ) : (
        <div className="zen-home">
          <div className="zen-home-heading">
            <h2>Home</h2>
            {!isMobile && <div className="zen-home-tools"><TopBar /></div>}
          </div>
          <div className="zen-home-shelves">
            {!hasAnyItems && !isAllLoading ? (
              <motion.div
                initial={{ opacity: 0, y: 12 }}
                animate={{ opacity: 1, y: 0 }}
                transition={{ type: "spring", stiffness: 260, damping: 28 }}
                className="mx-auto flex max-w-sm flex-col items-center px-6 py-32 text-center"
              >
                <h2 className="text-2xl font-semibold tracking-tight text-white">
                  {isAdmin ? "No music yet" : "Coming soon"}
                </h2>
                <p className="mt-2 text-sm leading-relaxed text-white/50">
                  {isAdmin
                    ? "Upload the first track from the admin console and it will show up here."
                    : "We’re adding new music right now. Check back shortly."}
                </p>
                {isAdmin && (
                  <motion.div className="mt-6" whileTap={{ scale: 0.95 }} whileHover={{ scale: 1.03 }} transition={{ type: "spring", stiffness: 420, damping: 24 }}>
                    <Button
                      onClick={() => router.push("/admin")}
                      className="rounded-full border border-white/10 bg-white/10 px-7 text-sm font-medium text-white hover:bg-white/15"
                    >
                      Open admin console
                    </Button>
                  </motion.div>
                )}
              </motion.div>
            ) : (
              <>
                <ContentRow
                  key={isMobile ? "mobile-picks" : "desktop-picks"}
                  title="Top Picks for You"
                  items={picks.map(pick => pick.item)}
                  categories={picks.map(pick => pick.category)}
                  variant="featured"
                  isLoading={isAllLoading && !picks.length}
                />
                {shelves.map((section, idx) => (
                  <ContentRow
                    key={section.id || `${section.type}-${section.title || idx}`}
                    title={section.title}
                    items={section.items || []}
                    isLoading={section.isLoading}
                    seeAllHref={section.isLoading ? undefined :
                      user && (section.id === "jump-back-in" || section.type === "recently_played") ?
                        "/history" : shelf.href(homeShelfKey(section))}
                  />
                ))}
              </>
            )}
          </div>

          {/* Real links to the indexable pages. Quiet, but visible and crawlable. */}
          <nav aria-label="More about Zenify" className="zen-home-footer">
            <ul className="flex flex-wrap gap-x-6 gap-y-2 border-t border-white/[0.08] pt-6 text-[13px] text-white/40">
              {FOOTER_LINKS.map((l) => (
                <li key={l.href}>
                  <a
                    href={l.href}
                    onClick={go(l.href)}
                    className="rounded outline-none transition-colors hover:text-white focus-visible:text-white focus-visible:underline"
                  >
                    {l.label}
                  </a>
                </li>
              ))}
            </ul>
          </nav>
        </div>
      )}
    </MotionConfig>
  );
}
