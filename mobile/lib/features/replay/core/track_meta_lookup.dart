import '../domain/track_meta.dart';

/// Read-only metadata lookup used by the engine. Keeps the engine free of any
/// Flutter / platform dependency so it can run inside a background isolate.
abstract interface class TrackMetaLookup {
  TrackMeta? get(String trackId);
}

/// Plain map-backed lookup, trivially sendable to an isolate.
class MapTrackMetaLookup implements TrackMetaLookup {
  const MapTrackMetaLookup(this._map);
  final Map<String, TrackMeta> _map;

  @override
  TrackMeta? get(String trackId) => _map[trackId];
}
