"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.PaletteService = void 0;
const axios_1 = __importDefault(require("axios"));
const fs_1 = __importDefault(require("fs"));
const path_1 = __importDefault(require("path"));
const prisma_1 = require("../utils/prisma");
const vibrant_sharp_1 = require("../utils/vibrant-sharp");
/**
 * PaletteService
 * ─ Extracts up to 3 dominant colors from cover art using Sharp + Vibrant MMCQ.
 * ─ Saves result to the `palette` Json field on Track / Album.
 * ─ Provides a backfill job for existing songs.
 */
class PaletteService {
    static assertSafePublicUrl(rawUrl) {
        const parsed = new URL(rawUrl);
        if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') {
            throw new Error('Unsupported URL protocol');
        }
        const host = parsed.hostname.toLowerCase();
        if (host === 'localhost' ||
            host === '0.0.0.0' ||
            host === '::1' ||
            host.endsWith('.local') ||
            host.endsWith('.internal') ||
            /^127\./.test(host) ||
            /^10\./.test(host) ||
            /^192\.168\./.test(host) ||
            /^169\.254\./.test(host) ||
            /^172\.(1[6-9]|2\d|3[01])\./.test(host)) {
            throw new Error('Disallowed private or loopback host');
        }
        return parsed;
    }
    /** Extract up to 3 distinct colors from an image path or URL */
    static async extractColors(imageUrl) {
        if (!imageUrl)
            return null;
        try {
            let buffer;
            if (!imageUrl.startsWith('http') && !imageUrl.startsWith('data:')) {
                // Local relative path (e.g. /public/... or uploads/...)
                const cleanPath = imageUrl.replace(/^\/+/, '');
                if (cleanPath.includes('..') || cleanPath.includes('\\')) {
                    return null;
                }
                const rootDir = path_1.default.resolve(__dirname, '../../');
                const localPath = path_1.default.resolve(rootDir, cleanPath);
                if (!localPath.startsWith(rootDir + path_1.default.sep)) {
                    return null;
                }
                if (fs_1.default.existsSync(localPath)) {
                    buffer = fs_1.default.readFileSync(localPath);
                }
                else {
                    // Fallback: download from backend origin
                    const API_BASE = process.env.NEXT_PUBLIC_API_URL
                        || process.env.VITE_API_URL
                        || 'https://zenify-78e257420386.herokuapp.com/api';
                    const baseOrigin = API_BASE.replace(/\/api$/, '');
                    const safeUrl = this.assertSafePublicUrl(`${baseOrigin}/${encodeURI(cleanPath)}`);
                    const res = await axios_1.default.get(safeUrl.toString(), { responseType: 'arraybuffer', timeout: 10000, maxContentLength: 15 * 1024 * 1024 });
                    buffer = Buffer.from(res.data);
                }
            }
            else if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
                // Absolute HTTP URL (SSRF-validated)
                const safeUrl = this.assertSafePublicUrl(imageUrl);
                const res = await axios_1.default.get(safeUrl.toString(), { responseType: 'arraybuffer', timeout: 10000, maxContentLength: 15 * 1024 * 1024 });
                buffer = Buffer.from(res.data);
            }
            else {
                return null;
            }
            // Quantize dominant colors using Vibrant MMCQ backed by Sharp
            const vibrant = new vibrant_sharp_1.Vibrant(buffer, { quality: 1, colorCount: 64 });
            const palette = await vibrant.getPalette();
            const quantized = vibrant.result?.colors ?? [];
            const paletteSwatches = Object.values(palette).filter((swatch) => Boolean(swatch));
            const candidates = (quantized.length > 0 ? [...quantized] : paletteSwatches)
                .sort((a, b) => b.population - a.population);
            if (candidates.length === 0)
                return null;
            const result = [];
            const MIN_COLOR_DISTANCE = 60;
            const colorDistance = (a, b) => {
                const dr = a.r - b.r;
                const dg = a.g - b.g;
                const db = a.b - b.b;
                return Math.sqrt(dr * dr + dg * dg + db * db);
            };
            for (const swatch of candidates) {
                if (result.length >= 3)
                    break;
                const [r, g, b] = swatch.rgb;
                // Skip very dark or very bright colors to ensure vibrancy
                const brightness = (r + g + b) / 3;
                if (brightness < 30 || brightness > 250)
                    continue;
                const candidate = { r: Math.round(r), g: Math.round(g), b: Math.round(b) };
                // Check distance against already selected colors
                const isTooSimilar = result.some(existing => colorDistance(existing, candidate) < MIN_COLOR_DISTANCE);
                if (!isTooSimilar) {
                    result.push(candidate);
                }
            }
            // Fallback if filtering removed everything
            if (result.length === 0) {
                for (const swatch of candidates) {
                    if (result.length >= 3)
                        break;
                    const [r, g, b] = swatch.rgb;
                    result.push({ r: Math.round(r), g: Math.round(g), b: Math.round(b) });
                }
            }
            return result;
        }
        catch (e) {
            console.warn(`[PaletteService] extractColors failed for ${imageUrl}: ${e.message}`);
            return null;
        }
    }
    /** Extract + save palette for a single track. Returns the colors or null. */
    static async extractAndSaveTrack(trackId, coverUrl) {
        // Skip if already saved
        const existing = await prisma_1.prisma.track.findUnique({
            where: { id: trackId },
            select: { palette: true, albumId: true }
        });
        let colors = null;
        if (existing?.palette) {
            colors = existing.palette;
        }
        else {
            colors = await this.extractColors(coverUrl);
            if (colors) {
                await prisma_1.prisma.track.update({
                    where: { id: trackId },
                    data: { palette: colors }
                });
                console.log(`[PaletteService] ✅ Saved palette for track ${trackId}: ${JSON.stringify(colors)}`);
            }
        }
        // Auto-propagate palette to parent album if the album has no palette yet
        if (colors && existing?.albumId) {
            const album = await prisma_1.prisma.album.findUnique({
                where: { id: existing.albumId },
                select: { palette: true }
            });
            if (album && !album.palette) {
                await prisma_1.prisma.album.update({
                    where: { id: existing.albumId },
                    data: { palette: colors }
                });
                console.log(`[PaletteService] ✅ Propagated track palette to parent album ${existing.albumId}`);
            }
        }
        return colors;
    }
    /** Extract + save palette for a single album. Returns the colors or null. */
    static async extractAndSaveAlbum(albumId, coverUrl) {
        // Skip if already saved
        const existing = await prisma_1.prisma.album.findUnique({
            where: { id: albumId },
            select: { palette: true }
        });
        if (existing?.palette)
            return existing.palette;
        const colors = await this.extractColors(coverUrl);
        if (colors) {
            await prisma_1.prisma.album.update({
                where: { id: albumId },
                data: { palette: colors }
            });
            console.log(`[PaletteService] ✅ Saved palette for album ${albumId}: ${JSON.stringify(colors)}`);
        }
        return colors;
    }
    /**
     * Backfill job: process all tracks/albums that don't have a palette yet.
     * Runs in the background; limit controls how many to process per call.
     */
    static async backfillAll(limit = 50) {
        console.log('[PaletteService] 🚀 Starting palette backfill...');
        let tracksDone = 0, albumsDone = 0;
        const allTracks = await prisma_1.prisma.track.findMany({
            where: { coverUrl: { not: null } },
            select: { id: true, coverUrl: true, palette: true },
        });
        const tracks = allTracks.filter(t => !t.palette).slice(0, limit);
        for (const t of tracks) {
            if (!t.coverUrl)
                continue;
            try {
                const ok = await this.extractAndSaveTrack(t.id, t.coverUrl);
                if (ok)
                    tracksDone++;
            }
            catch (e) {
                console.warn(`[PaletteService] Track ${t.id} failed: ${e.message}`);
            }
            await new Promise(r => setTimeout(r, 300));
        }
        const allAlbums = await prisma_1.prisma.album.findMany({
            where: { coverUrl: { not: null } },
            select: { id: true, coverUrl: true, palette: true },
        });
        const albums = allAlbums.filter(a => !a.palette).slice(0, limit);
        for (const a of albums) {
            if (!a.coverUrl)
                continue;
            try {
                const ok = await this.extractAndSaveAlbum(a.id, a.coverUrl);
                if (ok)
                    albumsDone++;
            }
            catch (e) {
                console.warn(`[PaletteService] Album ${a.id} failed: ${e.message}`);
            }
            await new Promise(r => setTimeout(r, 300));
        }
        console.log(`[PaletteService] ✅ Backfill complete. Tracks: ${tracksDone}, Albums: ${albumsDone}`);
        return { tracks: tracksDone, albums: albumsDone };
    }
    /**
     * Count how many tracks/albums still need palette extraction
     */
    static async getPendingCount() {
        const [allTracks, allAlbums] = await Promise.all([
            prisma_1.prisma.track.findMany({ where: { coverUrl: { not: null } }, select: { palette: true } }),
            prisma_1.prisma.album.findMany({ where: { coverUrl: { not: null } }, select: { palette: true } }),
        ]);
        const pendingTracks = allTracks.filter(t => !t.palette).length;
        const pendingAlbums = allAlbums.filter(a => !a.palette).length;
        return { tracks: pendingTracks, albums: pendingAlbums };
    }
}
exports.PaletteService = PaletteService;
