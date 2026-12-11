# Backend overlay (not deployed)

Base: hackerstudent29/zenify-codex, feature/room-together-v2. Review changes to the route and Prisma schema against the current branch before applying; preserve other changes made since extraction. Add migration directory. Run the repository's Prisma validation and client generation, migration on a disposable database, TypeScript typecheck/build, and permission/integration tests. Deploy only after review. Never apply the migration directly to production without validation and backup.

New endpoint prefix /api/v1/together/v2:
- GET /discover (public active rooms, friend-hosted filter, name/mode search)
- GET /preview/:code (sanitized join metadata)
- GET /social, GET /social/search, POST /social/:id/:action
- GET /parties, POST /parties, POST /parties/:id/:action

Four new tables back friendships, follows, scheduling, and RSVP. Account required for social/parties. Public room preview does not return queue/chat/private profile or password hash. Nearby is explicitly unavailable.

Known important risks: scheduled start can remain STARTING on ambiguous failure; invite-only enforcement for scheduled rooms and privacy edge cases need integration validation. Existing legacy endpoints were not security-audited. No backend credentials are included. Overlay is source only, not a complete backend archive.

## Voice and voting
Add the second migration, regenerate Prisma, and configure LIVEKIT_URL (wss://), LIVEKIT_API_KEY and LIVEKIT_API_SECRET in backend environment only. No secrets included. Voice grants are short-lived audio-only and require active membership. Existing connections still need server-side forced revocation on kick, role restriction and expiry before production. Votes are per queue occurrence; poll every four seconds, no automatic queue rearrangement. Backend typecheck and integration tests pending.
