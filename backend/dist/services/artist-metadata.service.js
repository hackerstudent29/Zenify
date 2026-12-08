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
exports.ArtistMetadataService = void 0;
exports.isCircularMaskUrl = isCircularMaskUrl;
const axios_1 = __importDefault(require("axios"));
const cheerio = __importStar(require("cheerio"));
const prisma_js_1 = require("../utils/prisma.js");
const key_pool_service_js_1 = require("./key-pool.service.js");
const artist_js_1 = require("../utils/artist.js");
/** Helper to detect any Apple Music circular mask or cropped image URL */
function isCircularMaskUrl(url) {
    if (!url)
        return false;
    return (url.includes('cw.png') ||
        url.includes('cw.jpg') ||
        url.includes('cw.webp') ||
        url.includes('_cropped.png') ||
        url.includes('_cropped.jpg') ||
        url.includes('AMCArtistImages') ||
        url.includes('1920x1080cw') ||
        url.includes('1200x630cw'));
}
class ArtistMetadataService {
    /**
     * Resolves high-resolution artist hero banner and avatar.
     * Strictly BAN any circular Apple Music masks (cw.png, _cropped.png, AMCArtistImages).
     * Priority:
     *   1. JioSaavn CDN (500x500 pristine rectangular unmasked portrait)
     *   2. RapidAPI Spotify (widescreen headerImage / avatarImage)
     *   3. Deezer (1000x1000 uncropped picture_xl)
     *   4. Apple Music ONLY if uncropped square/rectangular bb.jpg (NEVER cw.png or _cropped.png)
     * Automatically persists results into PostgreSQL database.
     */
    static async fetchArtistVisuals(artistId, artistName, forceRefresh = true) {
        const cleanName = (0, artist_js_1.cleanArtistNames)(artistName).trim();
        if (!cleanName || (0, artist_js_1.isFakeOrNumericArtistName)(cleanName))
            return null;
        // Check canonical dictionary first — authentic verified portraits should never be overwritten
        const { getCanonicalArtist } = await Promise.resolve().then(() => __importStar(require('../utils/artist.js')));
        const canon = getCanonicalArtist(artistName) || getCanonicalArtist(cleanName);
        if (canon?.imageUrl && !isCircularMaskUrl(canon.imageUrl)) {
            const cleanCover = (!isCircularMaskUrl(canon.coverUrl) ? canon.coverUrl : null) || canon.imageUrl;
            return {
                coverUrl: cleanCover,
                imageUrl: canon.imageUrl,
                bio: canon.bio || null,
                source: 'jiosaavn'
            };
        }
        // Check if artist already has high-res images in database (only if not forcing fresh fetch and no circle masks)
        const existing = await prisma_js_1.prisma.artist.findUnique({
            where: { id: artistId },
            select: { id: true, name: true, imageUrl: true, coverUrl: true, bio: true }
        }).catch(() => null);
        const hasValidCover = existing?.coverUrl &&
            !existing.coverUrl.includes('placeholder') &&
            !existing.coverUrl.includes('logo.png') &&
            !existing.coverUrl.includes('ui-avatars.com') &&
            !isCircularMaskUrl(existing.coverUrl);
        const hasValidImage = existing?.imageUrl &&
            !existing.imageUrl.includes('placeholder') &&
            !existing.imageUrl.includes('logo.png') &&
            !existing.imageUrl.includes('ui-avatars.com') &&
            !isCircularMaskUrl(existing.imageUrl);
        if (!forceRefresh && hasValidCover && hasValidImage) {
            return {
                coverUrl: existing.coverUrl,
                imageUrl: existing.imageUrl,
                bio: existing.bio,
                source: 'db'
            };
        }
        let heroBanner = null;
        let avatar = null;
        let bio = existing?.bio || null;
        let source = 'jiosaavn';
        // ─────────────────────────────────────────────────────────────
        // 1. PRIMARY: JioSaavn CDN (High-resolution 500x500 rectangular full portrait)
        // ─────────────────────────────────────────────────────────────
        try {
            const sRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                params: {
                    __call: 'search.getArtistResults',
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0',
                    p: 1,
                    n: 10,
                    q: cleanName
                },
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                timeout: 4500
            }).catch(() => null);
            const normTarget = cleanName.toLowerCase().replace(/[^a-z0-9]/g, '');
            let match = sRes?.data?.results?.find((r) => {
                const rName = (r.name || '').toLowerCase().replace(/[^a-z0-9]/g, '');
                return rName === normTarget;
            });
            if (!match) {
                match = sRes?.data?.results?.find((r) => {
                    const rWords = (r.name || '').toLowerCase().split(/\s+/).filter(Boolean);
                    const tWords = cleanName.toLowerCase().split(/\s+/).filter(Boolean);
                    return tWords.length > 0 && tWords.every((tw) => rWords.includes(tw));
                });
            }
            if (!match) {
                const autoRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: {
                        __call: 'autocomplete.get',
                        _format: 'json',
                        _marker: '0',
                        api_version: '4',
                        ctx: 'web6dot0',
                        query: cleanName
                    },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                    timeout: 3000
                }).catch(() => null);
                const autoArtists = autoRes?.data?.artists?.data || [];
                match = autoArtists.find((r) => {
                    const rName = (r.name || r.title || '').toLowerCase().replace(/[^a-z0-9]/g, '');
                    return rName === normTarget;
                });
            }
            if (match?.id) {
                const aRes = await axios_1.default.get('https://www.jiosaavn.com/api.php', {
                    params: {
                        __call: 'artist.getArtistPageDetails',
                        _format: 'json',
                        _marker: '0',
                        api_version: '4',
                        ctx: 'web6dot0',
                        artistId: match.id,
                        n_song: 5,
                        n_album: 5
                    },
                    headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' },
                    timeout: 4500
                }).catch(() => null);
                const data = aRes?.data;
                if (data?.image && !data.image.includes('artist-default')) {
                    const cleanImg = data.image.replace('150x150', '500x500').replace('50x50', '500x500');
                    heroBanner = cleanImg;
                    avatar = cleanImg;
                    source = 'jiosaavn';
                }
                if (!bio && data?.bio) {
                    try {
                        const parsed = typeof data.bio === 'string' ? JSON.parse(data.bio) : data.bio;
                        if (Array.isArray(parsed))
                            bio = parsed.map((b) => b.text || b).join(' ');
                        else if (typeof parsed === 'string')
                            bio = parsed;
                    }
                    catch {
                        if (typeof data.bio === 'string')
                            bio = data.bio;
                    }
                }
            }
        }
        catch (saavnErr) {
            console.warn(`[ArtistMetadata] JioSaavn lookup warn for "${cleanName}": ${saavnErr.message}`);
        }
        // ─────────────────────────────────────────────────────────────
        // 2. FALLBACK 1: RapidAPI Spotify (Official Spotify Widescreen Header & Avatar)
        // ─────────────────────────────────────────────────────────────
        if (!heroBanner || !avatar) {
            try {
                await key_pool_service_js_1.KeyPoolService.executeWithFailover('rapidapi', async (apiKey) => {
                    const spRes = await axios_1.default.get('https://spotify23.p.rapidapi.com/search/', {
                        params: { q: cleanName, type: 'artists', limit: 1 },
                        headers: {
                            'x-rapidapi-key': apiKey,
                            'x-rapidapi-host': 'spotify23.p.rapidapi.com'
                        },
                        timeout: 5000
                    });
                    const item = spRes.data?.artists?.items?.[0]?.data;
                    const spAvatar = item?.visuals?.avatarImage?.sources?.[0]?.url;
                    const spHeader = item?.visuals?.headerImage?.sources?.[0]?.url;
                    if ((spAvatar || spHeader) && !isCircularMaskUrl(spHeader) && !isCircularMaskUrl(spAvatar)) {
                        if (!heroBanner)
                            heroBanner = spHeader || spAvatar;
                        if (!avatar)
                            avatar = spAvatar || spHeader;
                        source = 'rapidapi_spotify';
                    }
                });
            }
            catch (err) {
                // Non-fatal, proceed to Deezer
            }
        }
        // ─────────────────────────────────────────────────────────────
        // 3. FALLBACK 2: Deezer (1000x1000 picture_xl unmasked portrait)
        // ─────────────────────────────────────────────────────────────
        if (!heroBanner || !avatar) {
            try {
                const dzRes = await axios_1.default.get(`https://api.deezer.com/search/artist?q=${encodeURIComponent(cleanName)}`, {
                    timeout: 4500
                }).catch(() => null);
                const match = dzRes?.data?.data?.[0];
                if (match) {
                    const img = match.picture_xl || match.picture_big;
                    if (img && !img.includes('artist//') && !isCircularMaskUrl(img)) {
                        if (!heroBanner)
                            heroBanner = img;
                        if (!avatar)
                            avatar = img;
                        source = 'deezer';
                    }
                }
            }
            catch (err) {
                console.warn(`[ArtistMetadata] Deezer lookup failed for "${cleanName}": ${err.message}`);
            }
        }
        // ─────────────────────────────────────────────────────────────
        // 4. FALLBACK 3: Apple Music / iTunes (STRICT: Bounding Box bb.jpg ONLY, NEVER cw.png or _cropped.png)
        // ─────────────────────────────────────────────────────────────
        if (!heroBanner || !avatar) {
            try {
                const searchRes = await axios_1.default.get(`https://itunes.apple.com/search`, {
                    params: { term: cleanName, media: 'music', entity: 'musicArtist', limit: 1 },
                    timeout: 4000
                }).catch(() => null);
                const match = searchRes?.data?.results?.[0];
                if (match?.artistLinkUrl) {
                    const pageRes = await axios_1.default.get(match.artistLinkUrl, {
                        headers: {
                            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                            'Accept-Language': 'en-US,en;q=0.9',
                        },
                        timeout: 5000
                    }).catch(() => null);
                    if (pageRes?.data) {
                        const html = pageRes.data;
                        const $ = cheerio.load(html);
                        const ogImage = $('meta[property="og:image"]').attr('content');
                        // Strictly reject any _cropped.png or cw.png
                        if (ogImage && ogImage.includes('mzstatic') && !isCircularMaskUrl(ogImage)) {
                            const bbImage = ogImage.replace(/\/\d+x\d+.*?\.(png|jpg|webp)/, '/600x600bb.jpg');
                            if (!isCircularMaskUrl(bbImage)) {
                                heroBanner = bbImage;
                                avatar = bbImage;
                                source = 'apple_music';
                            }
                        }
                        const bioText = $('p[data-testid="artist-bio-text"], .artist-bio__text, [class*="editorial-notes"]').first().text().trim();
                        if (bioText && bioText.length > 30)
                            bio = bioText;
                    }
                }
            }
            catch { }
        }
        // If we found any valid images, save them directly to database (only if free from circular masks)
        if (heroBanner || avatar) {
            try {
                const updateData = {};
                if (heroBanner && !isCircularMaskUrl(heroBanner)) {
                    updateData.coverUrl = heroBanner;
                }
                if (avatar && !isCircularMaskUrl(avatar)) {
                    updateData.imageUrl = avatar;
                }
                if (bio && (!existing?.bio || existing.bio.length < 30)) {
                    updateData.bio = bio;
                }
                if (Object.keys(updateData).length > 0) {
                    await prisma_js_1.prisma.artist.update({
                        where: { id: artistId },
                        data: updateData
                    });
                    console.log(`[ArtistMetadata] Successfully persisted clean ${source} visuals to DB for artist "${cleanName}"`);
                }
            }
            catch (dbErr) {
                console.warn(`[ArtistMetadata] Failed to save visuals to DB for "${cleanName}": ${dbErr.message}`);
            }
        }
        return {
            coverUrl: (!isCircularMaskUrl(heroBanner) ? heroBanner : null) || (!isCircularMaskUrl(existing?.coverUrl) ? existing?.coverUrl : null) || null,
            imageUrl: (!isCircularMaskUrl(avatar) ? avatar : null) || (!isCircularMaskUrl(existing?.imageUrl) ? existing?.imageUrl : null) || null,
            bio: bio || existing?.bio || null,
            source
        };
    }
}
exports.ArtistMetadataService = ArtistMetadataService;
