import { create } from 'zustand';
import React from 'react';

import { Track } from './player';

export type NotificationType = 'success' | 'error' | 'warning' | 'info';

export interface ShareCardPayload {
  track?: any;
  album?: any;
  artist?: any;
  playlist?: any;
  lyricsLines?: string[];
  type: 'track' | 'album' | 'artist' | 'playlist' | 'lyrics';
}

export interface ToastNotification {
  id: string;
  msg: string;
  type: NotificationType;
  title?: string;
  duration?: number;
  onUndo?: () => void;
  undoLabel?: string;
}

interface UIState {
  isSidebarCollapsed: boolean;
  isDownloadModalOpen: boolean;
  downloadTrack: Track | null;
  isPlayerMinimized: boolean;
  isFullScreenPlayerOpen: boolean;
  isCarModeOpen: boolean;
  setIsCarModeOpen: (open: boolean) => void;
  isShareSheetOpen: boolean;
  sharePayload: ShareCardPayload | null;
  openShareSheet: (payload: ShareCardPayload) => void;
  closeShareSheet: () => void;
  isAudioFxOpen: boolean;
  isQueueOpen: boolean;
  isLyricsOpen: boolean;
  isNotificationsOpen: boolean;
  isNativePlayerOpen: boolean;
  isSettingsOpen: boolean;
  setSettingsOpen: (open: boolean) => void;
  openSettings: () => void;
  closeSettings: () => void;
  toggleSettings: () => void;
  setIsNotificationsOpen: (open: boolean) => void;
  openNotifications: () => void;
  closeNotifications: () => void;
  toggleNotifications: () => void;
  reducedMotion: boolean;
  setReducedMotion: (reduced: boolean) => void;
  coloredBackground: boolean;
  setColoredBackground: (enabled: boolean) => void;
  toast: ToastNotification | null;
  showToast: (msg: string, type?: NotificationType, options?: { title?: string; duration?: number }) => void;
  showToastWithUndo: (msg: string, onUndo: () => void, undoLabel?: string) => void;
  showNotification: (msg: string, type?: NotificationType, options?: { title?: string; duration?: number }) => void;
  hideToast: () => void;
  /** Title to show in the TopBar when the page hero has scrolled out of view */
  stickyPageTitle: string | null;
  setStickyPageTitle: (title: string | null) => void;
  pageCoverUrl: string | null;
  setPageCoverUrl: (url: string | null) => void;
  pageCovers: string[] | null;
  setPageCovers: (covers: string[] | null) => void;
  confirmModal: {
    isOpen: boolean;
    title: string;
    message: React.ReactNode;
    onConfirm: () => void;
    confirmText?: string;
    cancelText?: string;
    type?: 'danger' | 'info';
  };
  showLoginSplash: boolean;
  setShowLoginSplash: (show: boolean) => void;
  setPlayerMinimized: (minimized: boolean) => void;
  setFullScreenPlayerOpen: (open: boolean) => void;
  setAudioFxOpen: (open: boolean) => void;
  setIsQueueOpen: (open: boolean) => void;
  setIsLyricsOpen: (open: boolean) => void;
  setNativePlayerOpen: (open: boolean) => void;
  setSidebarCollapsed: (collapsed: boolean) => void;
  openDownloadModal: (track: Track) => void;
  closeDownloadModal: () => void;
  addToPlaylistTrack: any | null;
  openAddToPlaylistModal: (track: any) => void;
  closeAddToPlaylistModal: () => void;
  openConfirmModal: (config: {
    title: string;
    message: React.ReactNode;
    onConfirm: () => void;
    confirmText?: string;
    cancelText?: string;
    type?: 'danger' | 'info';
  }) => void;
  closeConfirmModal: () => void;
}

const getInitialReducedMotion = (): boolean => {
  if (typeof window === 'undefined') return false;
  const saved = localStorage.getItem('zenify_reduced_motion');
  const isReduced = saved !== null ? saved === 'true' : false;
  if (isReduced && typeof document !== 'undefined') {
    document.documentElement.classList.add('reduce-motion');
  }
  return isReduced;
};

const getInitialColoredBackground = (): boolean => {
  if (typeof window === 'undefined') return false;
  const saved = localStorage.getItem('zenify_colored_background');
  return saved !== null ? saved === 'true' : false;
};

