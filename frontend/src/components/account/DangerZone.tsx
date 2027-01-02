"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { AlertCircle, Trash2 } from "lucide-react";
import { ZenLoading } from "@/components/ui/ZenLoading";
import api from "@/lib/api";
import { useAuthStore } from "@/store/authStore";
import { useRouter } from "next/navigation";

export function DangerZone() {
  const [confirmText, setConfirmText] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const { logout } = useAuthStore();
  const router = useRouter();

  const handleDeleteAccount = async () => {
    if (confirmText !== "DELETE") return;
    setIsLoading(true);
    try {
      await api.delete("/auth/account");
      logout();
      router.push("/");
    } catch (error) {
      console.error("Account deletion failed", error);
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <div className="divide-y divide-white/[0.07]">
      <div className="flex flex-col gap-4 py-4 sm:flex-row sm:items-center sm:justify-between">
        <div className="max-w-md">
          <p className="text-[14px] font-medium text-white">Delete Account</p>
          <p className="mt-0.5 text-[12.5px] leading-relaxed text-white/45">
            Permanently remove your profile, playlists, liked songs, and listening history. This action cannot be undone.
          </p>
        </div>

        <Dialog>
          <DialogTrigger asChild>
            <Button
              variant="outline"
              className="h-8 w-fit shrink-0 cursor-pointer rounded-full border-[#ff453a]/30 bg-transparent px-4 text-[12.5px] font-medium text-[#ff6961] shadow-none transition-colors hover:bg-[#ff453a]/10 hover:text-[#ff6961]"
            >
              Delete Account
            </Button>
          </DialogTrigger>
          <DialogContent className="max-w-sm overflow-hidden rounded-2xl border border-[#ff453a]/25 bg-[#1c1c1e] p-6 text-white shadow-2xl">
            <DialogHeader className="items-center space-y-1.5 text-center">
              <div className="mb-2 flex h-11 w-11 items-center justify-center rounded-full bg-[#ff453a]/15 text-[#ff6961]">
                <AlertCircle size={20} strokeWidth={1.85} />
              </div>
              <DialogTitle className="text-[18px] font-semibold tracking-[-0.02em] text-white">
                Delete Account
              </DialogTitle>
              <DialogDescription className="px-2 text-[12.5px] leading-relaxed text-white/50">
                This action is permanent. All of your playlists, favorites, and account data will be erased.
              </DialogDescription>
            </DialogHeader>

            <div className="mt-5 space-y-4">
              <div className="space-y-1.5 text-center">
                <label className="block text-[11.5px] font-medium text-white/50">
                  Type <span className="font-mono font-semibold text-white">DELETE</span> to confirm
                </label>
                <Input
                  value={confirmText}
                  onChange={(e) => setConfirmText(e.target.value)}
                  placeholder="DELETE"
                  className="h-11 rounded-xl border border-white/[0.1] bg-white/[0.04] text-center font-mono text-[14px] font-semibold tracking-[0.18em] text-[#ff6961] focus-visible:border-[#ff453a]/50 focus-visible:ring-0"
                />
              </div>

              <Button
                disabled={confirmText !== "DELETE" || isLoading}
                onClick={handleDeleteAccount}
                className="flex h-10 w-full cursor-pointer items-center justify-center gap-2 rounded-full bg-[#ff453a] text-[13px] font-semibold text-white shadow-none transition-opacity hover:bg-[#ff453a]/90 disabled:opacity-35"
              >
                {isLoading ? (
                  <ZenLoading size="xs" />
                ) : (
                  <>
                    <Trash2 size={15} />
                    <span>Permanently Delete</span>
                  </>
                )}
              </Button>
            </div>
          </DialogContent>
        </Dialog>
      </div>
    </div>
  );
}
