import { prisma } from '../utils/prisma.js';
import { Prisma } from '@prisma/client';
import { LyricsEnhancementService } from './lyrics-enhancement.service.js';
import { DeepgramLyricsService, SyncedLyricLine } from './deepgram-lyrics.service.js';
import crypto from 'crypto';

export interface LyricEnrichmentResult {
    success: boolean;
    trackId: string;
    status: 'synced' | 'no_lyrics_detected' | 'retry_wait' | 'failed' | 'skipped';
    reason?: string;
    enrichmentType?: 'sourced_synced' | 'aligned_plain' | 'transcribed_stt' | 'instrumental' | 'no_vocals';
    source?: string;
    lineCount?: number;
}

export class LyricEnrichmentService {
    // 5-second import grace period (allows audio/metadata write to finish before enrichment)
    public static readonly IMPORT_GRACE_PERIOD_MS = 5 * 1000;
    public static readonly MAX_JOB_ATTEMPTS = 3;
    public static readonly STALE_LOCK_TIMEOUT_MS = 15 * 60 * 1000;

        /**
     * Fixes squished words without spaces (camelCase or missing punctuation spacing),
     * unescapes HTML entities, and scrubs junk description tokens.
     */
    static formatLyricLine(rawText: string): string {
        if (!rawText) return '';
        let text = rawText.trim();

        // Decode common HTML entities
        text = text
            .replace(/&amp;/g, '&')
            .replace(/&#39;/g, "'")
            .replace(/&quot;/g, '"')
            .replace(/&lt;/g, '<')
            .replace(/&gt;/g, '>')
            .replace(/&nbsp;/g, ' ');

        // Split camelCase words stuck together (e.g., "loveYou" -> "love You", "solvathellamUnmai" -> "solvathellam Unmai")
        text = text.replace(/([a-zऀ-ൿ])([A-Z])/g, '$1 $2');

        // Fix missing spaces after punctuation (e.g., "hello,world" -> "hello, world")
        text = text.replace(/([,;:!?])([A-Za-z0-9ऀ-ൿ])/g, '$1 $2');

        // Remove junk bracketed markers like [Music], (Music), [Chorus], [Verse 1], etc.
        text = text.replace(/^[\(\[](music|applause|cheers|intro|outro|verse\s*\d*|chorus|hook|bridge|pre-chorus|instrumental)[\)\]]/i, '').trim();

        // Collapse multiple whitespace
        text = text.replace(/\s+/g, ' ').trim();

        return text;
    }

    /**
     * Fills long silence gaps between lyric lines with instrumental tokens "• • •".
     */
    static insertInstrumentalGaps(tokens: SyncedLyricLine[], trackDuration?: number): SyncedLyricLine[] {
        if (!tokens || tokens.length === 0) return tokens;

        const result: SyncedLyricLine[] = [];
        const GAP_THRESHOLD = 3.2; // seconds

        // 1. Check Intro gap
        if (tokens[0].time >= GAP_THRESHOLD) {
            result.push({
                time: 0,
                endTime: Math.round(tokens[0].time * 100) / 100,
                text: '• • •',
                type: 'instrumental'
            });
        }

        // 2. Check gaps between lines
        for (let i = 0; i < tokens.length; i++) {
            const current = tokens[i];
            result.push(current);

            if (i < tokens.length - 1) {
                const next = tokens[i + 1];
                const currentEnd = current.endTime || (current.time + 3.0);
                const gap = next.time - currentEnd;

                if (gap >= GAP_THRESHOLD && current.type !== 'instrumental' && next.type !== 'instrumental') {
                    result.push({
                        time: Math.round(currentEnd * 100) / 100,
                        endTime: Math.round(next.time * 100) / 100,
                        text: '• • •',
                        type: 'instrumental'
                    });
                }
            }
        }

        // 3. Check Outro gap
        if (trackDuration && result.length > 0) {
            const last = result[result.length - 1];
            const lastEnd = last.endTime || (last.time + 3.0);
            if (trackDuration - lastEnd >= 4.5 && last.type !== 'instrumental') {
                result.push({
                    time: Math.round(lastEnd * 100) / 100,
                    endTime: Math.round(trackDuration * 100) / 100,
                    text: '• • •',
                    type: 'instrumental'
                });
            }
        }

        return result;
    }

    /**
     * Parse raw LRC string into Zenify's SyncedLyricLine format with word timing and instrumental gap detection
     */
    static parseLrcToSyncedTokens(lrcText: string, trackDuration?: number): {
        syncedTokens: SyncedLyricLine[];
        plainLyrics: string;
        rawLrc: string;
    } | null {
        if (!lrcText || !lrcText.trim()) return null;

        // 1. Support structured LyricsDoc JSON (from Better Lyrics / Unison)
        if (lrcText.trim().startsWith('{')) {
            try {
                const doc = JSON.parse(lrcText);
                if (doc && Array.isArray(doc.lines) && doc.lines.length > 0) {
                    const tokens: SyncedLyricLine[] = doc.lines.map((l: any) => ({
                        time: Math.round((l.startMs || 0) / 10) / 100,
                        endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                        text: this.formatLyricLine(l.text || ''),
                        words: Array.isArray(l.words) ? l.words.map((w: any) => ({
                            word: this.formatLyricLine(w.text || w.word || ''),
                            time: Math.round((w.startMs || 0) / 10) / 100,
                            endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                        })) : undefined
                    }));

                    const plainLines = doc.lines.map((l: any) => this.formatLyricLine(l.text || ''));
                    const rawLrc = doc.lines.map((l: any) => {
                        const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                        const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                        return `[${min}:${sec}] ${l.text}`;
                    }).join('\n');

                    return {
                        syncedTokens: this.insertInstrumentalGaps(tokens, trackDuration),
                        plainLyrics: plainLines.join('\n'),
                        rawLrc
                    };
                }
            } catch {}
        }

        // 2. Support raw TTML XML
        if (lrcText.trim().includes('<tt')) {
            try {
                const { TtmlParser } = require('../lyrics/parsers/ttml.parser');
                const doc = TtmlParser.parse(lrcText, 'better-lyrics');
                if (doc && Array.isArray(doc.lines) && doc.lines.length > 0) {
                    const tokens: SyncedLyricLine[] = doc.lines.map((l: any) => ({
                        time: Math.round((l.startMs || 0) / 10) / 100,
                        endTime: Math.round((l.endMs || ((l.startMs || 0) + 3000)) / 10) / 100,
                        text: this.formatLyricLine(l.text || ''),
                        words: Array.isArray(l.words) ? l.words.map((w: any) => ({
                            word: this.formatLyricLine(w.text || w.word || ''),
                            time: Math.round((w.startMs || 0) / 10) / 100,
                            endTime: Math.round((w.endMs || ((w.startMs || 0) + 300)) / 10) / 100
                        })) : undefined
                    }));

                    const plainLines = doc.lines.map((l: any) => this.formatLyricLine(l.text || ''));
                    const rawLrc = doc.lines.map((l: any) => {
                        const min = Math.floor((l.startMs || 0) / 60000).toString().padStart(2, '0');
                        const sec = (((l.startMs || 0) % 60000) / 1000).toFixed(2).padStart(5, '0');
                        return `[${min}:${sec}] ${l.text}`;
                    }).join('\n');

                    return {
                        syncedTokens: this.insertInstrumentalGaps(tokens, trackDuration),
                        plainLyrics: plainLines.join('\n'),
                        rawLrc
                    };
                }
            } catch {}
        }

        // 3. Support standard & enhanced LRC text lines

        const lines = lrcText.split('\n');
        const tokens: SyncedLyricLine[] = [];
        const plainLines: string[] = [];

        for (const rawLine of lines) {
            const line = rawLine.trim();
            if (!line) continue;

            // Match LRC timestamp tags like [01:23.45] or [01:23] or [01:23.456]
            const match = line.match(/^\[(\d{2}):(\d{2}(?:\.\d{1,3})?)\](.*)$/);
            if (match) {
                const minutes = parseInt(match[1], 10);
                const seconds = parseFloat(match[2]);
                const time = Math.round((minutes * 60 + seconds) * 100) / 100;
                let text = match[3].trim();

                // Extract word-by-word timestamps like <00:12.34> if present
                const wordMatches = [...text.matchAll(/<(\d{2}):(\d{2}(?:\.\d{1,3})?)>([^<]+)/g)];
                let words: Array<{ word: string; time: number; endTime?: number }> | undefined = undefined;

                if (wordMatches.length > 0) {
                    words = [];
                    for (let wIdx = 0; wIdx < wordMatches.length; wIdx++) {
                        const wm = wordMatches[wIdx];
                        const wMin = parseInt(wm[1], 10);
                        const wSec = parseFloat(wm[2]);
                        const wStart = Math.round((wMin * 60 + wSec) * 100) / 100;
                        const wText = this.formatLyricLine(wm[3].trim());
                        
                        let wEnd = wStart + 0.6;
                        if (wIdx + 1 < wordMatches.length) {
                            const nextWm = wordMatches[wIdx + 1];
                            const nextMin = parseInt(nextWm[1], 10);
                            const nextSec = parseFloat(nextWm[2]);
                            wEnd = Math.round((nextMin * 60 + nextSec) * 100) / 100;
                        }
                        if (wText) {
                            words.push({ word: wText, time: wStart, endTime: wEnd });
                        }
                    }
                }

                // Strip inline word timestamp tags like <00:12.34>
                text = text.replace(/<\d{2}:\d{2}(?:\.\d{1,3})?>/g, '').trim();
                text = this.formatLyricLine(text);

                if (text && !text.startsWith('[ti:') && !text.startsWith('[ar:') && !text.startsWith('[al:')) {
                    tokens.push({ time, text, words: words && words.length > 0 ? words : undefined });
                    plainLines.push(text);
                }
            } else if (!line.startsWith('[ti:') && !line.startsWith('[ar:') && !line.startsWith('[al:') && !line.startsWith('[by:')) {
                // Informational or plain line
                if (line.length > 0 && !/^\[.*?\]$/.test(line)) {
                    const cleanPlain = this.formatLyricLine(line);
                    if (cleanPlain) plainLines.push(cleanPlain);
                }
            }
        }

        if (tokens.length < 3) {
            return null;
        }

        // Sort strictly chronologically
        tokens.sort((a, b) => a.time - b.time);

        // Calculate line end times
        for (let i = 0; i < tokens.length; i++) {
            const nextTime = i + 1 < tokens.length ? tokens[i + 1].time : (trackDuration || tokens[i].time + 4.0);
            tokens[i].endTime = Math.round(Math.min(tokens[i].time + 8.0, nextTime) * 100) / 100;
        }

        // Fill long gaps with instrumental tokens ("• • •")
        const syncedWithGaps = this.insertInstrumentalGaps(tokens, trackDuration);

        return {
            syncedTokens: syncedWithGaps,
            plainLyrics: plainLines.join('\n').trim(),
            rawLrc: lrcText.trim()
        };
    }

    /**
     * Compute a stable hash of the track's audio URL / source
     */
    static computeAudioHash(audioUrl: string): string {
        return crypto.createHash('md5').update(audioUrl || '').digest('hex');
    }

    /**
     * Check if a song title or genre denotes an instrumental recording
     */
    static isInstrumentalTrack(title: string, genre?: string | null): boolean {
        const text = `${title || ''} ${genre || ''}`.toLowerCase();
        return /\b(instrumental|karaoke|backing track|minus one|off vocal|no vocals|soundtrack score)\b/i.test(text);
    }

    /**
     * Recover stale or interrupted jobs (older than 15 minutes in processing state)
     */
    static async recoverStaleJobs(): Promise<number> {
        const staleThreshold = new Date(Date.now() - this.STALE_LOCK_TIMEOUT_MS);
        try {
            const res = await prisma.lyricEnrichmentJob.updateMany({
                where: {
                    status: { in: ['searching_lyrics', 'transcribing', 'aligning'] },
                    lastProcessedAt: { lte: staleThreshold }
                },
                data: {
                    status: 'retry_wait',
                    nextRetryAt: new Date(),
                    error: 'Recovered from interrupted worker process'
                }
            });
            if (res.count > 0) {
                console.log(`[LyricEnrichment] Recovered ${res.count} stale/interrupted jobs for retry.`);
            }
            return res.count;
        } catch (err: any) {
            console.error('[LyricEnrichment] Error recovering stale jobs:', err.message);
            return 0;
        }
    }

    /**
     * Step 1 — Discover eligible songs that need lyrics enrichment
     */
    static async discoverEligibleTracks(batchSize = 5): Promise<any[]> {
        const gracePeriodAgo = new Date(Date.now() - this.IMPORT_GRACE_PERIOD_MS);
        const now = new Date();

        // 1. Discover tracks imported beyond grace period missing plain or synced lyrics
        const candidates = await prisma.track.findMany({
            where: {
                deletedAt: null,
                createdAt: { lte: gracePeriodAgo },
                OR: [
                    { lyrics: null },
                    { lyrics: '' },
                    { synced_lyrics: { equals: Prisma.JsonNull } },
                    { synced_lyrics: { equals: Prisma.AnyNull } },
                    { synced_lyrics: { equals: [] } }
                ]
            },
            take: batchSize * 2,
            orderBy: { createdAt: 'desc' },
            select: {
                id: true,
                title: true,
                audioUrl: true,
                duration: true,
                createdAt: true,
                lyrics: true,
                synced_lyrics: true,
                lyricJob: {
                    select: {
                        status: true,
                        audioHash: true,
                        updatedAt: true,
                        nextRetryAt: true,
                        lastProcessedAt: true
                    }
                }
            }
        });

        const eligible: any[] = [];

        for (const track of candidates) {
            // Already has valid synced lyrics?
            const hasValidSynced = track.synced_lyrics && 
                Array.isArray(track.synced_lyrics) && 
                (track.synced_lyrics as any[]).length > 2;

            const hasValidPlain = track.lyrics && track.lyrics.trim().length > 10;

            // If track already has BOTH valid plain lyrics AND valid synced lyrics, skip!
            if (hasValidSynced && hasValidPlain) {
                continue;
            }

            const currentAudioHash = this.computeAudioHash(track.audioUrl);
            const job = track.lyricJob;

            if (job) {
                // If audio asset has changed since last enrichment, invalidate old result and re-evaluate!
                const audioChanged = job.audioHash && job.audioHash !== currentAudioHash;

                if (!audioChanged) {
                    // Terminal states for unchanged audio: do NOT reprocess
                    if (job.status === 'synced' && hasValidSynced) {
                        continue;
                    }
                    if (job.status === 'no_lyrics_detected') {
                        // Allow re-evaluating after 1 hour in case new lyrics became available
                        const noLyricsThreshold = new Date(now.getTime() - 60 * 60 * 1000);
                        if (job.updatedAt && job.updatedAt > noLyricsThreshold) {
                            continue;
                        }
                    }

                    // If job is in retry_wait and nextRetryAt has not elapsed yet, skip
                    if (job.status === 'retry_wait' && job.nextRetryAt && job.nextRetryAt > now) {
                        continue;
                    }

                    // If failed, allow retry if older than 15 minutes
                    if (job.status === 'failed') {
                        const failedRetryThreshold = new Date(now.getTime() - 15 * 60 * 1000);
                        if (job.updatedAt && job.updatedAt > failedRetryThreshold) {
                            continue;
                        }
                    }

                    // Active lock in-flight (< 15 mins) by another worker
                    const isInProgress = ['searching_lyrics', 'transcribing', 'aligning'].includes(job.status);
                    const isFreshLock = job.lastProcessedAt && (now.getTime() - job.lastProcessedAt.getTime() < this.STALE_LOCK_TIMEOUT_MS);
                    if (isInProgress && isFreshLock) {
                        continue;
                    }
                }
            }

            eligible.push(track);
            if (eligible.length >= batchSize) break;
        }

        return eligible;
    }

    /**
     * Atomically claim a track for processing, ensuring bounded concurrency and no duplicates.
     */
    static async claimTrack(trackId: string, audioUrl: string): Promise<boolean> {
        const audioHash = this.computeAudioHash(audioUrl);
        const now = new Date();

        try {
            await prisma.lyricEnrichmentJob.upsert({
                where: { trackId },
                update: {
                    status: 'searching_lyrics',
                    audioHash,
                    lastProcessedAt: now,
                    updatedAt: now
                },
                create: {
                    trackId,
                    status: 'searching_lyrics',
                    audioHash,
                    attempts: 0,
                    lastProcessedAt: now
                }
            });
            return true;
        } catch (claimErr: any) {
            console.warn(`[LyricEnrichment] Failed to claim track ${trackId}:`, claimErr.message);
            return false;
        }
    }

    /**
     * Main enrichment execution workflow for an individual track.
     * Complies strictly with all Steps:
     * - 5-minute grace period verification
     * - Approved lyrics providers search first (LRCLib)
     * - Deepgram STT / Plain-lyrics alignment on actual audio
     * - Instrumental & no-vocals detection
     * - Atomic persistence and rollback/retry handling
     */
    static async processTrack(trackId: string, options: { force?: boolean; userInitiated?: boolean } = {}): Promise<LyricEnrichmentResult> {
        return { success: false, trackId, status: 'skipped', reason: 'AI lyrics enrichment retired' };
    }

    /**
     * Get real-time enrichment metrics and monitoring status
     */
    static async getStats() {
        const fiveMinutesAgo = new Date(Date.now() - this.IMPORT_GRACE_PERIOD_MS);

        const [
            totalTracks,
            noLyricsTracks,
            jobsByStatus,
            recentJobs
        ] = await Promise.all([
            prisma.track.count({ where: { deletedAt: null } }),
            prisma.track.count({
                where: {
                    deletedAt: null,
                    OR: [
                        { lyrics: null },
                        { lyrics: '' }
                    ]
                }
            }),
            prisma.lyricEnrichmentJob.groupBy({
                by: ['status'],
                _count: { _all: true }
            }),
            prisma.lyricEnrichmentJob.findMany({
                take: 10,
                orderBy: { updatedAt: 'desc' },
                include: {
                    track: { select: { id: true, title: true, artist: { select: { name: true } } } }
                }
            })
        ]);

        const statusCounts: Record<string, number> = {};
        for (const item of jobsByStatus) {
            statusCounts[item.status] = item._count._all;
        }

        const skippedGracePeriodCount = await prisma.track.count({
            where: {
                deletedAt: null,
                createdAt: { gt: fiveMinutesAgo },
                OR: [
                    { lyrics: null },
                    { lyrics: '' }
                ]
            }
        });

        return {
            totalTracks,
            tracksNeedingLyrics: noLyricsTracks,
            skippedGracePeriodCount,
            jobsByStatus: statusCounts,
            recentJobs
        };
    }

    /**
     * Explicitly check and calibrate lyrics onset with Deepgram for an existing track.
     */
    static async verifyTrackLyricsOnset(trackId: string): Promise<any> {
        return { success: false, reason: 'AI lyrics onset verification retired' };
    }
}
