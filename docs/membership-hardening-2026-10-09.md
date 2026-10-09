# Membership fixes — 2026-10-09

## Scope and status
Local source changes for phone/LINE membership, shop and legacy LIFF, rewards, order point usage and transaction isolation. No production files or database rows were changed. No application build or deployment was performed.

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

## Rollout requirements (not executed)
1. Back up deployed /opt/pos_backend source, active binary/config and a consistent database snapshot before any server change; retain a rollback reference. Local source archive alone is insufficient.
2. Validate migration 20261009_012_member_sessions_point_usage against an isolated copy of the database. It adds member_registration_request, member_session, member_pin_attempt and order_point_usage. Verify transaction/locking behavior with concurrent signup, wrong PIN, redemption and checkout requests on MySQL 8.
3. Coordinate backend, static web assets and POS rollout. Older POS binaries do not record point-usage lots. The POS helper can create order_point_usage before its transaction; confirm the application's schema permissions or pre-create via migration.
4. After deployment is explicitly requested, compile backend on Linux according to AGENTS.md, stop service before replacing executable, and verify service/health before acceptance testing. Never start the local server against live settings just to test migrations.
5. Acceptance: phone signup/login, expired session/logout, verified LINE pairing/cancel/conflicts, PIN recovery and lockout, member/guest pricing, address errors, checkout retries, point/coupon retries, history, bill void/unvoid and member transfer. Use designated test accounts and avoid modifying real customer balances.

## Data compatibility and rollback
Existing bills without original point-usage records cannot be reconstructed safely. No historical balances or PINs were bulk modified. Default PIN users must set a new PIN; explain the recovery path before rollout. Existing non-default PINs upgrade on login. Rolling back authentication code after hashes have been written will not restore plaintext PIN login; plan forward recovery or a coordinated database restore, not a blind binary-only rollback. Do not restore an old database over new store transactions.
