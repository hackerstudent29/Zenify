import { useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { usePlayerStore } from '@/store/player';
import { fetchNativeLyrics, lyricsKey, setLyricsProvider, type LyricsProvider } from '@/lib/nativeLyrics';
export type { LyricsProvider } from '@/lib/nativeLyrics';
export interface LyricsProviderOption {
    id: LyricsProvider;
    label: string;
    icon: string;
    description: string;
}
export const LYRICS_PROVIDERS: LyricsProviderOption[] = [
    { id: 'auto', label: 'Auto (Best Quality)', icon: '⚡', description: 'Rank all available providers' },
    { id: 'youlyplus', label: 'YouLyPlus', icon: '♪', description: 'Word timings and provider translations' },
    { id: 'lrc_red', label: 'LRC.RED', icon: '♫', description: 'Enhanced synchronized LRC' },
    { id: 'lrclib', label: 'LRCLIB', icon: '♪', description: 'Synced and plain community lyrics' },
    { id: 'simpmusic', label: 'SimpMusic', icon: '♫', description: 'Lyrics matched by YouTube video ID' },
    { id: 'youtube', label: 'YouTube Music', icon: '▶', description: 'Official lyrics tab' },
    { id: 'youtube_subtitle', label: 'YouTube Subtitles', icon: 'CC', description: 'Available video transcript' },
];
const inflight = new Map<string, AbortController>();
export function useRefetchLyrics() { const [isRefetching, setIsRefetching] = useState<string | null>(null); const queryClient = useQueryClient(); const refetchTrackLyrics = async (track: any, provider: LyricsProvider = 'auto', showToast?: (msg: string, type: 'success' | 'error') => void) => { if (!track?.id)
    return; const id = track.id; inflight.get(id)?.abort(); const controller = new AbortController(); inflight.set(id, controller); setIsRefetching(id); try {
    const data = await fetchNativeLyrics(track, provider, { force: true, signal: controller.signal });
    if (controller.signal.aborted)
        return;
    if (data.status !== 'available')
        throw new Error('No matching lyrics from this provider');
    await queryClient.cancelQueries({ queryKey: lyricsKey(id, provider), exact: true });
    if (controller.signal.aborted)
        return;
    queryClient.setQueryData(lyricsKey(id, provider), data);
    setLyricsProvider(id, provider);
    if (usePlayerStore.getState().currentTrack?.id === id)
        usePlayerStore.getState().updateCurrentTrackData({ id, synced_lyrics: data.syncedTokens, lyrics: data.plainLyrics, sync_source: data.source, romanizedLyrics: data.romanizedLyrics, romanizedSyncedLyrics: data.romanizedSyncedLyrics, romanizedLang: data.romanizedLang });
    showToast?.(`Lyrics updated (${data.source || provider})`, 'success');
    return { success: true, data };
}
catch (e: any) {
    if (controller.signal.aborted)
        return;
    showToast?.(e.response?.data?.error || e.message || 'Lyrics unavailable', 'error');
    return { success: false, error: e.message };
}
finally {
    if (inflight.get(id) === controller) {
        inflight.delete(id);
        setIsRefetching(null);
    }
} }; return { refetchTrackLyrics, isRefetching, providers: LYRICS_PROVIDERS }; }
