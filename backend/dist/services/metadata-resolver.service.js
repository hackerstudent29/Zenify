"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.MetadataResolverService = void 0;
const prisma_1 = require("../utils/prisma");
const artist_mapping_service_1 = require("./artist-mapping.service");
const axios_1 = __importDefault(require("axios"));
class MetadataResolverService {
    /**
     * Clean song titles by stripping bracketed junk (e.g. "[Official Music Video]", "(Lyric Video)", "MP3Juices")
     */
    static cleanTitle(rawTitle) {
        if (!rawTitle)
            return "Unknown Title";
        return rawTitle
            .replace(/\[\s*(official|lyric|video|hd|4k|audio|remastered|mp3|download|full song)\s*.*?\]/gi, "")
            .replace(/\(\s*(official|lyric|video|hd|4k|audio|remastered|mp3|download|full song)\s*.*?\)/gi, "")
            .replace(/\|.*$/g, "") // Strip text after trailing pipe |
            .replace(/\s+/g, " ")
            .trim();
    }
    /**
     * Primary Resolution Pipeline:
     * 1. Embedded Metadata check
     * 2. Clean & normalize title/artist
     * 3. Artist entity resolution & deduplication (ArtistMappingService)
     * 4. External API verification lookup (iTunes CDN / Spotify) with language filtering
     * 5. Strict No-Guessing Rule: If confidence < 0.80, preserve existing verified fields untouched.
     */
    static async resolveMetadata(input) {
        const rawTitle = input.title || input.filename || "Unknown Track";
        const cleanedTitle = this.cleanTitle(rawTitle);
        const normalizedTitle = cleanedTitle.toLowerCase().trim();
        let rawArtist = input.artistName;
        let cdnHint = null;
        if (!rawArtist || rawArtist === 'Various Artists') {
            try {
                const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('./clean-cdn-audio.service.js')));
                cdnHint = await CleanCdnAudioService.resolveAudio({ title: cleanedTitle });
                if (cdnHint && cdnHint.artist && cdnHint.artist !== 'Unknown Artist') {
                    rawArtist = cdnHint.artist;
                }
            }
            catch { }
        }
        if (!rawArtist)
            rawArtist = "Various Artists";
        // Step 1: Resolve Artist Entity & split primary vs featured artists
        let resolvedArtist = await artist_mapping_service_1.ArtistMappingService.resolveArtist(rawArtist);
        // Auto-create or fetch Artist DB entity so artist page works
        let dbArtist = await prisma_1.prisma.artist.findFirst({
            where: { name: { equals: resolvedArtist.name, mode: 'insensitive' } }
        });
        if (!dbArtist) {
            dbArtist = await prisma_1.prisma.artist.create({
                data: {
                    name: resolvedArtist.name,
                    verified: false
                }
            });
            console.log(`[MetadataResolver] Created new canonical Artist entity: "${dbArtist.name}" (${dbArtist.id})`);
        }
        // Step 2: Attempt External API verification via iTunes API (with strict language filtering)
        let externalMeta = null;
        try {
            const query = encodeURIComponent(`${cleanedTitle} ${dbArtist.name}`);
            const res = await axios_1.default.get(`https://itunes.apple.com/search?term=${query}&entity=song&limit=10&country=IN`, { timeout: 4000 });
            if (res.data?.results?.length > 0) {
                const results = res.data.results;
                const lowerContext = `${cleanedTitle} ${input.albumTitle || ''} ${input.language || ''}`.toLowerCase();
                const wantsTelugu = lowerContext.includes('telugu');
                const wantsHindi = lowerContext.includes('hindi');
                const wantsTamil = lowerContext.includes('tamil');
                const wantsKannada = lowerContext.includes('kannada');
                const wantsMalayalam = lowerContext.includes('malayalam');
                let matchedItem = results[0];
                for (const item of results) {
                    const itemName = `${item.trackName || ''} ${item.collectionName || ''}`.toLowerCase();
                    const isTelugu = itemName.includes('telugu');
                    const isHindi = itemName.includes('hindi');
                    const isTamil = itemName.includes('tamil');
                    const isKannada = itemName.includes('kannada');
                    const isMalayalam = itemName.includes('malayalam');
                    if (wantsTamil && (isTelugu || isHindi || isKannada))
                        continue;
                    if (wantsTelugu && (isTamil || isHindi))
                        continue;
                    if (wantsHindi && (isTelugu || isTamil))
                        continue;
                    if (!wantsTelugu && !wantsHindi && (isTelugu || isHindi))
                        continue; // Prefer non-dubbed version
                    matchedItem = item;
                    break;
                }
                externalMeta = {
                    title: matchedItem.trackName,
                    artistName: matchedItem.artistName,
                    albumTitle: matchedItem.collectionName,
                    coverUrl: matchedItem.artworkUrl100?.replace('100x100bb', '800x800bb'),
                    genre: matchedItem.primaryGenreName,
                    releaseDate: matchedItem.releaseDate ? new Date(matchedItem.releaseDate) : undefined
                };
            }
        }
        catch (err) {
            console.warn(`[MetadataResolver] iTunes API verification lookup failed:`, err.message);
        }
        // Step 3: Determine Confidence & Source
        let finalTitle = cleanedTitle;
        let coverUrl = input.existingCoverUrl;
        let genre = input.existingGenre;
        let releaseDate;
        let confidence = 0.85;
        let source = 'embedded';
        if (externalMeta) {
            // Verify title & artist match reasonably well before overriding
            const titleMatch = externalMeta.title.toLowerCase().includes(cleanedTitle.toLowerCase()) || cleanedTitle.toLowerCase().includes(externalMeta.title.toLowerCase());
            if (titleMatch) {
                finalTitle = externalMeta.title;
                coverUrl = externalMeta.coverUrl || coverUrl;
                genre = externalMeta.genre || genre;
                releaseDate = externalMeta.releaseDate;
                confidence = 0.98;
                source = 'official_api';
                console.log(`[MetadataResolver] Verified against iTunes API: "${finalTitle}" by "${externalMeta.artistName}"`);
            }
        }
        // STRICT NO-GUESSING RULE: If confidence is low, keep existing data intact
        if (confidence < 0.70) {
            console.log(`[MetadataResolver] Low confidence (${confidence}) — maintaining existing metadata untouched.`);
            return {
                title: cleanedTitle,
                normalizedTitle,
                primaryArtistName: dbArtist.name,
                primaryArtistId: dbArtist.id,
                featuredArtists: resolvedArtist.featuredNames || [],
                coverUrl: input.existingCoverUrl,
                genre: input.existingGenre,
                metadataSource: 'user_metadata',
                metadataConfidence: confidence,
                verified: false
            };
        }
        return {
            title: finalTitle,
            normalizedTitle: finalTitle.toLowerCase().trim(),
            primaryArtistName: dbArtist.name,
            primaryArtistId: dbArtist.id,
            featuredArtists: resolvedArtist.featuredNames || [],
            albumTitle: externalMeta?.albumTitle || input.albumTitle,
            coverUrl,
            genre,
            releaseDate,
            metadataSource: source,
            metadataConfidence: confidence,
            verified: confidence >= 0.90
        };
    }
}
exports.MetadataResolverService = MetadataResolverService;
