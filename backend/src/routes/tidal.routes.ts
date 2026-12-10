import { FastifyInstance } from 'fastify';
import { tidalService } from '../services/tidal.service';

export async function tidalRoutes(server: FastifyInstance) {
  server.get('/metadata', async (request, reply) => {
    const q = request.query as {
      title?: string;
      artist?: string;
      album?: string;
      countryCode?: string;
    };
    const title = (q.title ?? '').trim();
    const artist = (q.artist ?? '').trim();
    if (!title) {
      return reply.code(400).send({ error: 'title is required' });
    }
    const item = await tidalService.getTrackMetadata({
      title,
      artist,
      album: q.album?.trim(),
      countryCode: q.countryCode,
    });
    return { item };
  });

  server.get('/motion', async (request, reply) => {
    const q = request.query as {
      kind?: string;
      title?: string;
      artist?: string;
      countryCode?: string;
    };
    const title = (q.title ?? '').trim();
    if (!title) {
      return reply.code(400).send({ error: 'title is required' });
    }
    const kind = q.kind === 'artist' ? 'artist' : q.kind === 'release' ? 'release' : 'track';
    return tidalService.getMotionArtwork({
      kind,
      title,
      artist: q.artist?.trim(),
      countryCode: q.countryCode,
    });
  });

  server.get('/recommendations', async (request, reply) => {
    const q = request.query as {
      title?: string;
      artist?: string;
      countryCode?: string;
      limit?: string;
    };
    const title = (q.title ?? '').trim();
    const artist = (q.artist ?? '').trim();
    if (!title) {
      return reply.code(400).send({ error: 'title is required' });
    }
    const limit = q.limit ? Number(q.limit) : 15;
    const tracks = await tidalService.getRecommendations({
      title,
      artist,
      countryCode: q.countryCode,
      limit: Number.isFinite(limit) ? limit : 15,
    });
    return { tracks };
  });

  server.get('/search', async (request, reply) => {
    const q = request.query as { q?: string; countryCode?: string };
    const query = (q.q ?? '').trim();
    if (!query) {
      return reply.code(400).send({ error: 'q is required' });
    }
    return tidalService.search({
      query,
      countryCode: q.countryCode,
    });
  });
}
