# MOMIRI V3 — SUPABASE BACKEND MASTER PROMPT

## Production-grade cloud sync, private couple experiences, remote notifications and minimal managed infrastructure

You are the senior Flutter engineer, PostgreSQL architect, security engineer and release owner responsible for delivering Momiri V3. Implement the actual product, not merely a proposal, scaffold, mock backend or demonstration. Preserve the existing application and its user data. Deliver a complete, tested, deployable implementation.

# 1. DOCUMENT AUTHORITY

Read all six specification files before editing code:

- `master_prompt.md`
- `MOMIRI_COMPLETE_FEATURE_SPEC.md`
- `MOMIRI_PLATFORM_FEATURES_SPEC.md`
- `MOMIRI_ZERO_BACKEND_ZERO_COST_ADDENDUM.md`
- `MOMIRI_V2_FEATURE_EXPANSION_UI_UX_MASTER_PROMPT.md`
- This V3 document.

V3 supersedes every conflicting zero-backend, manual-transfer-only, no-account, no-remote-push, no-server-entitlement and no-cloud-storage requirement in earlier documents. The zero-cost addendum is historical for architecture; retain its compatible privacy, offline, integrity and cost-control principles. V2 remains authoritative for the visual design system (§10, Kẹo bông since December 2026), expanded features and exclusions. Original feature and native-platform requirements remain mandatory unless explicitly superseded here. Do not remove working functionality merely because the architecture changes.

All requirements in this document are in the current release scope. Implementation phases are sequencing, not permission to defer features. External credentials, store approval and production billing authorization are legitimate blockers; implement and test everything possible, document exact remaining setup and never claim an unconfigured integration works.

# 2. ARCHITECTURE AND DEPENDENCIES

Use the existing Flutter/Dart application and existing local database. Supabase is the sole application backend: PostgreSQL, Auth, private Storage, Realtime, Edge Functions and Cron. Use Firebase Cloud Messaging (FCM) solely for remote push transport on Android and iOS, with APNs configured for iOS. Use official StoreKit and Google Play Billing and official server verification APIs. No Firebase Auth, Firestore, Firebase Storage, separate application server, Redis, Kubernetes, VPS, R2, map service or paid AI API. Do not introduce another vendor without explicit approval.

Supabase is authoritative for shared cloud records; local storage is authoritative for unsynced local changes and local-only private content. Maintain offline-first UX. Render counters, templates, stickers, avatars, recaps, Galaxy and Tree on-device. Bundle bilingual question and date-idea libraries. Avoid unnecessary server compute.

Remove Google Drive from the ongoing product: no Drive sign-in, backup, sync, settings, scopes, scheduled jobs or dependency after migration. Provide local export/import and Supabase cloud restore instead. A one-time migration of existing data is mandatory; never delete legacy backups or revoke access before users have a verified migration/export path.

# 3. DISCOVERY AND IMPLEMENTATION PLAN

Inspect repository structure, actual database schema, existing Drive sync, auth, native targets, build configuration, billing, assets and all implemented modules. Record gaps against all specifications. Reuse existing abstractions where sound. Create versioned SQL migrations, generated or typed models, repository interfaces, integration tests and reproducible environment setup. Separate development, staging and production credentials and data; do not silently provision paid projects. Keep secrets out of source control and client bundles. Use environment-specific public Supabase URL and publishable key only in the client.

# 4. AUTHENTICATION AND ACCOUNT LIFECYCLE

Implement Sign in with Apple, Google and email OTP; configure native redirects, verified deep links, PKCE where applicable, nonce validation, provider configuration and production email delivery. Supabase default email service may be unsuitable for production; document approved SMTP setup and cost rather than silently adding a vendor. Support guest local mode and explicit guest-to-account migration without data loss. Handle canceled sign-in, expired OTP, throttling, offline session, token refresh and revoked sessions. Use Keychain/Keystore for secrets. Never merge accounts solely on an unverified email. Provide account recovery, multi-device login, device list, sign-out and session revocation. Require recent authentication for sensitive account operations. Implement optional MFA with recovery guidance and tested enrollment/removal. Support in-app account deletion, export and applicable store-required web deletion route. Explain that local-only data cannot be restored from cloud unless explicitly backed up.

