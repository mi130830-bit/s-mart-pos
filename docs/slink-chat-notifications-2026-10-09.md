# S-Link chat notifications — 2026-10-09

## Deployment and maintenance
Backend: /opt/pos_backend on LXC 101. Relay: Firebase project fir-link-a8266, asia-southeast1, function slinkChatPush (separate chat codebase in C:/s_link/functions_chat). Existing functions were not deployed or changed. The relay uses Google's managed runtime identity and Firebase Admin SDK to send HTTP v1 messages; no service-account private key is installed on the POS server.

Configuration names (values are secret): CHAT_PUSH_RELAY_URL and CHAT_PUSH_RELAY_SECRET in the backend environment, and SLINK_CHAT_RELAY_SECRET in Google Secret Manager. HMAC signs the timestamp and exact raw JSON; timestamps outside five minutes are rejected. Keep these values synchronized if deliberately rotating. Do not embed the secret in the mobile app or Git.

Deploy relay with firebase deploy --only functions:chat --project fir-link-a8266. Use functions_chat/package-lock.json for reproducible dependencies. Inspect safe chat_push count logs for relay failures; backend logs show accepted recipient counts or status codes without device tokens/message contents. Permanent unregistered tokens are removed by exact-match updates. Transient errors never erase token registrations. Delivery is best effort; database chat history remains the source of truth. No durable retry queue was added.

## Validation and limits
Backend tests: 15 passed (8 chat/token/background and 7 existing member regression). Relay tests: 5 passed. Flutter chat deduplication/navigation tests: 5 passed. Backend and affected Flutter file analysis passed. Production public health passed, anonymous chat API returned 401. Dry-run on five active registered tokens: four accepted, one UNREGISTERED. No real notification was sent and no staff message was created by these tests; handset receipt, locked-screen sound and navigation are not yet physically verified.

The mobile source handles restored sessions/resume registration, token refresh/logout, separate chat channels, one foreground notification across SSE/FCM, notification navigation and account cache isolation. User authorized AAB 5.1.6 (145) and Play upload. Release preparation is in C:/s_link/releases/5.1.6_145. Browser automation is unavailable, so upload remains pending. Live minimum-version settings remain unchanged until availability to every employee is verified. Background notifications use the default chat sound; foreground local alerts use the user's selected chat sound. Existing one-token-per-account storage remains unchanged; this is not simultaneous multi-device account support.

## Save points and rollback
Local directory: C:/pos_desktop/backup_archive/2026-10-09
- pos_chat_before.bak.zip and slink_chat_before.bak.zip: Git source checkpoints before edits.
- chat_server.bak.tar.gz: original deployed source/config/binary. SHA-256 8001039a904ec6cf900440a007c8d8549ce1db984dc7cccc11fbc1e0a99625d4.
- chat_user_table.bak.sql: consistent user table backup, SHA-256 196eb14979fb93762982fb5fc9e63bf840e1937c97beceb1379d8012b4b123eb.
- chat_revision1.bak.tar.gz: intermediate deployment save point before separating push connection lifetime.
Server archives: /opt/pos_backups/20261009_chat_push on LXC 101 and /root/pos_backups/20261009_chat_push on LXC 100. Backups contain confidential configuration; retain restricted access.

Deployed final binary SHA-256: 42d310e8262174cb81657c369d9614814651145c6214f65e67f11c19e27b11e1. For rollback stop smartpos-backend before restoring selected source/config and binary, then start and check /health. Do not restore old customer/user database rows over newer store transactions. The new relay can remain idle without disrupting existing functions. Removing relay configuration disables only chat push; saved chat/SSE remains available.

## Required update activated: 5.1.7 (146)
On 2026-10-09 at 16:49 Asia/Bangkok, the user confirmed Play publication and employee download availability, then corrected the target to build 146. Verified the local AAB manifest and activated global/all-role minimum 146, latest 5.1.7, keeping force_update_all false for old-client compatibility. Used a field mask and updateTime precondition; read-back verified intended fields and preserved unrelated fields. Backup: backup_archive/2026-10-09/mobile_app_pre146.bak.json. Receipt: C:/s_link/releases/5.1.7_146/activation.json. No handset enforcement test performed; clients recheck on home entry.
