"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.AIArtistService = void 0;
const axios_1 = __importDefault(require("axios"));
const zod_1 = require("zod");
const ai_1 = require("../utils/ai");
class AIArtistService {
    static async generateArtistBio(artistName) {
        const profile = await this.enrichArtistProfile(artistName);
        return profile.bio;
    }
    static VERCEL_AI_KEY = '';
    /**
     * Generates an enriched artist profile including bio, DOB, and fetches images via Deezer.
     */
    static async enrichArtistProfile(artistName) {
        const result = { bio: null, dob: null, imageUrl: null, coverUrl: null, genre: null };
        // 1. Fetch images from Deezer (Free, no auth)
        try {
            console.log(`[AIArtist] Fetching Deezer images for ${artistName}...`);
            let dzRes = await axios_1.default.get(`https://api.deezer.com/search/artist?q=${encodeURIComponent(artistName)}`, { timeout: 4000 });
            let artistData = dzRes.data?.data?.[0];
            if (!artistData) {
                console.log(`[AIArtist] No artist found on Deezer, falling back to track search for ${artistName}...`);
                dzRes = await axios_1.default.get(`https://api.deezer.com/search/track?q=artist:"${encodeURIComponent(artistName)}"`, { timeout: 4000 });
                artistData = dzRes.data?.data?.[0]?.artist;
            }
            if (artistData) {
                result.imageUrl = artistData.picture_xl || artistData.picture_big || artistData.picture || null;
                // Deezer doesn't provide cover art typically for artists, so we reuse the high-res profile or leave null.
                result.coverUrl = artistData.picture_xl || null;
            }
        }
        catch (err) {
            console.error(`[AIArtist] Deezer image fetch failed for ${artistName}: ${err.message}`);
        }
        // Safety: If name contains " & ", " feat. ", or ",", it's likely a collaboration. Skip AI bio.
        if (artistName.includes('&') || artistName.toLowerCase().includes('feat.') || (artistName.includes(',') && !artistName.includes(',Inc'))) {
            console.warn(`[AIArtist] Skipping AI bio for collaboration string: "${artistName}"`);
            return result;
        }
        if (!this.VERCEL_AI_KEY) {
            console.warn("[AIArtist] VERCEL_AI_KEY not found. Skipping bio/DOB generation.");
            return result;
        }
        console.log(`[AIArtist] Generating bio, genre, and DOB via AI for: ${artistName}`);
        const prompt = `
        Task: Provide information for the music artist "${artistName}".
        
        Guidelines:
        1. Write a short, professional, engaging biography (2-3 paragraphs, ~150 words). Focus ONLY on their music career.
        2. Provide their Date of Birth (or group formation date) in exactly YYYY-MM-DD format. If unknown, use "UNKNOWN".
        3. Identify their primary music genre (e.g., "Pop", "Hip-Hop", "Rock", "Classical").
        `;
        try {
            const schema = zod_1.z.object({
                bio: zod_1.z.string().describe("A short, professional, engaging biography (2-3 paragraphs, ~150 words). Focus ONLY on their music career."),
                dob: zod_1.z.string().describe("Date of Birth (or group formation date) in exactly YYYY-MM-DD format. If unknown, use 'UNKNOWN'"),
                genre: zod_1.z.string().describe("Primary music genre"),
            });
            const parsed = await (0, ai_1.extractObject)(prompt, schema);
            if (parsed.bio && parsed.bio.length > 50)
                result.bio = parsed.bio;
            if (parsed.dob && parsed.dob !== "UNKNOWN") {
                const d = new Date(parsed.dob);
                if (!isNaN(d.getTime()))
                    result.dob = d;
            }
            if (parsed.genre)
                result.genre = parsed.genre;
            console.log(`[AIArtist] Successfully enriched profile for ${artistName}`);
        }
        catch (err) {
            console.error(`[AIArtist] Bio/DOB generation failed for ${artistName}:`, err.message);
        }
        return result;
    }
    /**
     * AI-based track classification: Decides if a track is from a movie.
     * Returns the normalized movie name, or null if it's a standalone single.
     */
    static async classifyTrack(title, artist, albumContext, description) {
        if (!this.VERCEL_AI_KEY) {
            // Fallback rules if AI is unavailable
            if (albumContext && (albumContext.toLowerCase().includes('original motion picture soundtrack') || albumContext.toLowerCase().includes(' ost'))) {
                let name = albumContext.replace(/(original motion picture soundtrack| ost)/i, '').trim();
                return { isMovie: true, movieName: name };
            }
            return { isMovie: false, movieName: null };
        }
        console.log(`[AIArtist] Classifying track: "${title}" by ${artist}`);
        const prompt = `
        Task: Determine if the song "${title}" by "${artist}" (Album: "${albumContext || 'None'}") is from a movie soundtrack (film) or if it is a standalone single/unrelated studio album.
        
        Guidelines:
        1. If it's a prominent song from an Indian or international movie, output exactly formatting the movie name.
        2. Ignore labels like "Original Motion Picture Soundtrack", "OST", "BGM", etc. Just output the clean movie title.
        3. If it is NOT a movie song (it's an indie pop track, a standard studio album, a standalone single, etc.), output: "SINGLE".
        4. If it is a movie song, output ONLY the clean, normalized movie name (e.g., "Interstellar", "Leo", "Jawan").
        5. Do not explain your reasoning. Just return the string.
        ${description ? `Context/Description: ${description.substring(0, 300)}` : ''}
        `;
        try {
            const text = await (0, ai_1.askAI)(prompt, ai_1.FAST_MODEL);
            let result = text.trim() || "SINGLE";
            result = result.replace(/^"|"$/g, '').trim(); // Remove quotes
            const lowResult = result.toLowerCase();
            const isRefusal = lowResult.includes("unable") || lowResult.includes("cannot") || lowResult.includes("could not") || lowResult.includes("sorry") || lowResult.length > 60;
            if (lowResult === "single" || lowResult.includes("single") || isRefusal) {
                return { isMovie: false, movieName: null };
            }
            return { isMovie: true, movieName: result };
        }
        catch (err) {
            console.error(`[AIArtist] Classification failed for ${title}:`, err.message);
            // Fallback
            if (albumContext && albumContext.toLowerCase().includes('soundtrack')) {
                return { isMovie: true, movieName: albumContext.replace(/soundtrack/i, '').trim() };
            }
            return { isMovie: false, movieName: null };
        }
    }
    /**
     * Predicts the genre of a track based on its title and artist.
     */
    static async predictTrackGenre(title, artistName) {
        if (!this.VERCEL_AI_KEY) {
            console.warn('[AIArtist] VERCEL_AI_KEY missing. Defaulting to Unknown genre.');
            return 'Unknown';
        }
        try {
            const prompt = `
            Task: Predict the primary music genre for the following track.
            
            Track Title: "${title}"
            Artist: "${artistName}"
            
            Rules:
            1. Respond strictly with a single short genre name (e.g., Pop, Hip-Hop, Rock, Melody, Tamil Folk, Electronic, Classical).
            2. Do not include any explanations, punctuation, or extra words.
            3. If it's completely ambiguous, respond with "Pop" as a safe fallback.
            `;
            const text = await (0, ai_1.askAI)(prompt, ai_1.FAST_MODEL);
            const predictedGenre = text.trim();
            console.log(`[AIGenre] Predicted '${predictedGenre}' for '${title}' by '${artistName}'`);
            return predictedGenre || 'Unknown';
        }
        catch (err) {
            console.error(`[AIGenre] Genre prediction failed for '${title}':`, err.message);
            return 'Unknown';
        }
    }
    /**
     * Uses LLM (Vercel AI / Gemini / OpenAI) to extract and clean song title, artist, and movie name.
     */
    static async cleanMetadataWithAI(rawTitle, rawArtist) {
        const fallbackTitle = rawTitle
            .replace(/^\d+[\s\._\-]+/, '') // Strip track numbers like "01 - "
            .replace(/\(.*?\)/g, '')
            .replace(/\[.*?\]/g, '')
            .replace(/\|.*/g, '')
            .replace(/\b(official|lyric|video|audio|full song|hd|4k|visualizer|promo|teaser)\b/gi, '')
            .replace(/[-_]+/g, ' ')
            .replace(/\s+/g, ' ')
            .trim() || rawTitle;
        const fallbackArtist = (rawArtist || '')
            .replace(/\s*-\s*topic$/i, '')
            .replace(/\s*vevo$/i, '')
            .trim() || 'Unknown Artist';
        if (!this.VERCEL_AI_KEY) {
            return { cleanTitle: fallbackTitle, cleanArtist: fallbackArtist, movieName: null };
        }
        try {
            const prompt = `
            Task: Clean and extract the pure song title, primary artist name, and movie/soundtrack name from raw audio file metadata or video title.
            
            Input Raw Title: "${rawTitle}"
            Input Raw Artist: "${rawArtist || ''}"
            
            Guidelines:
            1. Remove track numbers, video resolution tags, "Official Video", "Lyric Video", "Full Song", channel signatures, separator noise.
            2. Extract ONLY the true, pure song title (e.g., "Badass", "Starboy", "Tharam Maara", "Faded").
            3. Extract ONLY the true primary artist name.
            4. Extract movie or soundtrack name if mentioned (e.g., "Leo", "Darbar", "Interstellar"), otherwise use "NONE".
            `;
            const schema = zod_1.z.object({
                cleanTitle: zod_1.z.string().describe("Pure clean song title"),
                cleanArtist: zod_1.z.string().describe("Pure primary artist name"),
                movieName: zod_1.z.string().describe("Movie name if applicable, or 'NONE'"),
            });
            const result = await (0, ai_1.extractObject)(prompt, schema, ai_1.FAST_MODEL);
            return {
                cleanTitle: result.cleanTitle?.trim() || fallbackTitle,
                cleanArtist: result.cleanArtist?.trim() || fallbackArtist,
                movieName: (result.movieName && result.movieName !== "NONE") ? result.movieName.trim() : null
            };
        }
        catch (err) {
            console.warn(`[AICleaner] LLM cleaning failed for "${rawTitle}":`, err.message);
            return { cleanTitle: fallbackTitle, cleanArtist: fallbackArtist, movieName: null };
        }
    }
}
exports.AIArtistService = AIArtistService;
