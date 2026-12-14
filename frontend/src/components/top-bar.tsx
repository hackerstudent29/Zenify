import { GlobalTooltip } from "@/components/shared/GlobalTooltip";
"use client";

import React, { useState } from "react";
import {
  Bell,
  User as UserIcon,
  ChevronLeft,
  Settings,
  Info,
  LogOut,
  LogIn,
  FileText,
  Shield,
  Sparkles,
  Database,
  Smartphone,
} from "lucide-react";
import { useAuthStore } from "@/store/authStore";
import { useUIStore } from "@/store/ui";
import { useNotificationStore } from "@/store/notificationStore";
import { AnimatedDropdown } from "@/components/ui/animated-dropdown";
import { useRouter, usePathname } from "next/navigation";
import { getMediaUrl } from "@/lib/utils";
import { motion, AnimatePresence } from "framer-motion";
import { useIsMobile } from "@/hooks/useIsMobile";
import { ZenifyLogo } from "./shared/ZenifyLogo";


export function TopBar() {
  const isMobile = useIsMobile();
  const stickyPageTitle = useUIStore((state) => state.stickyPageTitle);
  const user = useAuthStore(state => state.user);
  const router = useRouter();
  const pathname = usePathname();

  const isDockPage =
    pathname === "/" ||
    pathname === "/search" ||
    pathname === "/liked" ||
    pathname === "/library";

  return (
    <div className="h-full px-4 md:px-6 flex items-center justify-between gap-6 relative pt-[env(safe-area-inset-top,0px)]">
      {/* Left side: Navigation / Logo + Universal Back Button + Sticky Title */}
      <div className="flex items-center gap-2.5 md:gap-3 shrink-0">
        {/* Mobile Logo on Dock Pages */}
        {isMobile && isDockPage && (
          <div
            className="flex items-center gap-2 group cursor-pointer shrink-0"
            onClick={() => router.push("/")}
          >
            <ZenifyLogo size={40} />
          </div>
        )}

        {/* Universal Back Button (desktop, tablet, mobile) */}
        {!isDockPage && (
          <button
            type="button"
            onClick={() => router.back()}
            aria-label="Go back"
            title="Go back"
            className="sp-glass-btn group"
          >
            <ChevronLeft size={18} strokeWidth={2.5} className="text-white/80 transition-transform group-hover:-translate-x-0.5" />
          </button>
        )}

        {/* Sticky Title swap on scroll */}
        <AnimatePresence mode="wait">
          {stickyPageTitle ? (
            <motion.div
              key="sticky-title"
              initial={{ opacity: 0, y: 24 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: 24 }}
              transition={{ duration: 0.4, ease: [0.16, 1, 0.3, 1] }}
              className="flex items-center shrink-0"
            >
              <span className="text-[14px] md:text-base font-bold font-sans text-white tracking-tight truncate max-w-[240px] drop-shadow-md glass-panel px-4 py-1.5 rounded-full">
                {stickyPageTitle}
              </span>
            </motion.div>
          ) : null}
        </AnimatePresence>
      </div>

      {/* Mobile account access and desktop app download */}
      <div className="flex flex-1 justify-end items-center gap-2 md:gap-4 shrink-0">
        {isMobile ? (
          <AccountMenu />
        ) : (
          <>
            {/* Download Mobile App Quick Button */}
            <GlobalTooltip content="Download Mobile App (APK)" side="bottom">
              <button
                onClick={() => router.push("/download")}
                className="flex items-center gap-1.5 px-3 h-8 rounded-full border border-white/10 bg-white/5 hover:bg-white/10 text-white active:scale-95 transition-all shadow-sm cursor-pointer"
              >
                <Smartphone size={14} className="text-brand" />
                <span className="hidden xl:inline text-[11px] font-bold uppercase tracking-wider text-zinc-300">Get App</span>
              </button>
            </GlobalTooltip>

            {!user && (
              <button
                onClick={() => router.push("/login")}
                className="h-10 px-5 rounded-xl bg-zinc-900 hover:bg-zinc-800 border border-white/10 text-brand text-[10px] font-bold uppercase tracking-widest transition-all active:scale-95 flex items-center justify-center gap-2 cursor-pointer shadow-sm"
              >
                <LogIn size={13} className="text-brand" />
                <span>Log In</span>
              </button>
            )}

          </>
        )}
      </div>
    </div>
  );
}


