# Membership fixes — 2026-10-09

## Scope and status
Backend and static web assets deployed to LXC 101 on 2026-10-09 at 14:30:08 Asia/Bangkok after explicit user authorization. Additive production migration completed. POS Desktop was not rebuilt or installed; its client-side points fixes remain source-only. No live customer transactions were created for testing.

Source backup: backup_archive/2026-10-09/membership_full_checkpoint.bak.zip (Git HEAD archive, 13,079,844 bytes). This is not a production database backup.

## Behavior changes
- Phone login/signup returns an opaque seven-day session, used by all member APIs including checkout. Only its SHA-256 digest is stored on the server. PIN changes revoke existing sessions.
- Newly set PINs use bcrypt. Non-default plaintext legacy PINs upgrade after successful verification. Empty/default phone-tail PINs require verified LINE setup or staff recovery. Five failed attempts share a ten-minute lockout across login and PIN change.
- Exact normalized phone matching replaces fuzzy matching; ambiguous accounts are rejected. Registration and reward retries reuse UUID idempotency keys.
- LINE ownership changes are checked against both canonical and legacy ownership. Phone sessions cannot impersonate a LINE identity or consume a pairing token.
- Cached browser profiles cannot authenticate. Pairing previews masked account details and requires confirmation. Failed saves remain failures. Order history reads orders. Guest/locked catalog responses redact monetary fields.
- API requests receive isolated lazy database connections, closed on completion.
- POS/mobile point spending records original ledger lots. Void refunds recorded lots once without extending expiry; unvoid cannot reuse unavailable/expired points. Customer corrections move actual unused awards instead of changing only cached totals.

## Validation
- Backend targeted unit/regression tests: 56 passed.
- JavaScript VM/browser-logic tests: 16 passed (shop and legacy LIFF).
- Flutter fake-database points/transfer tests: 7 passed.
- Backend static analysis, Flutter analysis of seven affected files, and changed JavaScript syntax checks passed without issues.
- These are isolated tests using mocks/fakes, not real browser device, MySQL integration, live LINE or production acceptance tests.

## Rollout procedure and remaining acceptance
1. Back up deployed /opt/pos_backend source, active binary/config and a consistent database snapshot before any server change; retain a rollback reference. Local source archive alone is insufficient.
2. Validate migration 20261009_012_member_sessions_point_usage against an isolated copy of the database. It adds member_registration_request, member_session, member_pin_attempt and order_point_usage. Verify transaction/locking behavior with concurrent signup, wrong PIN, redemption and checkout requests on MySQL 8.
3. Coordinate backend, static web assets and POS rollout. Older POS binaries do not record point-usage lots. The POS helper can create order_point_usage before its transaction; confirm the application's schema permissions or pre-create via migration.
4. After deployment is explicitly requested, compile backend on Linux according to AGENTS.md, stop service before replacing executable, and verify service/health before acceptance testing. Never start the local server against live settings just to test migrations.
5. Acceptance: phone signup/login, expired session/logout, verified LINE pairing/cancel/conflicts, PIN recovery and lockout, member/guest pricing, address errors, checkout retries, point/coupon retries, history, bill void/unvoid and member transfer. Use designated test accounts and avoid modifying real customer balances.

## Data compatibility and rollback
Existing bills without original point-usage records cannot be reconstructed safely. No historical balances or PINs were bulk modified. Default PIN users must set a new PIN; explain the recovery path before rollout. Existing non-default PINs upgrade on login. Rolling back authentication code after hashes have been written will not restore plaintext PIN login; plan forward recovery or a coordinated database restore, not a blind binary-only rollback. Do not restore an old database over new store transactions.

## Deployment evidence (2026-10-09)
- Production source/config/binary archive: /opt/pos_backups/20261009_membership_3f5acba/backend_before.tar.gz on LXC 101. SHA-256: 789e8dcb5b27c3a3cf1d4b8e4eaadb13572487f4a54f0bb12eb420c116e73521.
- Consistent database dump: /root/pos_backups/20261009_membership_3f5acba/sorborikan_before.sql.gz on LXC 100. SHA-256: 1147d36a44ce8d58217fc21f137c7161580f5334378878f22f1690118b677cb2. All 95 source tables were InnoDB.
- Local verified copies: backup_archive/2026-10-09/membership_server_3f5acba.bak.tar.gz and membership_database_3f5acba.bak.sql.gz. Rotation archived these without pruning any files.
- Compiled from a copy of production source overlaid with membership commit 3f5acba plus checkout deadlock retry. Preserved production configuration and unrelated source; checked target files had not changed since backup.
- Deployed binary SHA-256: 4fad16b26f3b3274520b71624b730a2cb7b487c7595a6772a6019cf864eecd17. Service active/running; startup applied migration 20261009_012_member_sessions_point_usage.
- Isolated MySQL clone: verified idempotent migration, concurrent signup replay (one customer), PIN hashing, normalized login, shared five-attempt lockout, session replacement/revocation and concurrent redemption (one debit). Concurrent checkout exposed InnoDB deadlock 1213; bounded transaction retry now succeeds with one order and recognized replay. Clone and restricted account removed after tests; credentials removed from staging files.
- Linux entrypoint and changed service analysis passed; Linux AOT compiled successfully. Whole remote lib analysis also encounters a pre-existing unused lib/controllers/api_router.dart with invalid relative imports; this file is not imported by the deployed entrypoint and was left unchanged.
- Production read-only checks passed via LAN and public domain from Windows: /health, /shop/, /public/liff/, guest catalog redaction, unauthenticated member 401, and byte-equivalent member/cart/legacy LIFF JS assets. Python requests from the server received a public 403; independent Windows curl through the public domain passed.
- Remaining acceptance: actual LINE account/device flow and POS Desktop release rollout. Historical point-usage caveat above still applies.
