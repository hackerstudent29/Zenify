import { create } from 'zustand';
import { persist } from 'zustand/middleware';

interface User {
  id: string;
  email: string;
  name?: string;
  username?: string;
  avatarUrl?: string;
  role: string;
  createdAt?: string; // Add createdAt
  country?: string;
  age?: number;
  preferences?: {
    onboardingCompleted?: boolean;
    onboardingCompletedAt?: string | null;
    languages?: string[];
    preferredGenres?: string[];
    favoriteArtists?: Array<{ id: string; name: string; image?: string; source?: string }>;
    audioQuality?: string;
    crossfade?: boolean;
    autoplay?: boolean;
    normalizeVolume?: boolean;
    explicitFilter?: boolean;
    accentColor?: string;
    emailNotifications?: boolean;
    newReleaseAlerts?: boolean;
    playlistUpdates?: boolean;
    weeklySummaryEmail?: boolean;
    listeningActivity?: boolean;
  };
}

interface AuthState {
  user: User | null;
  isAuthenticated: boolean;
  accessToken: string | null;
  refreshToken: string | null;
  login: (user: User, accessToken: string, refreshToken?: string | null) => void;
  logout: () => void;
  updateUser: (user: Partial<User>) => void;
}

export const useAuthStore = create<AuthState>()(
  persist(
    (set) => ({
      user: null,
      isAuthenticated: false,
      accessToken: null,
      refreshToken: null,
      login: (user, accessToken, refreshToken) => set((state) => ({
        user: { ...state.user, ...user, preferences: user.preferences ?? state.user?.preferences },
        isAuthenticated: true,
        accessToken,
        refreshToken: refreshToken !== undefined ? refreshToken : state.refreshToken,
      })),
      logout: () => {
        if (typeof window !== 'undefined') {
          try {
            window.dispatchEvent(new CustomEvent('zenify:auth-logout'));
            window.dispatchEvent(new CustomEvent('zenify:preferences-updated'));
          } catch {}
        }
        set({ user: null, isAuthenticated: false, accessToken: null, refreshToken: null });
      },
      updateUser: (userData) => set((state) => ({
        user: state.user ? { ...state.user, ...userData } : null
      })),
    }),
    {
      name: 'auth-storage',
      partialize: (state) => ({
        user: state.user,
        isAuthenticated: state.isAuthenticated,
        accessToken: state.accessToken,
        refreshToken: state.refreshToken,
      }),
    }
  )
);

if (typeof window !== 'undefined') {
  (window as any).__ZENIFY_AUTH_STORE__ = useAuthStore;
}