export function AccountMenu({ sidebar = false }: { sidebar?: boolean }) {
  const { user, logout } = useAuthStore();
  const [avatarError, setAvatarError] = useState(false);
  const router = useRouter();
  const unread = useNotificationStore(state => state.unreadCount);
  return (
          <AnimatedDropdown
            align={sidebar ? "start" : "end"}
            side={sidebar ? "top" : "bottom"}
            contentClassName="w-56 mt-2 z-[9999] bg-black/40 backdrop-blur-xl border-white/10 shadow-2xl"
            trigger={sidebar ? (
              <button id="tour-profile" data-tour="profile" className="zen-account" aria-label="Account menu">
                {user?.avatarUrl && !avatarError ? (
                  <img className="zen-account-avatar object-cover" src={getMediaUrl(user.avatarUrl)} alt="" onError={() => setAvatarError(true)} />
                ) : (
                  <svg className="zen-account-avatar" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                    <circle cx="12" cy="12" r="11" fill="none" stroke="currentColor" strokeWidth="1.7"/>
                    <circle cx="12" cy="9" r="4"/>
                    <path d="M3.6 19c1-5.7 15.8-5.7 16.8 0A11 11 0 0 1 3.6 19"/>
                  </svg>
                )}
                <span className="truncate">{user?.name || user?.username || user?.email || "Account"}</span>
                {unread > 0 && <span className="size-2 bg-brand rounded-full" />}
              </button>
            ) :
              <button className="w-10 h-10 rounded-full border border-white/10 bg-white/5 flex items-center justify-center overflow-hidden hover:bg-white/10 active:scale-95 transition-all shadow-xl backdrop-blur-md relative outline-none">
                                  {user?.avatarUrl && !avatarError ? (
                    <img 
                      src={getMediaUrl(user.avatarUrl)} 
                      className="w-full h-full object-cover" 
                      alt=""
                      onError={() => setAvatarError(true)} 
                    />
                  ) : (
                    <span className="text-xs font-semibold text-zinc-300 uppercase">
                      {user?.name?.[0] || user?.username?.[0] || user?.email?.[0] || <UserIcon size={16} className="text-zinc-400" />}
                    </span>
                  )}
                {unread > 0 && (
                  <span className="absolute top-0 right-0 w-2.5 h-2.5 bg-brand rounded-full border border-black" />
                )}
              </button>
            }
            items={
              user
                ? [
                    ...(user?.role === "ADMIN"
                      ? [
                          {
                            id: "admin-console",
                            label: "Admin Console",
                            icon: <Database size={16} className="text-brand" />,
                            className: "text-brand hover:text-brand font-semibold",
                            onClick: () => router.push("/admin"),
                          },
                          { id: "divider-admin-mob", isSeparator: true },
                        ]
                      : []),
                    { id: "profile", label: "Profile", icon: <UserIcon size={16} />, onClick: () => router.push("/profile") },
                    {
                      id: "notifications",
                      label: "Notifications",
                      icon: (
                        <div className="relative">
                          <Bell size={16} />
                          {unread > 0 && (
                            <span className="absolute -top-1 -right-1 w-2.5 h-2.5 bg-brand rounded-full border border-black" />
                          )}
                        </div>
                      ),
                      onClick: () => useUIStore.getState().toggleNotifications(),
                    },
                    { id: "settings", label: "Settings", icon: <Settings size={16} />, onClick: () => useUIStore.getState().openSettings() },
                    { id: "download-app", label: "Download App (APK)", icon: <Smartphone size={16} className="text-brand" />, onClick: () => router.push("/download") },
                    { id: "about-creator", label: "About Creator", icon: <Info size={16} />, onClick: () => router.push("/about") },
                    { id: "about-zenify", label: "About Zenify", icon: <Sparkles size={16} className="text-white" />, onClick: () => router.push("/about-zenify") },
                    { id: "terms", label: "Terms of Service", icon: <FileText size={16} />, onClick: () => router.push("/terms") },
                    { id: "privacy", label: "Privacy Policy", icon: <Shield size={16} />, onClick: () => router.push("/privacy") },
                                        { id: "divider-logout", isSeparator: true },
                    {
                      id: "logout",
                      label: "Log Out",
                      icon: <LogOut size={16} className="text-red-400" />,
                      className: "text-red-400 hover:text-red-400 hover:bg-red-500/10",
                      onClick: () => {
                        logout();
                        router.push("/login");
                      },
                    },
                  ]
                : [
                    { id: "download-app", label: "Download App (APK)", icon: <Smartphone size={16} className="text-brand" />, onClick: () => router.push("/download") },
                    { id: "about-creator", label: "About Creator", icon: <Info size={16} />, onClick: () => router.push("/about") },
                    { id: "about-zenify", label: "About Zenify", icon: <Sparkles size={16} className="text-white" />, onClick: () => router.push("/about-zenify") },
                    { id: "terms", label: "Terms of Service", icon: <FileText size={16} />, onClick: () => router.push("/terms") },
                    { id: "privacy", label: "Privacy Policy", icon: <Shield size={16} />, onClick: () => router.push("/privacy") },
                    { id: "divider-login", isSeparator: true },
                    { id: "login", label: "Log In", icon: <LogIn size={16} className="text-brand" />, className: "text-brand font-bold", onClick: () => router.push("/login") },
                  ]
            }
          />
  );
}
