"use client";

import { useState } from "react";
import { useForm } from "react-hook-form";
import { zodResolver } from "@hookform/resolvers/zod";
import * as z from "zod";
import { useAuthStore } from "@/store/authStore";
import api from "@/lib/api";
import notify from "@/lib/notify";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Avatar, AvatarFallback, AvatarImage } from "@/components/ui/avatar";
import { CheckCircle2 } from "lucide-react";
import { getMediaUrl } from "@/lib/utils";
import { ZenLoading } from "@/components/ui/ZenLoading";

const profileSchema = z.object({
  name: z.string().min(2, "Name must be at least 2 characters"),
  username: z
    .string()
    .min(3, "Username must be at least 3 characters")
    .regex(/^[a-zA-Z0-9_]+$/, "Only letters, numbers and underscores allowed"),
});

export function ProfileSection() {
  const { user, updateUser } = useAuthStore();
  const [isLoading, setIsLoading] = useState(false);

  const {
    register,
    handleSubmit,
    reset,
    formState: { errors, isDirty },
  } = useForm({
    resolver: zodResolver(profileSchema),
    defaultValues: {
      name: user?.name || "",
      username: user?.username || user?.email?.split("@")[0] || "",
    },
  });

  const onSubmit = async (data: any) => {
    setIsLoading(true);
    try {
      await api.patch("auth/profile", data);
      updateUser(data);
      reset(data);
      notify("Profile updated successfully", "success");
    } catch (error) {
      console.error("Failed to update profile", error);
      notify("Failed to update profile", "error");
    } finally {
      setIsLoading(false);
    }
  };

  const handleAvatarUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    if (!e.target.files?.[0]) return;
    const formData = new FormData();
    formData.append("avatar", e.target.files[0]);
    try {
      const res = await api.post("auth/avatar", formData);
      updateUser({ avatarUrl: res.data.avatarUrl });
      notify("Photo updated", "success");
    } catch (error) {
      console.error("Avatar upload failed", error);
      notify("Failed to upload photo", "error");
    }
  };

  const handleRemoveAvatar = async () => {
    try {
      await api.patch("auth/profile", { avatarUrl: null });
      updateUser({ avatarUrl: undefined });
      notify("Photo removed", "success");
    } catch (error) {
      console.error("Failed to remove avatar", error);
    }
  };

  return (
    <div className="space-y-8">
      {/* Photo row — open hairline macOS style */}
      <div className="flex flex-col gap-5 border-b border-white/[0.07] pb-7 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-4">
          <Avatar className="h-16 w-16 rounded-full bg-white/[0.07] ring-1 ring-inset ring-white/[0.12]">
            <AvatarImage src={getMediaUrl(user?.avatarUrl)} className="object-cover" />
            <AvatarFallback className="bg-white/[0.07] text-xl font-semibold uppercase text-white/80">
              {user?.username?.[0] || user?.name?.[0] || user?.email[0]}
            </AvatarFallback>
          </Avatar>
          <div>
            <p className="text-[14px] font-medium text-white">Profile Photo</p>
            <p className="mt-0.5 text-[12.5px] text-white/45">JPG, GIF, or PNG · Max 5 MB</p>
          </div>
        </div>

        <div className="flex items-center gap-2">
          <Button
            type="button"
            variant="secondary"
            className="relative h-8 cursor-pointer overflow-hidden rounded-full border-0 bg-white/[0.09] px-4 text-[12.5px] font-medium text-white transition-colors hover:bg-white/[0.15]"
          >
            Choose Photo
            <input
              type="file"
              className="absolute inset-0 cursor-pointer opacity-0"
              onChange={handleAvatarUpload}
              accept="image/*"
            />
          </Button>
          {user?.avatarUrl && (
            <Button
              type="button"
              variant="ghost"
              onClick={handleRemoveAvatar}
              className="h-8 cursor-pointer rounded-full px-3 text-[12.5px] font-medium text-[#ff6961] hover:bg-[#ff453a]/10 hover:text-[#ff6961]"
            >
              Remove
            </Button>
          )}
        </div>
      </div>

      {/* Form — open hairline key-value rows (macOS System Settings) */}
      <form onSubmit={handleSubmit(onSubmit)} className="divide-y divide-white/[0.07]">
        <div className="grid grid-cols-1 gap-2 py-4 sm:grid-cols-3 sm:items-center sm:gap-6">
          <label className="text-[13.5px] font-medium text-white/70">Display Name</label>
          <div className="sm:col-span-2">
            <Input
              {...register("name")}
              placeholder="Enter your name"
              className="h-10 rounded-xl border border-white/[0.09] bg-white/[0.04] px-3.5 text-[14px] text-white placeholder:text-white/30 focus-visible:border-white/25 focus-visible:ring-0"
            />
            {errors.name && (
              <p className="mt-1.5 text-[12px] text-[#ff6961]">{errors.name.message as string}</p>
            )}
          </div>
        </div>

        <div className="grid grid-cols-1 gap-2 py-4 sm:grid-cols-3 sm:items-center sm:gap-6">
          <label className="text-[13.5px] font-medium text-white/70">Username</label>
          <div className="sm:col-span-2">
            <div className="relative">
              <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-[14px] text-white/35">
                @
              </span>
              <Input
                {...register("username")}
                placeholder="username"
                className="h-10 rounded-xl border border-white/[0.09] bg-white/[0.04] pl-8 pr-3.5 text-[14px] text-white placeholder:text-white/30 focus-visible:border-white/25 focus-visible:ring-0"
              />
            </div>
            {errors.username && (
              <p className="mt-1.5 text-[12px] text-[#ff6961]">{errors.username.message as string}</p>
            )}
          </div>
        </div>

        <div className="grid grid-cols-1 gap-2 py-4 sm:grid-cols-3 sm:items-center sm:gap-6">
          <label className="text-[13.5px] font-medium text-white/70">Email Address</label>
          <div className="relative sm:col-span-2">
            <Input
              value={user?.email || ""}
              readOnly
              className="h-10 cursor-not-allowed rounded-xl border border-white/[0.06] bg-white/[0.02] pl-3.5 pr-10 text-[14px] text-white/50"
            />
            <CheckCircle2
              size={15}
              className="absolute right-3.5 top-1/2 -translate-y-1/2 text-[#30d158]"
            />
          </div>
        </div>

        <div className="flex justify-end pt-6">
          <Button
            type="submit"
            disabled={isLoading || !isDirty}
            className="h-9 min-w-[128px] cursor-pointer rounded-full bg-white px-6 text-[13px] font-semibold text-black transition-opacity hover:bg-white/90 disabled:cursor-default disabled:opacity-35"
          >
            {isLoading ? (
              <ZenLoading size="xs" />
            ) : isDirty ? (
              "Save Changes"
            ) : (
              "Saved"
            )}
          </Button>
        </div>
      </form>
    </div>
  );
}
