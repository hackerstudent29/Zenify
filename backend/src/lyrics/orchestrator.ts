// Compatibility facade: Room Together and all new lyrics paths use the native resolver.
import type { TrackMetadataQuery } from './types';
import { resolveNative } from './native-service';
import { videoIdFor } from './native-resolution';
export class LyricsOrchestrator {
    static async resolveLyrics(query: TrackMetadataQuery) { const { doc } = await resolveNative({ ...query, videoId: videoIdFor(query.trackId, query.providerId) }); return { doc, needsTierA: false }; }
}