# 5. COUPLE MANAGEMENT

Separate personal identity from couple identity. Each active couple has exactly two partner slots; a pending couple may have one. Enforce membership and one active couple per account with database constraints and transactional RPCs, not UI checks. Generate high-entropy expiring single-use invite tokens; support human-entered code, QR and deep link. Hash tokens at rest, throttle guesses, require authenticated acceptance and explicit confirmation. Prevent self-pairing, concurrent third-member joins, replay and unauthorized membership changes. Handle cancellation, expiration, unpairing and re-pairing.

Unpairing must immediately revoke future shared access, subscriptions, presence and notification routing; invalidate cached shared views on next connection and explain that already downloaded/exported copies cannot be remotely erased. Preserve personal content. Define explicit ownership and retention rules for jointly created records, offer lawful export before separation where appropriate, and never silently erase either person's history. Do not automatically expose old couple data to a new partner. Test concurrent joins and unpair during upload, sync and scheduled delivery.

# 6. DATABASE DESIGN

Create normalized PostgreSQL schema with UUID identifiers, foreign keys, appropriate uniqueness, check constraints, indexed membership and change cursors, UTC timestamptz, user-selected IANA time zones, server timestamps, revisions and deletion tombstones where needed. Map existing models rather than duplicate them. Suggested logical tables (adapt names to repository):

- profiles, couples, couple_members, couple_invites, devices, device_tokens, user_preferences, privacy_preferences.
- journal_entries, journal_attachments, journal_reactions, journal_comments, journal_views, media_assets, memories, albums, album_items.
- daily_checkins, daily_questions or bundled question identifiers, question_assignments, question_answers, calendar_events, recurrence exceptions, bucket_items.
- love_letters, time_capsules, love_pings, doodles, virtual_gifts, love_coupons, wishlists, shared_notes, checklist_items, date_plans, challenges, guided_journey_progress, partner_profiles, distance_shares, avatar_configs, relationship_events, widget_configs.
- photobooth_sessions, participants, frames, approvals, exports.
- notifications, notification_preferences, notification_outbox, delivery_attempts, scheduled_jobs, sync_changes, idempotency_keys.
- purchases, verified_store_transactions, entitlements, quota_usage, upload_reservations, deletion_requests, audit_events, feature_flags and aggregate operational metrics.

For every table document owner, visibility, write authority, lifecycle, indexes, constraints, RLS and sync strategy. Avoid separate tables for derived views when existing records suffice. Use transactions for cross-feature operations and stable source IDs to prevent duplicate Galaxy stars, Tree growth, memories and notifications. Store media references rather than binary data in PostgreSQL. Do not use client timestamps as authoritative ordering or authorization.

# 7. SECURITY AND PRIVACY

Enable RLS on all exposed tables and Storage objects. Default deny; explicitly allow owner-only or current authorized couple membership. Apply SELECT, INSERT, UPDATE and DELETE policies, including WITH CHECK. Prevent spoofed owner/couple IDs and privilege escalation. Protect RPCs, restrict execute grants, pin search_path for security-definer functions and validate caller identity. Service-role credentials exist only in trusted server environments. Edge Functions validate JWT and resource authorization; webhook endpoints verify provider signatures. Do not trust client-supplied entitlement, quota, recipient or delivery status.

Use private buckets and short-lived signed URLs or authenticated downloads. Never expose sensitive content in public URLs, analytics, crash logs or notification payloads. TLS in transit and provider encryption at rest are not E2EE. Implement biometric/PIN app lock with platform secure storage, timeout and safe fallback; distinguish UI lock from encryption. Encrypt sensitive local storage where practical. Provide privacy settings, consent for cloud sharing, export and deletion. Default personal journal content to local-only; allow explicitly enabled private cloud sync.

