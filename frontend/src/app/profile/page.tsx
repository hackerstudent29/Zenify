"use client";

import { useAuthStore } from "@/store/authStore";
import { useState, useEffect } from "react";
import { useRouter } from "next/navigation";
import { motion, AnimatePresence } from "framer-motion";
import { SEO } from "@/components/shared/SEO";
import { ProfileSection } from "@/components/account/ProfileSection";
import { SecuritySection } from "@/components/account/SecuritySection";
import { AnalyticsSection } from "@/components/account/AnalyticsSection";
import { PreferencesSection } from "@/components/account/PreferencesSection";
import { DangerZone } from "@/components/account/DangerZone";
import {
  User,
  Shield,
  AlertOctagon,
  LogOut,
  BarChart3,
  SlidersHorizontal,
  ChevronRight,
} from "lucide-react";
import { cn, getMediaUrl } from "@/lib/utils";

const SPRING = { type: "spring", stiffness: 420, damping: 36, mass: 0.7 } as const;

const SECTIONS = [
  {
    id: "profile",
    title: "Profile",
    subtitle: "Name, username, photo, and public details",
    icon: User,
    component: ProfileSection,
    isDanger: false,
  },
  {
    id: "preferences",
    title: "Music Taste",
    subtitle: "Languages, genres, and listening preferences",
    icon: SlidersHorizontal,
    component: PreferencesSection,
    isDanger: false,
  },
  {
    id: "analytics",
    title: "Analytics",
    subtitle: "Your listening history, streaks, and stats",
    icon: BarChart3,
    component: AnalyticsSection,
    isDanger: false,
  },
  {
    id: "security",
    title: "Security",
    subtitle: "Password, active sessions, and sign-in methods",
    icon: Shield,
    component: SecuritySection,
    isDanger: false,
  },
  {
    id: "danger",
    title: "Danger Zone",
    subtitle: "Account export and permanent deletion",
    icon: AlertOctagon,
    component: DangerZone,
    isDanger: true,
  },
] as const;

type SectionId = (typeof SECTIONS)[number]["id"];

