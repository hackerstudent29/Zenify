"use client";

import { useState } from "react";
import { useForm } from "react-hook-form";
import { zodResolver } from "@hookform/resolvers/zod";
import * as z from "zod";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { ShieldCheck, CheckCircle2 } from "lucide-react";
import { ZenLoading } from "@/components/ui/ZenLoading";
import api from "@/lib/api";
import notify from "@/lib/notify";
import { useAuthStore } from "@/store/authStore";

const passwordSchema = z
  .object({
    newPassword: z.string().min(8, "Password must be at least 8 characters"),
    confirmPassword: z.string(),
    otp: z.string().length(6, "OTP must be 6 digits"),
  })
  .refine((data) => data.newPassword === data.confirmPassword, {
    message: "Passwords do not match",
    path: ["confirmPassword"],
  });

export function SecuritySection() {
  const { user } = useAuthStore();
  const [isLoading, setIsLoading] = useState(false);
  const [otpSent, setOtpSent] = useState(false);
  const [sendingOtp, setSendingOtp] = useState(false);
  const [isDialogOpen, setIsDialogOpen] = useState(false);

  const {
    register,
    handleSubmit,
    reset,
    formState: { errors },
  } = useForm({
    resolver: zodResolver(passwordSchema),
  });

  const handleRequestPasswordOTP = async () => {
    setSendingOtp(true);
    try {
      await api.post("auth/request-otp", { email: user?.email });
      setOtpSent(true);
      notify("Verification code sent to your email", "success");
    } catch (error) {
      console.error("Failed to send OTP", error);
      notify("Failed to send security code", "error");
    } finally {
      setSendingOtp(false);
    }
  };

  const onPasswordSubmit = async (data: any) => {
    setIsLoading(true);
    try {
      await api.put("auth/password", data);
      reset();
      setOtpSent(false);
      setIsDialogOpen(false);
      notify("Password updated successfully", "success");
    } catch (error: any) {
      console.error("Password change failed", error);
      notify(error.response?.data?.message || "Verification failed. Check your security code.", "error");
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <div className="divide-y divide-white/[0.07]">
      {/* Password row */}
      <div className="flex flex-col gap-4 py-4 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <p className="text-[14px] font-medium text-white">Password</p>
          <p className="mt-0.5 text-[12.5px] text-white/45">
            Update your password using a one-time email verification code.
          </p>
        </div>

        <Dialog open={isDialogOpen} onOpenChange={setIsDialogOpen}>
          <DialogTrigger asChild>
            <Button
              variant="secondary"
              className="h-8 w-fit cursor-pointer rounded-full border-0 bg-white/[0.09] px-4 text-[12.5px] font-medium text-white transition-colors hover:bg-white/[0.15]"
            >
              Change Password
            </Button>
          </DialogTrigger>
          <DialogContent className="max-w-sm overflow-hidden rounded-2xl border border-white/[0.1] bg-[#1c1c1e] p-6 text-white shadow-2xl">
            <DialogHeader className="items-center space-y-1 text-center">
              <div className="mb-2 flex h-11 w-11 items-center justify-center rounded-full bg-white/[0.07] text-[#fa233b]">
                <ShieldCheck size={20} strokeWidth={1.8} />
              </div>
              <DialogTitle className="text-[18px] font-semibold tracking-[-0.02em] text-white">
                Verify Identity
              </DialogTitle>
              <p className="text-[12.5px] text-white/50">
                We&apos;ll send a 6-digit code to your email.
              </p>
            </DialogHeader>

            {!otpSent ? (
              <div className="mt-5 space-y-4">
                <div className="rounded-xl border border-white/[0.07] bg-white/[0.03] px-4 py-3 text-center">
                  <p className="text-[11px] font-medium text-white/40">Email</p>
                  <p className="mt-0.5 text-[13.5px] font-medium text-white">{user?.email}</p>
                </div>
                <Button
                  onClick={handleRequestPasswordOTP}
                  disabled={sendingOtp}
                  className="h-10 w-full cursor-pointer rounded-full bg-white text-[13px] font-semibold text-black hover:bg-white/90"
                >
                  {sendingOtp ? <ZenLoading size="xs" /> : "Send Code"}
                </Button>
              </div>
            ) : (
              <form onSubmit={handleSubmit(onPasswordSubmit)} className="mt-5 space-y-3.5">
                <div className="space-y-1.5">
                  <Label className="text-[12px] font-medium text-white/60">New Password</Label>
                  <Input
                    type="password"
                    {...register("newPassword")}
                    placeholder="At least 8 characters"
                    className="h-10 rounded-xl border border-white/[0.09] bg-white/[0.04] px-3.5 text-[13.5px] text-white focus-visible:border-white/25 focus-visible:ring-0"
                  />
                  {errors.newPassword && (
                    <p className="text-[11.5px] text-[#ff6961]">{errors.newPassword.message as string}</p>
                  )}
                </div>

                <div className="space-y-1.5">
                  <Label className="text-[12px] font-medium text-white/60">Confirm Password</Label>
                  <Input
                    type="password"
                    {...register("confirmPassword")}
                    placeholder="Re-enter password"
                    className="h-10 rounded-xl border border-white/[0.09] bg-white/[0.04] px-3.5 text-[13.5px] text-white focus-visible:border-white/25 focus-visible:ring-0"
                  />
                  {errors.confirmPassword && (
                    <p className="text-[11.5px] text-[#ff6961]">{errors.confirmPassword.message as string}</p>
                  )}
                </div>

                <div className="space-y-1.5">
                  <Label className="block text-center text-[12px] font-medium text-white/60">
                    6-Digit Code
                  </Label>
                  <Input
                    type="text"
                    maxLength={6}
                    {...register("otp")}
                    placeholder="000000"
                    className="h-12 rounded-xl border border-white/[0.09] bg-white/[0.05] text-center font-mono text-xl font-semibold tracking-[0.45em] text-white focus-visible:border-white/25 focus-visible:ring-0"
                  />
                  {errors.otp && (
                    <p className="text-center text-[11.5px] text-[#ff6961]">{errors.otp.message as string}</p>
                  )}
                </div>

                <Button
                  type="submit"
                  disabled={isLoading}
                  className="mt-2 h-10 w-full cursor-pointer rounded-full bg-white text-[13px] font-semibold text-black hover:bg-white/90"
                >
                  {isLoading ? <ZenLoading size="xs" /> : "Save Password"}
                </Button>

                <button
                  type="button"
                  onClick={() => setOtpSent(false)}
                  className="w-full cursor-pointer py-1.5 text-center text-[12px] text-white/45 transition-colors hover:text-white"
                >
                  Resend Code
                </button>
              </form>
            )}
          </DialogContent>
        </Dialog>
      </div>

      {/* Email verification status row */}
      <div className="flex items-center justify-between gap-4 py-4">
        <div>
          <p className="text-[14px] font-medium text-white">Email Verification</p>
          <p className="mt-0.5 text-[12.5px] text-white/45">{user?.email}</p>
        </div>
        <span className="inline-flex items-center gap-1.5 text-[12.5px] font-medium text-[#30d158]">
          <CheckCircle2 size={15} strokeWidth={2} />
          Verified
        </span>
      </div>
    </div>
  );
}