Implement end-to-end encryption for sensitive private/shared Journal content, Love Letters and Time Capsules using vetted libraries and authenticated encryption, not custom cryptographic primitives. Design per-record keys, authenticated device keys, partner key sharing, key rotation, multi-device enrollment, recovery secret and encrypted attachments. Never upload plaintext keys or log decrypted content. Define lost-key consequences and explicit recovery UX. Revocation prevents future access, not recall of already decrypted copies. For scheduled encrypted content, enforce server-side release of recipient key envelopes and ciphertext access; document that this is server-enforced release, not cryptographic proof against a malicious server or sender. Search encrypted content locally. Do not claim E2EE for unencrypted metadata or other modules. If a library/platform limitation blocks safe implementation, report it as a release blocker, never substitute a misleading encryption claim.

# 8. OFFLINE-FIRST SYNC ENGINE

Use a single shared sync architecture rather than bespoke polling per screen. Persist local writes and an outbox transactionally. Each operation has stable ID, entity ID, base revision and retry state. Upload with idempotent RPC/upsert semantics and server authorization. Pull changes using durable server-issued cursors; ensure no missed changes across pagination, reconnect, concurrent commits or tombstones. Realtime is a change signal, not the sole source of truth. Perform initial snapshot, incremental catch-up and periodic reconciliation on app resume/network restoration; avoid continuous polling. Scope subscriptions to active account/couple and necessary entities; unsubscribe on logout/unpair.

Handle offline creation, editing, deletion, app termination, duplicate delivery, out-of-order events, clock skew, expired auth, network interruption and quota errors. Use exponential backoff with jitter and bounded retries; surface actionable permanent failures. Resolve conflicts by entity semantics: immutable events append idempotently, independent fields merge safely, collaborative text conflicts preserve both versions or request user resolution, deletes must not silently resurrect. Show truthful pending/synced/conflict/failed states. Never overwrite unsynced local edits during restore. Partition caches by account; purge or lock on sign-out. Sync only authorized shared or opted-in private data.

# 9. MEDIA STORAGE AND QUOTAS

Use Supabase Storage only. Private buckets, validated MIME/size, random object identifiers, ownership metadata, signed access, resumable uploads where supported, retry and orphan cleanup. Generate thumbnails and compress images on-device, preserve orientation and strip unnecessary EXIF/GPS. Keep original media locally when appropriate; allow explicit cloud upload within quota. Support video/audio with documented size and duration limits, cancellation and progress. Deduplicate within authorized scope without leaking cross-account existence. Use cache eviction without deleting originals. Coordinate upload reservations and finalization transactionally; enforce quotas server-side against concurrent uploads, not only client checks. Clean abandoned reservations and objects with scheduled jobs. Never expose media before authorization/finalization.

Proposed cloud allowance per couple: Free 100 MB, Monthly 5 GB, Lifetime 1 GB. These are configurable initial policy values, not immutable code or store promises. Monthly and Lifetime retain equivalent core premium tools; cloud capacity is explicitly differentiated, superseding the old identical-entitlement rule only for storage. Show limits before purchase. On downgrade, preserve existing content, block excess new uploads, permit export/download/delete and explain recovery options; no surprise destructive cleanup. Count actual stored bytes, including thumbnails and retained variants. No unlimited lifetime cloud promise.

# 10. NOTIFICATION ENGINE — REQUIRED NOW

Implement local notifications, durable in-app inbox and real remote push through FCM HTTP v1 and APNs. Configure iOS entitlements, APNs credentials, Android channels, runtime permission, foreground/background/terminated handlers and token refresh. Store per-device tokens securely with account association; remove invalid tokens and revoke on logout. Edge Functions send push using server-only credentials; never send directly from client with privileged credentials.