export const useUIStore = create<UIState>((set, get) => ({
  isSidebarCollapsed: false,
  isDownloadModalOpen: false,
  downloadTrack: null,
  isPlayerMinimized: false,
  isFullScreenPlayerOpen: false,
  isCarModeOpen: false,
  setIsCarModeOpen: (open) => set({ isCarModeOpen: open }),
  isShareSheetOpen: false,
  sharePayload: null,
  openShareSheet: (payload) => set({ isShareSheetOpen: true, sharePayload: payload }),
  closeShareSheet: () => set({ isShareSheetOpen: false, sharePayload: null }),
  isAudioFxOpen: false,
  isQueueOpen: false,
  isLyricsOpen: false,
  isNativePlayerOpen: false,
  isNotificationsOpen: false,
  setIsNotificationsOpen: (open) => set((state) => ({ isNotificationsOpen: open, ...(open ? { isQueueOpen: false, isLyricsOpen: false, isAudioFxOpen: false } : {}) })),
  openNotifications: () => set({ isNotificationsOpen: true, isQueueOpen: false, isLyricsOpen: false, isAudioFxOpen: false }),
  closeNotifications: () => set({ isNotificationsOpen: false }),
  toggleNotifications: () => set((state) => ({ isNotificationsOpen: !state.isNotificationsOpen, ...(!state.isNotificationsOpen ? { isQueueOpen: false, isLyricsOpen: false, isAudioFxOpen: false } : {}) })),
  isSettingsOpen: false,
  setSettingsOpen: (open) => set({ isSettingsOpen: open }),
  openSettings: () => set({ isSettingsOpen: true }),
  closeSettings: () => set({ isSettingsOpen: false }),
  toggleSettings: () => set((state) => ({ isSettingsOpen: !state.isSettingsOpen })),
  reducedMotion: getInitialReducedMotion(),
  coloredBackground: getInitialColoredBackground(),
  setColoredBackground: (enabled: boolean) => {
    if (typeof window !== 'undefined') {
      localStorage.setItem('zenify_colored_background', String(enabled));
    }
    set({ coloredBackground: enabled });
  },
  setReducedMotion: (reduced: boolean) => {
    if (typeof window !== 'undefined') {
      localStorage.setItem('zenify_reduced_motion', String(reduced));
      if (typeof document !== 'undefined') {
        document.documentElement.classList.toggle('reduce-motion', reduced);
      }
    }
    set({ reducedMotion: reduced });
  },
  toast: null,
  showNotification: (msg, type = 'success', options) => {
    if (!msg) return;
    const current = get().toast;
    // Prevent duplicate notification flooding
    if (current && current.msg === msg && current.type === type) {
      return;
    }
    const id = Date.now().toString() + Math.random().toString(36).substring(2, 6);
    const duration = options?.duration || 3200;
    set({ toast: { id, msg, type, title: options?.title || 'Zenify', duration } });
    setTimeout(() => {
      set((state) => (state.toast?.id === id ? { toast: null } : state));
    }, duration);
  },
  showToast: (msg, type = 'success', options) => {
    get().showNotification(msg, type, options);
  }, 
  showToastWithUndo: (msg, onUndo, undoLabel = 'Undo') => {
    if (!msg) return;
    const id = Date.now().toString() + Math.random().toString(36).substring(2, 6);
    const duration = 5000;
    set({ toast: { id, msg, type: 'info', duration, onUndo, undoLabel } });
    setTimeout(() => {
      set((state) => (state.toast?.id === id ? { toast: null } : state));
    }, duration);
  },

  hideToast: () => set({ toast: null }),
  stickyPageTitle: null,
  setStickyPageTitle: (title) => set({ stickyPageTitle: title }),
  pageCoverUrl: null,
  setPageCoverUrl: (url) => set((state) => state.pageCoverUrl === url ? state : { pageCoverUrl: url }),
  pageCovers: null,
  setPageCovers: (covers) => set((state) => {
    if (!covers && !state.pageCovers) return state;
    if (covers && state.pageCovers && covers.length === state.pageCovers.length && covers.every((c, i) => c === state.pageCovers![i])) {
      return state;
    }
    return { pageCovers: covers };
  }),
  confirmModal: {
    isOpen: false,
    title: '',
    message: '',
    onConfirm: () => { },
  },
  showLoginSplash: false,
  setShowLoginSplash: (show) => set({ showLoginSplash: show }),
  setPlayerMinimized: (minimized) => set({ isPlayerMinimized: minimized }),
  setFullScreenPlayerOpen: (open) => set({ isFullScreenPlayerOpen: open, ...(!open ? { isAudioFxOpen: false, isQueueOpen: false } : {}) }),
  setAudioFxOpen: (open) => set((state) => ({ isAudioFxOpen: open, ...(open ? { ...(!state.isFullScreenPlayerOpen ? { isLyricsOpen: false } : {}), isQueueOpen: false, isNotificationsOpen: false } : {}) })),
  setIsQueueOpen: (open) => set((state) => ({ isQueueOpen: open, ...(open ? { ...(!state.isFullScreenPlayerOpen ? { isLyricsOpen: false } : {}), isAudioFxOpen: false, isNotificationsOpen: false } : {}) })),
  setIsLyricsOpen: (open) => set((state) => ({ isLyricsOpen: open, ...(open ? { isQueueOpen: false, isAudioFxOpen: false, isNotificationsOpen: false } : {}) })),
  setNativePlayerOpen: (open) => set({ isNativePlayerOpen: open }),
  setSidebarCollapsed: (collapsed) => set({ isSidebarCollapsed: collapsed }),
  openDownloadModal: (track) => set({ isDownloadModalOpen: true, downloadTrack: track }),
  closeDownloadModal: () => set({ isDownloadModalOpen: false, downloadTrack: null }),
  addToPlaylistTrack: null,
  openAddToPlaylistModal: (track) => set({ addToPlaylistTrack: track }),
  closeAddToPlaylistModal: () => set({ addToPlaylistTrack: null }),
  openConfirmModal: (config) => set({
  confirmModal: {
      ...config,
      isOpen: true
    }
  }),
  closeConfirmModal: () => set((state) => ({
  confirmModal: {
      ...state.confirmModal,
      isOpen: false
    }
  })),
}));
