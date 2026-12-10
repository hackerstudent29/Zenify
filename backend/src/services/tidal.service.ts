import { config } from '../config/env';

interface TidalResource {
  id: string;
  type: string;
  attributes?: Record<string, any>;
  relationships?: Record<string, { data?: Array<{ id: string; type: string }> | { id: string; type: string } | null }>;
}

interface TidalDocument {
  data?: TidalResource | TidalResource[] | null;
  included?: TidalResource[];
}

export interface TidalTrackItem {
  id: string;
  title: string;
  artist: string;
  artists: string[];
  album: string;
  durationSeconds: number;
  coverUrl: string | null;
  animatedCoverUrl: string | null;
  isrc: string | null;
  bpm: number | null;
  key: string | null;
  keyScale: string | null;
  explicit: boolean;
  copyright: string | null;
}

export interface TidalMotionResult {
  url: string | null;
  coverUrl: string | null;
  bpm: number | null;
  key: string | null;
  keyScale: string | null;
  tidalId: string | null;
}

class TidalService {
  private accessToken: string | null = null;
  private tokenExpiresAt = 0;
  private tokenInFlight: Promise<string | null> | null = null;
  private readonly cache = new Map<string, { value: unknown; expiresAt: number }>();

  get isConfigured(): boolean {
    return Boolean(config.TIDAL_CLIENT_ID?.trim() && config.TIDAL_CLIENT_SECRET?.trim());
  }

  private getCached<T>(key: string): T | null {
    const entry = this.cache.get(key);
    if (!entry) return null;
    if (Date.now() > entry.expiresAt) {
      this.cache.delete(key);
      return null;
    }
    return entry.value as T;
  }

  private setCached(key: string, value: unknown, ttlMs = 15 * 60 * 1000): void {
    this.cache.set(key, { value, expiresAt: Date.now() + ttlMs });
    if (this.cache.size > 300) {
      const firstKey = this.cache.keys().next().value;
      if (firstKey) this.cache.delete(firstKey);
    }
  }

  private async getToken(): Promise<string | null> {
    if (!this.isConfigured) return null;
    if (this.accessToken && Date.now() < this.tokenExpiresAt - 30_000) {
      return this.accessToken;
    }
    if (this.tokenInFlight) return this.tokenInFlight;

    this.tokenInFlight = (async () => {
      try {
        const creds = Buffer.from(
          `${config.TIDAL_CLIENT_ID!.trim()}:${config.TIDAL_CLIENT_SECRET!.trim()}`,
        ).toString('base64');
        const res = await fetch('https://auth.tidal.com/v1/oauth2/token', {
          method: 'POST',
          headers: {
            Authorization: `Basic ${creds}`,
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: 'grant_type=client_credentials',
          signal: AbortSignal.timeout(5000),
        });
        if (!res.ok) return null;
        const json = (await res.json()) as { access_token?: string; expires_in?: number };
        if (!json.access_token) return null;
        this.accessToken = json.access_token;
        this.tokenExpiresAt = Date.now() + (json.expires_in ?? 3600) * 1000;
        return this.accessToken;
      } catch {
        return null;
      } finally {
        this.tokenInFlight = null;
      }
    })();

    return this.tokenInFlight;
  }

  private async apiGet(path: string, params: Record<string, string> = {}): Promise<TidalDocument | null> {
    const token = await this.getToken();
    if (!token) return null;

    const url = new URL(`https://openapi.tidal.com/v2${path}`);
    for (const [k, v] of Object.entries(params)) {
      if (v) url.searchParams.set(k, v);
    }

    try {
      const res = await fetch(url.toString(), {
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: 'application/vnd.api+json',
        },
        signal: AbortSignal.timeout(6000),
      });
      if (!res.ok) return null;
      return (await res.json()) as TidalDocument;
    } catch {
      return null;
    }
  }

  private indexIncluded(included?: TidalResource[]): Map<string, TidalResource> {
    const map = new Map<string, TidalResource>();
    if (!included) return map;
    for (const r of included) {
      map.set(`${r.type}:${r.id}`, r);
    }
    return map;
  }