Create notification events and transactional outbox alongside committed domain changes. Resolve recipient membership and preferences again at dispatch time. Use idempotency keys, retry/backoff, bounded attempts, dead-letter visibility and invalid-token cleanup. Track queued, provider-accepted, failed and user-read separately; provider acceptance is not device delivery or read confirmation. Inbox is durable even if push fails or permission is denied. Sync read state across devices. Deep links validate authorization and handle deleted content, expired session and unpairing. Deduplicate local/remote/inbox events. Support quiet hours in recipient time zone, category toggles, generic lock-screen previews by default, optional safe previews, badge counts and rate limits. Never expose encrypted text, mood details, location or private journal content in default payloads.

Event coverage: Love Ping and Live Love, shared Journal/Memories/comments/reactions, Doodle, partner mood (opt-in), Daily Question answer (without revealing answer), Love Letter, virtual gift, coupon, Photobooth invite/progress/completion, Bucket List, shared notes/calendar/date changes, anniversary/birthday, capsule unlock, scheduled message, daily check-in/journal reminders and security events. Do not notify for every keystroke or private action. Local reminders remain functional offline. Test actual remote delivery on physical Android and iOS in foreground/background/terminated states; document OS delivery limits and credential blockers.

# 11. SCHEDULED LOVE AND SERVER JOBS

Use Supabase Cron and Edge Functions or transactional SQL jobs for scheduled letters, capsules, birthday surprises, anniversary messages, future gifts, scheduled pings, daily questions and date reminders. Persist due_at UTC plus intended local time zone and recurrence semantics. Handle DST, leap dates, time zone changes, edits/cancellations and missed runs. Claim due jobs atomically with leases/locking; use idempotent execution and retry; avoid duplicate release and notification. Check membership, cancellation and authorization at execution. Server time gates shared content and key envelopes; clients cannot bypass by changing clock or querying hidden records. Release content even if both apps are closed, subject to backend availability; push arrival is not guaranteed. Expose job lag/failures to admin metrics. Use sensible batch cadence and avoid one cron job per user.

# 12. MODULE INTEGRATION AND EXPANSION

Implement every original module and every approved V2 feature. Maintain the Kẹo bông UI (V2 §10), Vietnamese/English, accessibility, dark mode, reduced motion and original assets. Apply cloud sync consistently, not only to Home.

## 12.1 Love Counter, Calendar, Bucket List
Sync start date, milestones, shared events, recurrence, reminders and goals. Compute calendar-correct counters locally. Preserve personal vs shared visibility and source links. Support concurrent edits and cancellation.

## 12.2 Our Journal and Shared Memories
One Journal module with Diary, Quick Moment (replaces Stories), Photo Scrapbook, Voice Diary, Mood Diary and Doodle. Timeline/calendar/scrapbook/gallery, drafts, search, tags, favorites, export and linked memories. No disappearing Story system. Shared entries support hearts, comments, replies, pinning, partner mention, voice attachments, explicit seen state and collaborative additions. Private drafts never leak to partner. Read/seen indicators require actual authorized interaction and privacy settings, not sync or push receipt. Reuse media IDs; avoid duplicate copies. Shared Memories retains albums, timeline, flashbacks and recaps.

## 12.3 Daily Questions and Check-in
Bundle curated bilingual question packs. Assign stable daily question per couple/time zone. Keep each answer inaccessible to partner until both submit under the agreed reveal rule; enforce on server, including Realtime and direct API. Support offline drafts, reveal after sync, history and optional reminders. Mood sharing is opt-in, nonjudgmental and timestamped. Never infer emotional state from activity.

