# Twogether local service

Use Node 24 and an ordinary, non-root account. From this directory, run

```sh
npm ci --ignore-scripts
npm test
npm start
```

A new disposable PostgreSQL 17 cluster starts on a random loopback port. The HTTP endpoint binds only to 127.0.0.1 on port 47832. There is no connection string, external email, service key or remote fallback. Stop the foreground process with Control-C to discard all synthetic accounts, answers and sessions. Keep the server running while testing a relaunch. Set the same private 0700 directory in `TW_MAILBOX` for both terminals if you want a different mailbox.

Use two different synthetic addresses such as `may@example.test` and `sam@example.test`. Request an email code on the client, then read it in a second private terminal with `npm run inbox -- may@example.test`. The single-use code expires in ten minutes. The service serializes requests, verification and deletion for each mailbox. A new delivery replaces the earlier challenge. Deleting the local account invalidates any outstanding code and every session for that account. Changing devices uses the same email flow. A third address starts unrelated. This is a disposable development environment, never a public server. Do not use personal content.

For an interactive one-app walkthrough use `npm run demo` instead of `npm start`. This starts its own server and private mailbox. The [terminal companion](local/companion.mjs) signs in as a synthetic second account through the same HTTP routes and can only send for a question it has already displayed. It never reads tables. Keep this terminal private because it displays short-lived test codes. Piped output is refused. [Follow the steps in the main README](../README.md#try-a-reveal-with-one-app-open).

## Contract v1

The local gateway stands in for GoTrue and PostgREST. It implements the OTP, email verification and logout routes under `/auth/v1`. Verification returns an opaque bearer token. The gateway authenticates it and sets the transaction-local subject before switching to the PostgreSQL authenticated role. Only POST to `/rest/v1/rpc/together_v1` is accepted for data. Send a JSON object containing `op` and `arg`. Failures have an `error` code. No table or media route is exposed.

| Operation | Arguments | Result |
|---|---|---|
| state | none | me, optional pair and today |
| profile | name, optional IANA zone | state, future invitations use this zone |
| language | language set to en or es | reader-specific questions, independent of the other account |
| visit | pair, visit as ISO date or empty string, expected previous date or empty string | state with optional shared visit date, conflicting edits return visit_changed |
| invite, cancelInvite | expected active invitation ID or empty string | state, new code and expiry only at issue |
| join | code | paired state |
| reminder | pair, day, prompt, IANA zone, minute, quietFrom, quietUntil | one valid local delivery window for the caller’s unanswered question |
| answer | pair, day, prompt, text or base64 audio | state, exact repeat allowed |
| skip | pair, day, prompt, enabled | state, both votes required before either sends |
| history | pair, optional query, favourites, before | up to 20 mutual days and optional next cursor |
| history with sunday | pair, sunday set to this, previous or a past ISO date | week ending Sunday, only the caller’s words from their own favourite mutual days |
| favourite, react | pair, day, enabled or reaction | state, favourites private, reaction on the other note |
| audio | pair, day, speaker (mine or theirs) | base64 clip after reveal, no public link |
| export | confirm with own user ID | name, zone and own current-pair text, dates and voice indicators |
| unpair | pair, confirm with own user ID | both lose access to that relationship |
| delete | current pair if paired, confirm with own user ID | local removal including linked records and sessions |

An invitation lasts 24 hours. Replacement invalidates the old code. A pair retains the inviter's time zone and resets at its midnight. Shared days rotate through 72 stable prompts. A mutual skip leaves the day empty. The first answer cancels a pending vote. Only mutual days count towards streaks. No partner content is returned on an open day. History, search, favourites, reactions and clip access all require a current pair and a completed day. No realtime publication or push payload carries answers.

The SQL files under `supabase/migrations` target a new isolated schema. The first creates the storage model, the second the public RPC and private helpers. Tests exercise a clean install and a populated upgrade between those versions. `local/auth.sql` is a substitute for a fresh cluster only. None of these files import a historical installation. Hosted account erasure needs a separate authenticated worker to process deletion requests. The local service performs the final deletion itself. Clips here are bounded database bytes, not an integration test of hosted object storage.

## Reproducing the database measurements

Run `npm run measure`. It creates a fresh pair and 3,650 completed days with two synthetic notes per day. It measures the RPC under an authenticated role, upgrades the same database, and repeats the checks. Eight warm-ups and 60 samples per operation report median and 95th percentile elapsed milliseconds. The streak microbenchmark calls the helper directly as the fixture owner. Times cover the local PostgreSQL round trip. They exclude HTTP, device rendering and startup. CPU load, cache warmth and run order affect these results.

The third migration backfills contiguous completion runs, records each new run with its second reply, then reads only today or yesterday. The shared history query bounds the requested page before projecting both authors. Backdated imports require a fresh run calculation using the migration's grouping query before the service becomes available. Normal clients cannot supply historical answers. The upgrade test checks missed days, a mutual skip, sealed content, cursor pagination, filters and exact history equivalence.

## Weekly letters and private audio

Migration four adds a weekly projection to the same history operation. It runs after the usual authenticated relationship check and lock. A week begins Monday in the couple's time zone. Clients may draft the current week before Sunday or look back at an earlier one. Only days that both people answered and the current reader personally marked as a favourite are eligible. The ordered result has at most seven rows. It carries only the question, date, the author's text and a voice indicator. Weekly edits and sharing consent never go to this server.

The standalone [Storage rehearsal](../docs/transition.md#optional-storage-policy-rehearsal) is excluded from default migrations. The suite exercises the proposed policy with disposable Storage metadata fixtures. The app itself serves a bounded clip from the private database through the same authenticated reveal check on each playback.

Migration five keeps question IDs fixed across English and Spanish. English is the default when the account has no language field. Search matches the reader’s translated question and both original replies only after reveal. Voice stays unmodified. The next visit is a date in the couple calendar. Load the latest state before editing. Pass the previously observed date as `expected` and an empty string to clear the date. The server validates both memberships, the relationship key and the shared day under the same lock as answering. Unpairing makes the date inaccessible. Re-pairing starts without a plan.

## Rebuild the types

Run `npm run types` in this directory after adding a migration. [The catalog reader](local/catalog.mjs) starts a fresh local cluster and derives [database.types.ts](database.types.ts) from pg_catalog. The public type exposes the authenticated RPC. A separate server-only type maps private rows for schema review. The integration suite compares these declarations with a populated upgrade and fails on a different public RPC surface. No hosted project or Docker daemon is required.

Migration six issues a random revision unrelated to the redeemable invitation. An unpaired account with a live code receives `invitationId` on refresh. Only the issuing response contains `invite.code`. Clients clear stored cards when the ID changes or disappears and send `expected` for replacements and cancellations. A stale attempt returns `invite_changed`. The original no-argument operation is supported for older development clients. An incomplete active relationship returns no history. On resume the service closes that relationship and releases the remaining membership, retaining historical rows and allowing a new invitation.

Migration seven checks one personal reminder at a time. Clock fields are local minutes after midnight from 0 through 1439. Quiet hours include their start and exclude their end. Equal boundaries and times inside quiet hours are rejected. Only an open day can get a reminder. The earliest matching minute at least 30 seconds ahead must be before the shared reset. A skipped wall minute never moves into another hour. The delivery window closes at the next quiet minute, reset or one hour later, whichever comes first. This operation returns no text or voice. It creates no job and stores no device information.