  private parseIsoDurationSeconds(raw: unknown): number {
    if (typeof raw === 'number' && Number.isFinite(raw)) return Math.round(raw);
    if (typeof raw !== 'string') return 0;
    const m = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?$/i.exec(raw.trim());
    if (!m) return 0;
    const h = Number(m[1] ?? 0);
    const min = Number(m[2] ?? 0);
    const s = Number(m[3] ?? 0);
    return Math.round(h * 3600 + min * 60 + s);
  }

  private pickArtworkUrls(
    artworks: TidalResource[],
  ): { coverUrl: string | null; videoUrl: string | null } {
    let coverUrl: string | null = null;
    let videoUrl: string | null = null;

    for (const art of artworks) {
      const attrs = art.attributes ?? {};
      const mediaType = String(attrs.mediaType ?? '').toUpperCase();
      const files = Array.isArray(attrs.files) ? attrs.files : [];
      for (const f of files) {
        const href = typeof f?.href === 'string' ? f.href : null;
        if (!href) continue;
        const isVideo =
          mediaType === 'VIDEO' ||
          /\.(mp4|m3u8)(\?|$)/i.test(href) ||
          String(f?.meta?.mimeType ?? '').toLowerCase().startsWith('video/');
        if (isVideo && !videoUrl) {
          videoUrl = href;
        } else if (!isVideo && !coverUrl) {
          coverUrl = href;
        }
      }
      if (!coverUrl && typeof attrs.url === 'string') {
        coverUrl = attrs.url;
      }
    }

    return { coverUrl, videoUrl };
  }

  private resolveRelated(
    resource: TidalResource,
    relName: string,
    index: Map<string, TidalResource>,
  ): TidalResource[] {
    const raw = resource.relationships?.[relName]?.data;
    if (!raw) return [];
    const list = Array.isArray(raw) ? raw : [raw];
    const out: TidalResource[] = [];
    for (const ref of list) {
      const found = index.get(`${ref.type}:${ref.id}`);
      if (found) out.push(found);
    }
    return out;
  }

  private normalizeTrack(
    track: TidalResource,
    index: Map<string, TidalResource>,
  ): TidalTrackItem {
    const attrs = track.attributes ?? {};
    const artists = this.resolveRelated(track, 'artists', index);
    const albums = this.resolveRelated(track, 'albums', index);
    const trackArt = this.resolveRelated(track, 'artworks', index);
    const albumArt = albums.flatMap((a) => this.resolveRelated(a, 'coverArt', index));
    const { coverUrl, videoUrl } = this.pickArtworkUrls([...trackArt, ...albumArt]);

    const artistNames = artists
      .map((a) => String(a.attributes?.name ?? '').trim())
      .filter(Boolean);
    const albumTitle = String(albums[0]?.attributes?.title ?? '').trim();
    const bpmVal = typeof attrs.bpm === 'number' ? attrs.bpm : null;

    return {
      id: track.id,
      title: String(attrs.title ?? '').trim(),
      artist: artistNames.join(', '),
      artists: artistNames,
      album: albumTitle,
      durationSeconds: this.parseIsoDurationSeconds(attrs.duration),
      coverUrl,
      animatedCoverUrl: videoUrl,
      isrc: typeof attrs.isrc === 'string' ? attrs.isrc : null,
      bpm: bpmVal,
      key: typeof attrs.key === 'string' ? attrs.key : null,
      keyScale: typeof attrs.keyScale === 'string' ? attrs.keyScale : null,
      explicit: Boolean(attrs.explicit),
      copyright: typeof attrs.copyright === 'string' ? attrs.copyright : null,
    };
  }

  private norm(s: string): string {
    return s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  }