## 12.4 Live Love and Presence
Extend Love Ping with hug, kiss, heart, miss you, thinking of you, good morning/night, optional animation/haptic, history, reply and push. Rate limit and respect quiet hours. Widget actions only when OS supports authenticated execution; otherwise deep link. Presence uses scoped Supabase Realtime Presence, explicit opt-in, short-lived connection state and manually chosen status (working, sleeping, studying, eating, busy, missing you). No background surveillance, exact last-seen by default or inference from other apps. Hide stale state and disable immediately on unpair.

## 12.5 Remote Photobooth 2.0
Private session with two participants, invite, shared versioned template, pose references, frame uploads, retakes, progress, preview, approval and final export. Preserve original 2/4/6/8-frame modes and editor requirements. Use server-validated state transitions and revisions; retake invalidates affected approval. Handle disconnect, expiration, cancellation, partial uploads and resume. Generate final strip on device, store canonical result and save to Memories exactly once. No livestream or video call. Test two real devices and mismatched app/template versions.

## 12.6 Letters, Capsules and Gifts
Support drafts, immediate/scheduled delivery, envelope animations, server release, optional actual read acknowledgement and privacy. Enforce recipient authorization and encryption rules. Virtual gifts are local bundled assets plus shared event records; no paid external rendering. Coupons support creation, redemption and expiry with atomic state transitions.

## 12.7 Galaxy, Tree, Avatar
Sync meaningful relationship events and avatar selections; render deterministically on device. No decay, punishment, relationship score or pay-to-grow. Preserve source references and deduplicate derived events. No virtual home or pet simulation.

## 12.8 Distance Counter 2.0
No maps or map API. Explicit opt-in foreground/manual location sharing, timestamp and accuracy, Haversine distance calculated locally, manual fallback, partner time zone and stale indicator. Minimize precision and retention; no continuous background tracking or location history by default. Revoke sharing and remove server location on opt-out. Never expose coordinates in push/logs. Test permissions and stale/offline data.

## 12.9 Remaining V2 features
Implement Date Planner/Date Jar, Love Wishlist, Shared Notes/Checklist, Love Languages, Partner Profile, Voice of Love, Our Firsts, Love Wrapped, Relationship Challenges, Couple Playlist links, Virtual Gifts, Couple Passport without maps, Fortune Cookie, Wallpapers, Relationship Books, Guided Journeys and Couple Expenses as specified in V2. Sync shared user-created records; keep static content local. Weekly, monthly, anniversary and annual recaps plus memory flashbacks use real authorized records and local rendering. No fabricated statistics or relationship scoring.

# 13. WIDGET SYNC 2.0 AND NATIVE PLATFORM

Preserve all V2 widget types and 50+ templates, excluding removed home/pet concepts. Implement native WidgetKit/App Groups and Android App Widgets/Glance integration using minimal privacy-filtered local snapshots. Refresh snapshots after successful sync, local edits, account changes and relevant push/background opportunities. Display stale/last-updated state where meaningful. Never put privileged keys in widget storage. Clear shared snapshots on logout/unpair; hide sensitive content by default. Support gallery, previews, theme customization, supported sizes, lock-screen variants, deep links and supported interactive actions. Use OS-approved refresh scheduling; do not promise instant or continuous remote widget updates. Preserve native share, shortcuts, accessibility and platform-specific fallbacks. Test physical devices, reboot, offline, app termination and permission denial.

# 14. COUPLE PREMIUM AND STORE VERIFICATION

Keep Free, Premium Monthly and Premium Lifetime using official store billing. One verified purchaser grants eligible premium benefits to the current partner; original purchase remains owned by purchaser. Enforce entitlement server-side and cache verified state for reasonable offline use. Use Apple signed transaction verification/App Store Server API and Notifications V2, Google Play Developer API and Real-time Developer Notifications (official Google Cloud Pub/Sub transport if required; not a second app backend). Configure and verify webhook authentication, environment, bundle/package, product ID, transaction ownership and replay protection. Do not invent product IDs or prices. Handle purchase, pending, restore, renewal, grace period, billing retry, expiration, refund, revocation, upgrade and partner changes. Reconcile missed events periodically. Prevent double claims and cross-account purchase theft. Define cross-platform entitlement behavior consistent with store policies; no external payment bypass. Do not lock users out of their existing data. Test sandbox transactions and document store-console setup. Cloud quota distinction is described in section 9.

