"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.jiosaavnCatalog = exports.JioSaavnCatalogService = void 0;
const axios_1 = __importDefault(require("axios"));
const provider_cache_service_js_1 = require("./provider-cache.service.js");
const clean_cdn_audio_service_js_1 = require("./clean-cdn-audio.service.js");
class JioSaavnCatalogService {
    name = 'jiosaavn';
    baseUrl = 'https://www.jiosaavn.com/api.php';
    userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';
    isAvailable() {
        return true;
    }
    cleanString(str) {
        if (!str)
            return '';
        return str
            .replace(/&quot;/g, '"')
            .replace(/&#039;/g, "'")
            .replace(/&amp;/g, '&')
            .replace(/&lt;/g, '<')
            .replace(/&gt;/g, '>')
            .trim();
    }
    cleanImage(url) {
        if (!url)
            return '';
        if (url.includes('share-image') || url.includes('default-artist') || url.includes('default_artist') || url.includes('_i/')) {
            return '';
        }
        return url.replace('150x150', '500x500').replace('50x50', '500x500');
    }
    parseBio(rawBio) {
        if (!rawBio)
            return '';
        try {
            const parsed = typeof rawBio === 'string' ? JSON.parse(rawBio) : rawBio;
            if (Array.isArray(parsed)) {
                return parsed.map((p) => p.text || p).join(' ').trim();
            }
            if (typeof parsed === 'string')
                return parsed.trim();
        }
        catch {
            if (typeof rawBio === 'string')
                return rawBio.trim();
        }
        return '';
    }
    /**
     * Normalizes a raw JioSaavn track object into the canonical NormalizedTrack structure.
     */
    normalizeTrack(raw) {
        if (!raw || (!raw.id && !raw.song && !raw.title))
            return null;
        const id = String(raw.id || '').trim();
        const title = this.cleanString(raw.title || raw.song);
        if (!id || !title)
            return null;
        const moreInfo = raw.more_info || {};
        const albumId = moreInfo.album_id || raw.albumid || raw.album_id ? String(moreInfo.album_id || raw.albumid || raw.album_id).trim() : undefined;
        const albumTitle = this.cleanString(moreInfo.album || raw.album || 'Single');
        const coverUrl = this.cleanImage(raw.image || moreInfo.image);
        const duration = parseInt(moreInfo.duration || raw.duration || '180', 10) || 180;
        const rawYear = parseInt(raw.year || moreInfo.release_date?.slice(0, 4) || '0', 10) || undefined;
        const year = rawYear && rawYear > 1900 && rawYear < 2100 ? rawYear : undefined;
        let releaseDate;
        const rawRelDate = moreInfo.release_date || raw.release_date;
        if (rawRelDate && !isNaN(new Date(rawRelDate).getTime())) {
            releaseDate = new Date(rawRelDate);
        }
        else if (year) {
            releaseDate = new Date(`${year}-01-01`);
        }
        const copyright = this.cleanString(moreInfo.copyright_text || raw.copyright_text);
        const label = this.cleanString(moreInfo.label || raw.label);
        const playCount = parseInt(raw.play_count || moreInfo.play_count || '0', 10) || 0;
        const hasLyrics = moreInfo.has_lyrics === 'true' || Boolean(moreInfo.lyrics_id);
        // Audio stream URL resolution (Pristine 320kbps CDN)
        const encMedia = moreInfo.encrypted_media_url || raw.encrypted_media_url;
        let audioUrl;
        if (encMedia) {
            audioUrl = clean_cdn_audio_service_js_1.CleanCdnAudioService.decryptSaavnMediaUrl(encMedia, '320') ||
                clean_cdn_audio_service_js_1.CleanCdnAudioService.decryptSaavnMediaUrl(encMedia, '160') ||
                undefined;
        }
        // Artist mapping with canonical provider IDs and roles
        const artists = [];
        const artistMap = moreInfo.artistMap || raw.artistMap || {};
        const rawAllArtists = Array.isArray(artistMap.artists) ? artistMap.artists : [];
        const rawPrimaryArtists = Array.isArray(artistMap.primary_artists) ? artistMap.primary_artists : [];
        const seenArtists = new Set();
        // Process primary artists first
        for (const pa of rawPrimaryArtists) {
            if (!pa.id)
                continue;
            const aId = String(pa.id).trim();
            const aName = this.cleanString(pa.name);
            if (!aName)
                continue;
            if (!seenArtists.has(`${aId}:primary`)) {
                seenArtists.add(`${aId}:primary`);
                artists.push({
                    id: aId,
                    name: aName,
                    role: 'primary',
                    imageUrl: this.cleanImage(pa.image)
                });
            }
        }
        // Process all related artists (music composers, singers, lyricists)
        for (const a of rawAllArtists) {
            if (!a.id)
                continue;
            const aId = String(a.id).trim();
            const aName = this.cleanString(a.name);
            if (!aName)
                continue;
            let role = 'primary';
            const rawRole = (a.role || '').toLowerCase();
            if (rawRole.includes('music') || rawRole.includes('composer'))
                role = 'music';
            else if (rawRole.includes('singer'))
                role = 'singer';
            else if (rawRole.includes('lyric'))
                role = 'lyricist';
            else if (rawRole.includes('starring'))
                role = 'starring';
            else if (rawRole.includes('featured'))
                role = 'featured';
            const key = `${aId}:${role}`;
            if (!seenArtists.has(key)) {
                seenArtists.add(key);
                artists.push({
                    id: aId,
                    name: aName,
                    role,
                    imageUrl: this.cleanImage(a.image)
                });
            }
        }
        // Fallback if artistMap was missing or empty: parse primary_artists string
        if (artists.length === 0) {
            const rawString = this.cleanString(raw.primary_artists || moreInfo.primary_artists || moreInfo.singers || raw.singers || moreInfo.music || raw.music || 'Unknown Artist');
            const names = rawString.split(/,\s*/).filter(Boolean);
            for (let i = 0; i < names.length; i++) {
                const name = names[i];
                artists.push({
                    id: `unknown-${encodeURIComponent(name.toLowerCase())}`,
                    name,
                    role: i === 0 ? 'primary' : 'featured'
                });
            }
        }
        const primaryArtist = artists.find(a => a.role === 'primary') || artists[0] || {
            id: 'unknown-artist',
            name: 'Unknown Artist',
            role: 'primary'
        };
        return {
            id,
            provider: 'jiosaavn',
            title,
            duration,
            albumId,
            albumTitle,
            coverUrl,
            audioUrl: audioUrl || `/api/utils/stream-youtube?url=${encodeURIComponent(`${primaryArtist.name} - ${title}`)}&title=${encodeURIComponent(title)}&artist=${encodeURIComponent(primaryArtist.name)}&trackId=saavn-${id}`,
            artists,
            primaryArtist,
            language: raw.language ? this.cleanString(raw.language).toLowerCase() : undefined,
            year,
            releaseDate,
            copyright: copyright || undefined,
            label: label || undefined,
            playCount,
            hasLyrics,
            genre: moreInfo.label ? `${this.cleanString(moreInfo.label)}` : undefined
        };
    }
    /**
     * Fetches full track metadata by canonical provider track ID.
     */
    async getTrack(providerTrackId) {
        const cleanId = String(providerTrackId).replace(/^saavn-/, '').trim();
        if (!cleanId)
            return null;
        const cacheKey = `jiosaavn:track:${cleanId}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const res = await axios_1.default.get(this.baseUrl, {
                params: {
                    __call: 'song.getDetails',
                    pids: cleanId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': this.userAgent },
                timeout: 4500
            });
            const songs = res.data?.songs || (Array.isArray(res.data) ? res.data : []);
            const raw = songs.find((song) => String(song?.id) === cleanId) || res.data?.[cleanId];
            if (!raw)
                return null;
            const track = this.normalizeTrack(raw);
            if (track && track.id !== cleanId)
                return null;
            if (track) {
                await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, track, 604800, 'jiosaavn'); // 7 days TTL
            }
            return track;
        }
        catch (err) {
            console.warn(`[JioSaavnCatalog] getTrack failed for "${cleanId}":`, err.message);
            return null;
        }
    }
    /**
     * Fetches full album metadata and its complete tracklist by canonical provider album ID.
     */
    async getAlbum(providerAlbumId) {
        const cleanId = String(providerAlbumId).replace(/^saavn-album-/, '').replace(/^saavn-/, '').trim();
        if (!cleanId)
            return null;
        const cacheKey = `jiosaavn:album:v2:${cleanId}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const res = await axios_1.default.get(this.baseUrl, {
                params: {
                    __call: 'content.getAlbumDetails',
                    albumid: cleanId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': this.userAgent },
                timeout: 4500
            });
            const data = res.data;
            if (!data || String(data.id || data.albumid) !== cleanId || (!data.title && !data.name))
                return null;
            const title = this.cleanString(data.title || data.name);
            const coverUrl = this.cleanImage(data.image);
            const rawSongs = data.list || data.songs || [];
            // Extract year & releaseDate accurately from album or first song
            const firstSongDate = rawSongs[0]?.more_info?.release_date || rawSongs[0]?.release_date;
            const rawYear = parseInt(data.year || (data.release_date ? data.release_date.slice(0, 4) : '') || (firstSongDate ? firstSongDate.slice(0, 4) : '') || rawSongs[0]?.year || '0', 10) || undefined;
            const year = rawYear && rawYear > 1900 && rawYear < 2100 ? rawYear : undefined;
            let releaseDate;
            const rawRelDate = data.release_date || data.more_info?.release_date || firstSongDate;
            if (rawRelDate && !isNaN(new Date(rawRelDate).getTime())) {
                releaseDate = new Date(rawRelDate);
            }
            else if (year) {
                releaseDate = new Date(`${year}-01-01`);
            }
            const copyright = this.cleanString(data.more_info?.copyright_text || rawSongs[0]?.more_info?.copyright_text);
            const label = this.cleanString(data.more_info?.label || rawSongs[0]?.more_info?.label);
            const language = data.language ? this.cleanString(data.language).toLowerCase() : undefined;
            const songCount = parseInt(data.more_info?.song_count || data.song_count || String(rawSongs.length || 1), 10) || Math.max(rawSongs.length, 1);
            const isSingle = songCount <= 1 || rawSongs.length <= 1;
            const tracks = [];
            const albumArtistsMap = new Map();
            for (let i = 0; i < rawSongs.length; i++) {
                const t = this.normalizeTrack(rawSongs[i]);
                if (t) {
                    t.trackNumber = i + 1;
                    t.albumId = cleanId;
                    t.albumTitle = title;
                    tracks.push(t);
                    for (const a of t.artists) {
                        if (a.id && !albumArtistsMap.has(a.id)) {
                            albumArtistsMap.set(a.id, a);
                        }
                    }
                }
            }
            const primaryArtist = tracks[0]?.primaryArtist || {
                id: `unknown-${cleanId}`,
                name: this.cleanString(data.primary_artists || 'Various Artists'),
                role: 'primary'
            };
            const album = {
                id: cleanId,
                provider: 'jiosaavn',
                title,
                coverUrl,
                releaseDate,
                year,
                language,
                genre: language ? `${language.charAt(0).toUpperCase() + language.slice(1)} Soundtrack` : 'Soundtrack',
                copyright: copyright || undefined,
                label: label || undefined,
                trackCount: songCount,
                songCount: songCount,
                isSingle,
                subtitle: data.subtitle || data.header_desc,
                description: data.header_desc || data.description,
                primaryArtist,
                artists: Array.from(albumArtistsMap.values()),
                tracks
            };
            await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, album, 604800, 'jiosaavn'); // 7 days TTL
            return album;
        }
        catch (err) {
            console.warn(`[JioSaavnCatalog] getAlbum failed for "${cleanId}":`, err.message);
            return null;
        }
    }
    /**
     * Fetches full artist details by canonical provider artist ID.
     */
    async getArtist(providerArtistId) {
        const cleanId = String(providerArtistId).replace(/^saavn-artist-/, '').replace(/^artist-/, '').trim();
        if (!cleanId)
            return null;
        const cacheKey = `jiosaavn:artist:${cleanId}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const res = await axios_1.default.get(this.baseUrl, {
                params: {
                    __call: 'artist.getArtistPageDetails',
                    artistId: cleanId,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0',
                    n_song: 50,
                    n_album: 50
                },
                headers: { 'User-Agent': this.userAgent },
                timeout: 5000
            });
            const data = res.data;
            if (!data || !data.name)
                return null;
            const name = this.cleanString(data.name);
            const imageUrl = this.cleanImage(data.image);
            const bio = this.parseBio(data.bio);
            const followerCount = parseInt(data.follower_count || data.fan_count || '0', 10) || 0;
            const fanCount = parseInt(data.fan_count || '0', 10) || 0;
            const isVerified = Boolean(data.isVerified === true || data.isVerified === 'true');
            const dob = data.dob ? this.cleanString(data.dob) : undefined;
            const wiki = data.wiki ? this.cleanString(data.wiki) : undefined;
            const fb = data.fb ? this.cleanString(data.fb) : undefined;
            const twitter = data.twitter ? this.cleanString(data.twitter) : undefined;
            // Parse top songs
            const rawTopSongs = data.topSongs || [];
            const topSongs = [];
            for (const s of rawTopSongs) {
                const t = this.normalizeTrack(s);
                if (t)
                    topSongs.push(t);
            }
            // Parse albums
            const rawAlbums = data.topAlbums || [];
            const albums = [];
            for (const alb of rawAlbums) {
                if (!alb.id)
                    continue;
                const albTitle = this.cleanString(alb.title || alb.name);
                if (!albTitle)
                    continue;
                const albCover = this.cleanImage(alb.image);
                const albYear = parseInt(alb.year || alb.more_info?.release_date?.slice(0, 4) || '0', 10) || undefined;
                let albRelDate;
                const rawDate = alb.more_info?.release_date || alb.release_date;
                if (rawDate && !isNaN(new Date(rawDate).getTime())) {
                    albRelDate = new Date(rawDate);
                }
                else if (albYear) {
                    albRelDate = new Date(`${albYear}-01-01`);
                }
                const sCount = parseInt(alb.more_info?.song_count || alb.song_count || '10', 10) || 10;
                albums.push({
                    id: String(alb.id),
                    provider: 'jiosaavn',
                    title: albTitle,
                    coverUrl: albCover,
                    year: albYear,
                    releaseDate: albRelDate,
                    trackCount: sCount,
                    songCount: sCount,
                    isSingle: sCount <= 1,
                    type: 'album',
                    subtitle: alb.subtitle,
                    language: alb.language ? this.cleanString(alb.language).toLowerCase() : undefined,
                    genre: alb.language ? `${alb.language.charAt(0).toUpperCase() + alb.language.slice(1)} Soundtrack` : 'Soundtrack',
                    primaryArtist: { id: cleanId, name, imageUrl },
                    artists: [{ id: cleanId, name, imageUrl }],
                    tracks: []
                });
            }
            // Parse singles (in JioSaavn, singles are single-track albums / EPs)
            const rawSingles = data.singles || [];
            const singles = [];
            for (const sg of rawSingles) {
                if (!sg.id)
                    continue;
                const sgTitle = this.cleanString(sg.title || sg.name);
                if (!sgTitle)
                    continue;
                const sgCover = this.cleanImage(sg.image);
                const sgYear = parseInt(sg.year || sg.more_info?.release_date?.slice(0, 4) || '0', 10) || undefined;
                let sgRelDate;
                const rawDate = sg.more_info?.release_date || sg.release_date;
                if (rawDate && !isNaN(new Date(rawDate).getTime())) {
                    sgRelDate = new Date(rawDate);
                }
                else if (sgYear) {
                    sgRelDate = new Date(`${sgYear}-01-01`);
                }
                const releaseId = sg.more_info?.album_id || sg.albumid || sg.album_id || sg.id;
                if (!/^\d+$/.test(String(releaseId)))
                    continue;
                singles.push({
                    id: `saavn-album-${releaseId}`,
                    provider: 'jiosaavn',
                    title: sgTitle,
                    coverUrl: sgCover,
                    year: sgYear,
                    releaseDate: sgRelDate,
                    trackCount: 1,
                    songCount: 1,
                    isSingle: true,
                    type: 'album',
                    subtitle: sgYear ? `Single • ${sgYear}` : (sg.subtitle || 'Single'),
                    primaryArtist: { id: cleanId, name, imageUrl },
                    artists: [{ id: cleanId, name, imageUrl }],
                    tracks: []
                });
            }
            // Parse dedicated artist playlists ("Just [Artist]")
            const rawDedicated = data.dedicated_artist_playlist || [];
            const dedicatedPlaylists = rawDedicated.map((pl, idx) => {
                const plTitle = this.cleanString(pl.title || pl.name);
                const plCover = this.cleanImage(pl.image);
                const count = parseInt(pl.more_info?.song_count || '50', 10) || 50;
                return {
                    id: `saavn-playlist-${pl.id || idx}`,
                    title: plTitle,
                    name: plTitle,
                    subtitle: pl.subtitle || `${count} Songs`,
                    coverUrl: plCover,
                    image: plCover,
                    trackCount: count,
                    type: 'playlist',
                    isVirtual: true
                };
            }).filter((p) => p.title && p.coverUrl);
            // Parse featured playlists ("Featured In")
            const rawFeatured = data.featured_artist_playlist || [];
            const featuredInPlaylists = rawFeatured.map((pl, idx) => {
                const plTitle = this.cleanString(pl.title || pl.name);
                const plCover = this.cleanImage(pl.image);
                const count = parseInt(pl.more_info?.song_count || '50', 10) || 50;
                return {
                    id: `saavn-playlist-${pl.id || idx}`,
                    title: plTitle,
                    name: plTitle,
                    subtitle: pl.subtitle || `${count} Songs`,
                    coverUrl: plCover,
                    image: plCover,
                    trackCount: count,
                    type: 'playlist',
                    isVirtual: true
                };
            }).filter((p) => p.title && p.coverUrl);
            // Parse latest releases
            const rawLatest = data.latest_release || [];
            const latestReleases = rawLatest.map((lr, idx) => {
                const lrTitle = this.cleanString(lr.title || lr.name);
                const lrCover = this.cleanImage(lr.image);
                const lrYear = parseInt(lr.year || '0', 10) || undefined;
                let lrRelDate;
                const rawDate = lr.more_info?.release_date || lr.release_date;
                if (rawDate && !isNaN(new Date(rawDate).getTime())) {
                    lrRelDate = new Date(rawDate);
                }
                else if (lrYear) {
                    lrRelDate = new Date(`${lrYear}-01-01`);
                }
                return {
                    id: `saavn-album-${lr.more_info?.album_id || lr.albumid || lr.album_id || lr.id}`,
                    title: lrTitle,
                    name: lrTitle,
                    subtitle: lr.subtitle || lr.description || (lrYear ? `Released ${lrYear}` : 'Latest Release'),
                    coverUrl: lrCover,
                    image: lrCover,
                    year: lrYear ? String(lrYear) : '',
                    releaseDate: lrRelDate,
                    trackCount: parseInt(lr.more_info?.song_count || '1', 10) || 1,
                    type: 'album',
                    isVirtual: true
                };
            }).filter((lr) => lr.title && lr.coverUrl && /^saavn-album-\d+$/.test(lr.id));
            // Parse similar / related artists
            const rawSimilar = data.similarArtists || [];
            const relatedArtists = [];
            for (const sim of rawSimilar) {
                if (!sim.id || !sim.name)
                    continue;
                const simPic = this.cleanImage(sim.image_url || sim.image);
                if (simPic) {
                    relatedArtists.push({
                        id: String(sim.id),
                        name: this.cleanString(sim.name),
                        imageUrl: simPic,
                        role: 'primary'
                    });
                }
            }
            const artist = {
                id: cleanId,
                provider: 'jiosaavn',
                name,
                imageUrl,
                coverUrl: imageUrl,
                bio,
                followerCount,
                fanCount,
                isVerified,
                dob,
                fb,
                twitter,
                wiki,
                topSongs,
                albums,
                singles,
                dedicatedPlaylists,
                featuredInPlaylists,
                latestReleases,
                relatedArtists
            };
            await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, artist, 86400, 'jiosaavn'); // 24 hours TTL
            return artist;
        }
        catch (err) {
            console.warn(`[JioSaavnCatalog] getArtist failed for "${cleanId}":`, err.message);
            return null;
        }
    }
    /**
     * Search catalog for tracks, artists, and albums.
     */
    async search(query, storefront = 'in', limit = 15) {
        const cleanQ = query.trim();
        if (!cleanQ)
            return { tracks: [], artists: [], albums: [] };
        const cacheKey = `jiosaavn:search:${encodeURIComponent(cleanQ.toLowerCase())}:${limit}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const [songsRes, artistsRes, albumsRes] = await Promise.all([
                axios_1.default.get(this.baseUrl, {
                    params: { __call: 'search.getResults', q: cleanQ, p: 1, n: limit, _format: 'json', _marker: '0', api_version: '4', ctx: 'web6dot0' },
                    headers: { 'User-Agent': this.userAgent },
                    timeout: 4000
                }).catch(() => ({ data: { results: [] } })),
                axios_1.default.get(this.baseUrl, {
                    params: { __call: 'search.getArtistResults', q: cleanQ, p: 1, n: Math.min(limit, 8), _format: 'json', _marker: '0', api_version: '4', ctx: 'web6dot0' },
                    headers: { 'User-Agent': this.userAgent },
                    timeout: 4000
                }).catch(() => ({ data: { results: [] } })),
                axios_1.default.get(this.baseUrl, {
                    params: { __call: 'search.getAlbumResults', q: cleanQ, p: 1, n: Math.min(limit, 8), _format: 'json', _marker: '0', api_version: '4', ctx: 'web6dot0' },
                    headers: { 'User-Agent': this.userAgent },
                    timeout: 4000
                }).catch(() => ({ data: { results: [] } }))
            ]);
            const tracks = [];
            for (const raw of songsRes.data?.results || []) {
                const t = this.normalizeTrack(raw);
                if (t)
                    tracks.push(t);
            }
            const artists = [];
            for (const a of artistsRes.data?.results || []) {
                if (!a.id || !a.name)
                    continue;
                const pic = this.cleanImage(a.image);
                // Requirement: Hide any artist without a valid ID and image from home cards and lists
                if (!pic)
                    continue;
                artists.push({
                    id: String(a.id),
                    provider: 'jiosaavn',
                    name: this.cleanString(a.name),
                    imageUrl: pic,
                    topSongs: [],
                    albums: [],
                    singles: [],
                    relatedArtists: []
                });
            }
            const albums = [];
            for (const alb of albumsRes.data?.results || []) {
                if (!alb.id)
                    continue;
                const albTitle = this.cleanString(alb.title || alb.name);
                const albCover = this.cleanImage(alb.image);
                if (!albTitle || !albCover)
                    continue;
                albums.push({
                    id: String(alb.id),
                    provider: 'jiosaavn',
                    title: albTitle,
                    coverUrl: albCover,
                    primaryArtist: {
                        id: String(alb.more_info?.artist_id || '0'),
                        name: this.cleanString(alb.more_info?.primary_artists || 'Various Artists')
                    },
                    artists: [],
                    tracks: []
                });
            }
            const result = { tracks: tracks.slice(0, limit), artists: artists.slice(0, 8), albums: albums.slice(0, 8) };
            await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, result, 3600, 'jiosaavn'); // 1 hour TTL
            return result;
        }
        catch (err) {
            console.warn(`[JioSaavnCatalog] search failed for "${cleanQ}":`, err.message);
            return { tracks: [], artists: [], albums: [] };
        }
    }
    /**
     * Fetches trending tracks, optionally targeted by language.
     */
    async getTrending(language, storefront = 'in', limit = 25) {
        const lang = (language || '').toLowerCase().trim();
        const cacheKey = `jiosaavn:trending:${lang || 'all'}:${limit}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const q = lang ? `Trending ${lang}` : 'Trending Hits';
            const searchRes = await this.search(q, storefront, limit);
            if (searchRes.tracks.length > 0) {
                await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, searchRes.tracks, 3600, 'jiosaavn'); // 1 hour TTL
                return searchRes.tracks;
            }
            return [];
        }
        catch {
            return [];
        }
    }
    /**
     * Fetches latest new release tracks, optionally targeted by language.
     */
    async getNewReleases(language, storefront = 'in', limit = 25) {
        const lang = (language || '').toLowerCase().trim();
        const cacheKey = `jiosaavn:new_releases:${lang || 'all'}:${limit}`;
        const cached = await provider_cache_service_js_1.ProviderCacheService.get(cacheKey);
        if (cached)
            return cached;
        try {
            const q = lang ? `Latest ${lang} Hits` : 'Latest Hits';
            const searchRes = await this.search(q, storefront, limit);
            if (searchRes.tracks.length > 0) {
                await provider_cache_service_js_1.ProviderCacheService.set(cacheKey, searchRes.tracks, 3600, 'jiosaavn'); // 1 hour TTL
                return searchRes.tracks;
            }
            return [];
        }
        catch {
            return [];
        }
    }
    /**
     * Artist Radio / Similar track pool.
     */
    async getArtistRadio(providerArtistId, limit = 20) {
        const artist = await this.getArtist(providerArtistId);
        if (!artist)
            return [];
        const radioPool = [...artist.topSongs];
        // Gather songs from related artists if needed
        for (const rel of artist.relatedArtists.slice(0, 3)) {
            if (radioPool.length >= limit)
                break;
            const relArtist = await this.getArtist(rel.id);
            if (relArtist?.topSongs) {
                radioPool.push(...relArtist.topSongs.slice(0, 5));
            }
        }
        return radioPool.slice(0, limit);
    }
    /**
     * Track suggestions based on song / album context.
     */
    async getSongSuggestions(providerTrackId, limit = 15) {
        const track = await this.getTrack(providerTrackId);
        if (!track)
            return [];
        if (track.albumId) {
            const album = await this.getAlbum(track.albumId);
            if (album?.tracks?.length) {
                const others = album.tracks.filter(t => t.id !== track.id);
                if (others.length >= limit)
                    return others.slice(0, limit);
            }
        }
        if (track.primaryArtist?.id && !track.primaryArtist.id.startsWith('unknown')) {
            const artist = await this.getArtist(track.primaryArtist.id);
            if (artist?.topSongs) {
                return artist.topSongs.filter(t => t.id !== track.id).slice(0, limit);
            }
        }
        return [];
    }
    /**
     * Fast autocomplete search hints
     */
    async getSearchHints(query, storefront = 'in') {
        const cleanQ = query.trim();
        if (!cleanQ)
            return [];
        try {
            const res = await axios_1.default.get(this.baseUrl, {
                params: {
                    __call: 'autocomplete.get',
                    query: cleanQ,
                    _format: 'json',
                    _marker: '0',
                    api_version: '4',
                    ctx: 'web6dot0'
                },
                headers: { 'User-Agent': this.userAgent },
                timeout: 2500
            });
            const top = res.data?.topquery?.data || [];
            const songs = res.data?.songs?.data || [];
            return [...top, ...songs].map((x) => this.cleanString(x.title || x.song)).filter(Boolean).slice(0, 8);
        }
        catch {
            return [];
        }
    }
}
exports.JioSaavnCatalogService = JioSaavnCatalogService;
exports.jiosaavnCatalog = new JioSaavnCatalogService();
