import "./globals.css";
import Providers from "../components/providers";
import AppLayout from "@/components/app-layout";
import AuthGuard from "@/components/auth-guard";
import { GlobalNotification } from "@/components/shared/GlobalNotification";
import { NotificationListener } from "@/components/shared/NotificationListener";
import { GlobalLoginSplash } from "@/components/auth/GlobalLoginSplash";
import { CookieConsentBanner } from "@/components/shared/CookieConsentBanner";
import { AppMigrationNotice } from "@/components/shared/AppMigrationNotice";
import { useUIStore } from "@/store/ui";
import { usePathname } from "next/navigation";

function GlobalMigrationBanner() {
  const pathname = usePathname();
  const isHidden =
    pathname === "/login" ||
    pathname === "/register" ||
    pathname?.startsWith("/updates") ||
    pathname?.startsWith("/android");
  if (isHidden) return null;
  return <AppMigrationNotice variant="floating" />;
}

function FloatingNotices() {
  const playerOpen = useUIStore(s => s.isFullScreenPlayerOpen);
  return <div hidden={playerOpen} className="zen-floating-notices">
    <CookieConsentBanner />
    <GlobalMigrationBanner />
  </div>;
}

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  const pathname = usePathname();
  const isStandalone =
    pathname?.startsWith("/updates") ||
    pathname?.startsWith("/android") ||
    pathname?.startsWith("/login") ||
    pathname?.startsWith("/register");

  if (isStandalone) {
    return (
      <Providers>
        <div className="min-h-screen w-full bg-[#030303]">
          {children}
        </div>
      </Providers>
    );
  }

  return (
    <>
      <GlobalNotification />
      <Providers>
        <AuthGuard>
          <AppLayout>
            {children}
          </AppLayout>
          <GlobalLoginSplash />
          <NotificationListener />
          <FloatingNotices />
        </AuthGuard>
      </Providers>
    </>
  );
}