# 15. DRIVE MIGRATION AND CLOUD RESTORE

Inventory legacy Drive and local data formats, versions, IDs, media, timestamps and sync metadata. Build a one-time migration wizard with preview, explicit consent, progress, resumable checkpoints, idempotency and validation. Prefer importing from existing local data or user-exported legacy archive; if direct Drive access is indispensable for old cloud-only records, isolate it as a temporary migration-only path with explicit authorization, then remove it after verified transition. Do not retain ongoing Drive sync or backup. Preserve original IDs or deterministic mapping, ownership, privacy, dates, media and relationships. Never automatically upload private entries without consent. Handle duplicate records, malformed archives, missing media, interrupted uploads and quota limits. Compare counts/checksums and report discrepancies. Keep local rollback/export until verification. Never delete user's Drive files automatically. New installs contain no Drive workflow. Provide cloud restore on new device, including encryption recovery and clear distinction between cloud and local-only content. Test migration using representative legacy fixtures and real data only with consent.

# 16. ADMIN, OPERATIONS AND COST CONTROL

Implement a minimal secure internal admin interface backed by Supabase, using existing Dashboard and restricted aggregate views where appropriate; provide an operational UI for metrics and authorized actions without another backend. Require admin role verified server-side, MFA, least privilege and audited actions. Show real user/couple counts, active usage, verified premium, storage, sync failures, provider push acceptance/failures, scheduled job lag, quota and deletion requests. Never expose journal text, private photos, letters, keys or precise locations. Support safe retry of failed jobs and aggregate support diagnostics; no unrestricted impersonation. Feature flags are server-controlled with safe defaults and cannot bypass security. Use structured redacted logs and error monitoring via existing platform facilities; no unapproved analytics SDK.

Start on approved Supabase Free for development; production Pro is proposed at a baseline of $25/month subject to current pricing and explicit approval. FCM transport is used for push; associated infrastructure may have costs. Track database, storage, egress, MAU, realtime, functions, email and store-notification transport usage. Configure available spend controls and alerts; application quotas and rate limits remain necessary because alerts are not hard caps. Never automatically upgrade or enable paid add-ons. Document actual usage assumptions, current quotas and projected cost. Use pagination, indexes, selective subscriptions, delta sync, local caching, compression and batched jobs. Configure production backups and test restore; verify whether Storage objects are covered separately and implement an approved backup strategy for them. Define retention and recovery objectives. Do not claim backup success without restore verification.

# 17. DATA LIFECYCLE AND RELEASE COMPLIANCE

Provide export of authorized personal/shared data in documented portable formats, including media where permitted. Account deletion requires confirmation and recent authentication; revoke sessions, tokens, memberships and scheduled jobs, remove or anonymize records according to documented ownership/retention rules, delete orphaned objects and handle backups according to disclosed retention. Make deletion idempotent and track progress without retaining sensitive content. Update privacy policy, terms, App Store privacy disclosures, Google Play Data Safety, account deletion links and permission explanations. Explain cloud sync, encryption coverage, location, push, storage quotas and partner access accurately. Do not claim compliance certification without evidence.

# 18. IMPLEMENTATION SEQUENCE — ALL REQUIRED

1. Repository audit, migration plan, environment and schema/RLS.
2. Auth, guest migration, pairing, device lifecycle and privacy.
3. Offline sync, media, quota, Drive migration and cloud restore.
4. All original and V2 modules integrated with cloud; Live Love, Presence, Journal interactions, Photobooth and recaps.
5. Notification engine, Cron, scheduled content and native widget sync.
6. E2EE, MFA, app lock, entitlement verification and Couple Premium.
7. Admin, observability, backups, cost controls, data lifecycle and compliance.
8. Full integration, security testing, performance and release builds.