export default function ProfilePage() {
  const { user, logout, isAuthenticated } = useAuthStore();
  const router = useRouter();
  const [hydrated, setHydrated] = useState(false);
  const [activeId, setActiveId] = useState<SectionId>("profile");
  const [avatarError, setAvatarError] = useState(false);

  useEffect(() => {
    if (useAuthStore.persist.hasHydrated()) {
      setHydrated(true);
    } else {
      return useAuthStore.persist.onFinishHydration(() => setHydrated(true));
    }
  }, []);

  useEffect(() => {
    if (hydrated && !isAuthenticated) {
      router.push("/login");
    }
  }, [hydrated, isAuthenticated, router]);

  if (!hydrated || !isAuthenticated || !user) {
    return (
      <div className="flex min-h-[60vh] items-center justify-center">
        <div className="h-7 w-7 animate-spin rounded-full border-2 border-white/15 border-t-white/80" />
      </div>
    );
  }

  const activeSection = SECTIONS.find((s) => s.id === activeId) || SECTIONS[0];
  const ActiveComponent = activeSection.component;
  const displayName = user.name || user.email.split("@")[0];
  const initial = String(displayName || "?").trim().charAt(0).toUpperCase();

  const handleLogout = () => {
    logout();
    router.push("/login");
  };

  return (
    <div
      className="mx-auto min-h-full w-full max-w-[1100px] px-4 pb-36 pt-5 sm:px-6 md:pt-24 lg:px-10"
      style={{ fontFamily: "var(--font-ui)", WebkitFontSmoothing: "antialiased" }}
    >
      <SEO title="Account – Zenify" noindex={true} path="/profile" />

      {/* Apple Music / macOS Identity Header */}
      <header className="flex flex-col gap-5 border-b border-white/[0.08] pb-6 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-4 sm:gap-5">
          <div className="relative h-[68px] w-[68px] shrink-0 overflow-hidden rounded-full bg-white/[0.07] ring-1 ring-inset ring-white/[0.12] sm:h-[84px] sm:w-[84px]">
            {user.avatarUrl && !avatarError ? (
              <img
                src={getMediaUrl(user.avatarUrl)}
                alt={displayName}
                width={84}
                height={84}
                decoding="async"
                onError={() => setAvatarError(true)}
                className="h-full w-full object-cover"
              />
            ) : (
              <div className="flex h-full w-full items-center justify-center text-2xl font-semibold text-white/85 sm:text-3xl">
                {initial}
              </div>
            )}
          </div>

          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="truncate text-[24px] font-bold leading-tight tracking-[-0.03em] text-white sm:text-[30px]">
                {displayName}
              </h1>
              {user.role === "ADMIN" && (
                <span className="rounded-full bg-[#fa233b]/15 px-2.5 py-0.5 text-[11px] font-semibold text-[#fb7185]">
                  Admin
                </span>
              )}
            </div>
            <p className="mt-0.5 truncate text-[13px] text-white/50">
              {user.username ? `@${user.username} · ` : ""}
              {user.email}
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          {user.role === "ADMIN" && (
            <button
              type="button"
              onClick={() => router.push("/admin")}
              className="inline-flex h-9 cursor-pointer items-center gap-1.5 rounded-full bg-white/[0.08] px-4 text-[13px] font-medium text-white ring-1 ring-inset ring-white/[0.1] transition-colors hover:bg-white/[0.13] active:scale-[0.98]"
            >
              <Shield className="h-3.5 w-3.5 text-[#fa233b]" strokeWidth={2} />
              <span>Admin Console</span>
              <ChevronRight className="h-3.5 w-3.5 text-white/40" />
            </button>
          )}
          <button
            type="button"
            onClick={handleLogout}
            className="inline-flex h-9 cursor-pointer items-center gap-1.5 rounded-full bg-transparent px-4 text-[13px] font-medium text-[#ff6961] ring-1 ring-inset ring-[#ff453a]/25 transition-colors hover:bg-[#ff453a]/10 active:scale-[0.98]"
          >
            <LogOut className="h-3.5 w-3.5" strokeWidth={2} />
            <span>Sign Out</span>
          </button>
        </div>
      </header>

      {/* Mobile & Small Tablet Underline Tab Strip */}
      <nav
        aria-label="Account sections"
        className="no-scrollbar -mx-4 flex items-center gap-1 overflow-x-auto border-b border-white/[0.08] px-4 md:hidden"
      >
        {SECTIONS.map((section) => {
          const active = section.id === activeId;
          const Icon = section.icon;
          return (
            <button
              key={section.id}
              type="button"
              onClick={(e) => {
                setActiveId(section.id);
                e.currentTarget.scrollIntoView({ behavior: "smooth", inline: "center", block: "nearest" });
              }}
              className={cn(
                "relative flex shrink-0 cursor-pointer items-center gap-1.5 whitespace-nowrap px-3 py-3 text-[13px] font-medium outline-none transition-colors",
                active
                  ? section.isDanger
                    ? "text-[#ff6961]"
                    : "text-white"
                  : section.isDanger
                  ? "text-[#ff6961]/60"
                  : "text-white/50 hover:text-white/80"
              )}
            >
              <Icon className="h-3.5 w-3.5" strokeWidth={1.85} />
              <span>{section.title}</span>
              {active && (
                <motion.span
                  layoutId="profile-mobile-underline"
                  transition={SPRING}
                  className={cn(
                    "absolute inset-x-2 -bottom-px h-[2px] rounded-full",
                    section.isDanger ? "bg-[#ff453a]" : "bg-white"
                  )}
                />
              )}
            </button>
          );
        })}
      </nav>

      {/* Tablet & Desktop Split Layout (macOS System Settings / Apple Music Account) */}
      <div className="mt-6 flex flex-col gap-8 md:mt-8 md:flex-row md:gap-10">
        {/* Left Navigation Rail (md+) */}
        <aside className="hidden shrink-0 md:block md:w-52 lg:w-60">
          <nav aria-label="Account sections" className="sticky top-24 space-y-0.5">
            {SECTIONS.map((section) => {
              const active = section.id === activeId;
              const Icon = section.icon;
              return (
                <div key={section.id} className={section.isDanger ? "mt-3 border-t border-white/[0.07] pt-3" : undefined}>
                  <button
                    type="button"
                    onClick={() => setActiveId(section.id)}
                    className={cn(
                      "relative flex w-full cursor-pointer items-center gap-2.5 rounded-xl px-3 py-2 text-left text-[13.5px] font-medium outline-none transition-colors",
                      active
                        ? section.isDanger
                          ? "text-[#ff6961]"
                          : "text-white"
                        : section.isDanger
                        ? "text-[#ff6961]/65 hover:bg-[#ff453a]/[0.08] hover:text-[#ff6961]"
                        : "text-white/60 hover:bg-white/[0.04] hover:text-white/90"
                    )}
                  >
                    {active && (
                      <motion.span
                        layoutId="profile-rail-active"
                        transition={SPRING}
                        className={cn(
                          "absolute inset-0 rounded-xl",
                          section.isDanger ? "bg-[#ff453a]/[0.12]" : "bg-white/[0.09]"
                        )}
                      />
                    )}
                    <Icon
                      className={cn(
                        "relative z-10 h-4 w-4 shrink-0",
                        active
                          ? section.isDanger
                            ? "text-[#ff6961]"
                            : "text-[#fa233b]"
                          : section.isDanger
                          ? "text-[#ff6961]/60"
                          : "text-white/40"
                      )}
                      strokeWidth={1.85}
                    />
                    <span className="relative z-10 truncate">{section.title}</span>
                  </button>
                </div>
              );
            })}
          </nav>
        </aside>

        {/* Main Content Pane */}
        <main className="min-w-0 flex-1">
          <AnimatePresence mode="wait">
            <motion.section
              key={activeSection.id}
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -4 }}
              transition={{ duration: 0.18, ease: [0.22, 1, 0.36, 1] }}
              className="space-y-6"
            >
              <div className="border-b border-white/[0.07] pb-4">
                <h2
                  className={cn(
                    "text-[20px] font-semibold tracking-[-0.025em]",
                    activeSection.isDanger ? "text-[#ff6961]" : "text-white"
                  )}
                >
                  {activeSection.title}
                </h2>
                <p className="mt-1 text-[13px] text-white/45">{activeSection.subtitle}</p>
              </div>

              <ActiveComponent />
            </motion.section>
          </AnimatePresence>
        </main>
      </div>
    </div>
  );
}