  private pickBestTrack(
    tracks: TidalTrackItem[],
    title: string,
    artist: string,
  ): TidalTrackItem | null {
    if (tracks.length === 0) return null;
    const nt = this.norm(title);
    const na = this.norm(artist);
    let best = tracks[0];
    let bestScore = -1;
    for (const t of tracks) {
      let score = 0;
      const tt = this.norm(t.title);
      const ta = this.norm(t.artist);
      if (tt === nt) score += 50;
      else if (tt.includes(nt) || nt.includes(tt)) score += 25;
      if (na && (ta === na || ta.includes(na) || na.includes(ta))) score += 40;
      if (t.bpm != null) score += 5;
      if (t.animatedCoverUrl) score += 15;
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    return best;
  }

  async getTrackMetadata(params: {
    title: string;
    artist: string;
    album?: string;
    countryCode?: string;
  }): Promise<TidalTrackItem | null> {
    const country = (params.countryCode || 'US').toUpperCase();
    const q = `${params.title} ${params.artist}`.trim();
    if (!q) return null;
    const cacheKey = `meta:${country}:${this.norm(q)}`;
    const cached = this.getCached<TidalTrackItem | null>(cacheKey);
    if (cached !== null) return cached;

    const doc = await this.apiGet('/searchResults', {
      'filter[query]': q,
      countryCode: country,
      include: 'tracks,tracks.artists,tracks.albums,tracks.artworks,albums.coverArt',
    });
    if (!doc) return null;
    const index = this.indexIncluded(doc.included);
    const tracks = (doc.included ?? [])
      .filter((r) => r.type === 'tracks')
      .map((t) => this.normalizeTrack(t, index));
    const best = this.pickBestTrack(tracks, params.title, params.artist);
    if (best) this.setCached(cacheKey, best, 60 * 60 * 1000);
    return best;
  }

  async getMotionArtwork(params: {
    kind: 'track' | 'artist' | 'release';
    title: string;
    artist?: string;
    countryCode?: string;
  }): Promise<TidalMotionResult> {
    const country = (params.countryCode || 'US').toUpperCase();
    const q = [params.title, params.artist ?? ''].filter(Boolean).join(' ').trim();
    if (!q) return { url: null, coverUrl: null, bpm: null, key: null, keyScale: null, tidalId: null };

    const cacheKey = `motion:${params.kind}:${country}:${this.norm(q)}`;
    const cached = this.getCached<TidalMotionResult>(cacheKey);
    if (cached) return cached;

    if (params.kind === 'artist') {
      const doc = await this.apiGet('/searchResults', {
        'filter[query]': params.title,
        countryCode: country,
        include: 'artists,artists.profileArt,albums,albums.coverArt,albums.artists',
      });
      const index = this.indexIncluded(doc?.included);
      const artists = (doc?.included ?? []).filter((r) => r.type === 'artists');
      const target = this.norm(params.title);
      const artistRes =
        artists.find((a) => this.norm(String(a.attributes?.name ?? '')) === target) ??
        artists[0];
      if (!artistRes) {
        return { url: null, coverUrl: null, bpm: null, key: null, keyScale: null, tidalId: null };
      }
      const arts = this.resolveRelated(artistRes, 'profileArt', index);
      let { coverUrl, videoUrl } = this.pickArtworkUrls(arts);
      if (!videoUrl) {
        const albums = (doc?.included ?? []).filter((r) => r.type === 'albums');
        for (const al of albums) {
          const alArtists = this.resolveRelated(al, 'artists', index)
            .map((a) => this.norm(String(a.attributes?.name ?? '')))
            .join(' ');
          if (target && alArtists && !alArtists.includes(target) && !target.includes(alArtists)) {
            continue;
          }
          const alArts = this.resolveRelated(al, 'coverArt', index);
          const picked = this.pickArtworkUrls(alArts);
          if (picked.videoUrl) {
            videoUrl = picked.videoUrl;
            coverUrl ??= picked.coverUrl;
            break;
          }
        }
      }
      const result: TidalMotionResult = {
        url: videoUrl,
        coverUrl,
        bpm: null,
        key: null,
        keyScale: null,
        tidalId: artistRes.id,
      };
      this.setCached(cacheKey, result, 60 * 60 * 1000);
      return result;
    }

    if (params.kind === 'release') {
      const doc = await this.apiGet('/searchResults', {
        'filter[query]': q,
        countryCode: country,
        include: 'albums,albums.coverArt,albums.artists',
      });
      if (doc) {
        const index = this.indexIncluded(doc.included);
        const albums = (doc.included ?? []).filter((r) => r.type === 'albums');
        const targetTitle = this.norm(params.title);
        const targetArtist = this.norm(params.artist ?? '');
        let bestAlbum: TidalResource | null = null;
        let bestScore = -1;
        for (const al of albums) {
          const alTitle = this.norm(String(al.attributes?.title ?? ''));
          const alArtists = this.resolveRelated(al, 'artists', index)
            .map((a) => this.norm(String(a.attributes?.name ?? '')))
            .join(' ');
          const arts = this.resolveRelated(al, 'coverArt', index);
          const { videoUrl } = this.pickArtworkUrls(arts);
          let score = 0;
          if (alTitle === targetTitle) score += 50;
          else if (alTitle.includes(targetTitle) || targetTitle.includes(alTitle)) score += 25;
          if (targetArtist && (alArtists.includes(targetArtist) || targetArtist.includes(alArtists))) {
            score += 40;
          }
          if (videoUrl) score += 10;
          if (score > bestScore) {
            bestScore = score;
            bestAlbum = al;
          }
        }
        if (bestAlbum) {
          const arts = this.resolveRelated(bestAlbum, 'coverArt', index);
          const { coverUrl, videoUrl } = this.pickArtworkUrls(arts);
          if (videoUrl) {
            const result: TidalMotionResult = {
              url: videoUrl,
              coverUrl,
              bpm: null,
              key: null,
              keyScale: null,
              tidalId: bestAlbum.id,
            };
            this.setCached(cacheKey, result, 60 * 60 * 1000);
            return result;
          }
        }
      }
    }

    const meta = await this.getTrackMetadata({
      title: params.title,
      artist: params.artist ?? '',
      countryCode: country,
    });
    const result: TidalMotionResult = {
      url: meta?.animatedCoverUrl ?? null,
      coverUrl: meta?.coverUrl ?? null,
      bpm: meta?.bpm ?? null,
      key: meta?.key ?? null,
      keyScale: meta?.keyScale ?? null,
      tidalId: meta?.id ?? null,
    };
    this.setCached(cacheKey, result, 60 * 60 * 1000);
    return result;
  }

  async getRecommendations(params: {
    title: string;
    artist: string;
    countryCode?: string;
    limit?: number;
  }): Promise<TidalTrackItem[]> {
    const country = (params.countryCode || 'US').toUpperCase();
    const limit = Math.min(25, Math.max(1, params.limit ?? 15));
    const cacheKey = `rec:${country}:${this.norm(params.title)}:${this.norm(params.artist)}`;
    const cached = this.getCached<TidalTrackItem[]>(cacheKey);
    if (cached) return cached.slice(0, limit);

    const seed = await this.getTrackMetadata({
      title: params.title,
      artist: params.artist,
      countryCode: country,
    });
    if (!seed) return [];

    const [similarDoc, radioDoc] = await Promise.all([
      this.apiGet(`/tracks/${encodeURIComponent(seed.id)}/relationships/similarTracks`, {
        countryCode: country,
        include: 'similarTracks,similarTracks.artists,similarTracks.albums,albums.coverArt',
      }),
      this.apiGet(`/tracks/${encodeURIComponent(seed.id)}/relationships/radio`, {
        countryCode: country,
        include: 'radio,radio.artists,radio.albums,albums.coverArt',
      }),
    ]);

    const seen = new Set<string>([seed.id]);
    const out: TidalTrackItem[] = [];
    for (const doc of [similarDoc, radioDoc]) {
      if (!doc) continue;
      const index = this.indexIncluded(doc.included);
      const tracks = (doc.included ?? []).filter((r) => r.type === 'tracks');
      for (const tr of tracks) {
        if (seen.has(tr.id)) continue;
        seen.add(tr.id);
        const norm = this.normalizeTrack(tr, index);
        if (norm.title && norm.artist) out.push(norm);
      }
    }

    if (out.length > 0) this.setCached(cacheKey, out, 30 * 60 * 1000);
    return out.slice(0, limit);
  }

  async search(params: {
    query: string;
    countryCode?: string;
  }): Promise<{
    songs: TidalTrackItem[];
    artists: Array<{ id: string; name: string; imageUrl: string | null }>;
    albums: Array<{ id: string; title: string; artist: string; coverUrl: string | null; year: string | null }>;
    playlists: Array<{ id: string; title: string; description: string; coverUrl: string | null }>;
  }> {
    const country = (params.countryCode || 'US').toUpperCase();
    const q = params.query.trim();
    if (!q) return { songs: [], artists: [], albums: [], playlists: [] };

    const cacheKey = `search:${country}:${this.norm(q)}`;
    const cached = this.getCached<{
      songs: TidalTrackItem[];
      artists: Array<{ id: string; name: string; imageUrl: string | null }>;
      albums: Array<{ id: string; title: string; artist: string; coverUrl: string | null; year: string | null }>;
      playlists: Array<{ id: string; title: string; description: string; coverUrl: string | null }>;
    }>(cacheKey);
    if (cached) return cached;

    const doc = await this.apiGet('/searchResults', {
      'filter[query]': q,
      countryCode: country,
      include:
        'tracks,artists,albums,playlists,tracks.artists,tracks.albums,albums.coverArt,albums.artists,artists.profileArt,playlists.coverArt',
    });
    if (!doc) return { songs: [], artists: [], albums: [], playlists: [] };

    const index = this.indexIncluded(doc.included);
    const included = doc.included ?? [];

    const songs = included
      .filter((r) => r.type === 'tracks')
      .map((t) => this.normalizeTrack(t, index))
      .filter((t) => t.title && t.artist)
      .slice(0, 15);

    const artists = included
      .filter((r) => r.type === 'artists')
      .map((a) => {
        const arts = this.resolveRelated(a, 'profileArt', index);
        const { coverUrl } = this.pickArtworkUrls(arts);
        return {
          id: a.id,
          name: String(a.attributes?.name ?? '').trim(),
          imageUrl: coverUrl,
        };
      })
      .filter((a) => a.name)
      .slice(0, 10);

    const albums = included
      .filter((r) => r.type === 'albums')
      .map((al) => {
        const arts = this.resolveRelated(al, 'coverArt', index);
        const { coverUrl } = this.pickArtworkUrls(arts);
        const albArtists = this.resolveRelated(al, 'artists', index)
          .map((a) => String(a.attributes?.name ?? '').trim())
          .filter(Boolean);
        const releaseDate = String(al.attributes?.releaseDate ?? '');
        return {
          id: al.id,
          title: String(al.attributes?.title ?? '').trim(),
          artist: albArtists.join(', '),
          coverUrl,
          year: releaseDate.length >= 4 ? releaseDate.slice(0, 4) : null,
        };
      })
      .filter((al) => al.title)
      .slice(0, 10);

    const playlists = included
      .filter((r) => r.type === 'playlists')
      .map((pl) => {
        const arts = this.resolveRelated(pl, 'coverArt', index);
        const { coverUrl } = this.pickArtworkUrls(arts);
        return {
          id: pl.id,
          title: String(pl.attributes?.name ?? '').trim(),
          description: String(pl.attributes?.description ?? '').trim(),
          coverUrl,
        };
      })
      .filter((pl) => pl.title)
      .slice(0, 10);

    const out = { songs, artists, albums, playlists };
    this.setCached(cacheKey, out, 10 * 60 * 1000);
    return out;
  }
}

export const tidalService = new TidalService();