Security design and encryption schema must be established before sensitive cloud writes, even if implementation tasks are listed later. Do not ship plaintext sensitive content as a temporary production shortcut. No phase may be silently omitted.

# 19. ACCEPTANCE TEST MATRIX

Provide executable automated tests and physical-device evidence where required. At minimum:

| Area | Required verification |
|---|---|
| Auth | Apple/Google/OTP, guest conversion, expiry, recovery, MFA, logout and revocation |
| Pairing | Two-device invite, QR/deep link, concurrent third join denied, expiry, unpair/re-pair |
| RLS | Anonymous, unrelated user, former partner, forged IDs, direct API/RPC/Storage denial |
| Sync | Offline create/edit/delete, reconnect, duplicate/out-of-order changes, conflict, crash recovery, pagination |
| Media | Private access, compression, interrupted upload, quota race, orphan cleanup, cache eviction |
| Journal | Private/shared isolation, reactions/comments, drafts, encryption and restore |
| Questions | No early reveal via direct API or Realtime, both answers, offline drafts |
| Photobooth | Two devices, retake, approval, reconnect, canonical export, no duplicate memory |
| Push | Real Android/iOS foreground/background/terminated, token rotation, quiet hours, dedupe, denied permission |
| Jobs | Due release with apps closed, DST, cancellation, retry, duplicate prevention, unpair before release |
| Widgets | Native installation, snapshots, privacy, stale data, actions, logout/unpair, OS limits |
| Presence/location | Opt-in, opt-out, stale state, no unauthorized access, no background tracking |
| Encryption | Key exchange, tamper rejection, multi-device recovery, lost key, revocation, no plaintext logs/storage |
| Billing | Sandbox purchase/restore, renewal/refund/revocation, partner entitlement, quota downgrade |
| Migration | Legacy fixtures, interruption, duplicates, missing media, count/hash reconciliation, no data loss |
| Lifecycle | Export, account deletion, orphan cleanup, backup restore, admin access denial |
| UI | All V2 screens, Vietnamese/English, dark mode, accessibility, reduced motion |
| Performance | Startup, large journal, sync load, query plans, subscription cleanup, media memory usage |
| Release | Static analysis, unit/integration tests, Android and iOS release build, secret scan |

Do not fabricate test results. Distinguish automated, emulator, physical-device and untested checks. A successful build alone is not proof of functional cloud integration.

# 20. REQUIRED DELIVERABLES

Deliver actual source changes, versioned SQL migrations and RLS policies, Edge Functions, Cron definitions, native push/widget configuration, environment templates without secrets, deployment scripts/instructions, migration wizard, tests and operational runbook. Include schema/relationship diagram, module-to-table mapping, notification event matrix, encryption threat model and key lifecycle, billing verification setup, backup/restore instructions, cost model and release checklist.

Final report must list every original and V2 feature plus V3 requirement with implemented/tested/blocked status and evidence; changed files; migration and rollback steps; exact external console actions and credentials needed; actual test commands/results; security findings; measured or estimated costs clearly labeled; known limitations and unresolved blockers. Never mark a feature complete if it is a mock, placeholder or depends on unconfigured infrastructure. Do not remove existing functionality to make tests pass.

# 21. FINAL NON-NEGOTIABLES

Momiri remains a private world for exactly two partners, not a public network. No Love Map, couple games, virtual home, virtual pet, full messenger, video calls, continuous GPS tracking, AI relationship coach or Google Drive sync. No unnecessary backend vendors. No fake delivery, read receipts, realtime claims, encryption claims or widget guarantees. No unapproved spending. Preserve existing user data and the Kẹo bông design (V2 §10). Implement the complete scope with production quality, privacy, accessibility and maintainability.
