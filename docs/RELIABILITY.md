# Verify playback and deploy Replay safely

## Android memory and screen-off playback

Use a release build on the target phone. Debug and profile builds have different memory overhead. With USB debugging enabled and one authorized Android device, play a long song, then run this command from the repository root.

```sh
python3 scripts/android_memory.py --samples 120 --interval 5 > playback.csv
```

Spend two minutes browsing artwork, two on the home screen, three with the screen locked, then unlock and return to Zenify. Include a track change. Repeat on the previous build using the same playlist, quality and connection. Check for audible gaps, stalled controls and position jumps. Test videos, calls, Bluetooth, queue transitions and crossfades separately. Never run the test while driving.

The script reads process ID, screen state, Android PSS, RSS and media session state. It exits nonzero if a sample reaches 100,000,000 bytes PSS, the process changes, or continuous playing state cannot be confirmed. Phone Manager may use a different metric. Sampling can miss spikes and short audio gaps. If a freeze recurs, preserve an Android bug report locally for analysis of memory pressure, ANRs and CPU usage. Bug reports may contain private information.

## Local development

Use Node 24 and run `npm ci` separately in frontend and backend. Generate Prisma Client before backend checks. Docker Compose binds the development services to localhost. Use a new development database. The Compose backend runs Prisma db push on startup and will refuse a schema change that requires accepting data loss. Never point it at production. Optional integration settings go in the root .env file.

## PostgreSQL rollout

1. Back up PostgreSQL and all existing copies of the Replay data directory. Stop writes on every old replica. Reconcile divergent copies of social.json and profiles.json before importing.
2. Apply backend/prisma/migrations/20261218000000_replay_documents/migration.sql once to the target database before starting the new backend. Generate the Prisma client with the matching schema.
3. Mount the authoritative JSON directory at REPLAY_DATA_DIR on the first instance. Start only that instance. A missing file initializes an empty document. Existing database keys always take precedence. Invalid JSON stops the import.
4. Check both ReplayDocument keys and compare profiles, gifts and invite counts with the backup. Verify old share links and username changes. Only then start additional instances and reopen writes.
5. For rollback, stop all writers and export both current JSONB documents back to the old store before reverting. Keep the table and backups until verified.

The database serializes updates per document. This protects concurrent replicas but each mutation still rewrites the document. Monitor document size and database latency as usage grows.
