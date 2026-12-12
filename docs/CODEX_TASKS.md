# Codex tasks (code-only, parallel to Claude)

Claude works on consoles, secrets and the release (Play, Supabase, Google Cloud, Firebase). Codex takes the code-only work below.

## Rules

- Read `CLAUDE.md` first and follow its conventions: `material_ui` imports, `vi_labels.dart` for every new string, and motion rules.
- Use one branch per task, `codex/<task-id>`, based on `keobong-wave2`. Open a PR into `keobong-wave2`. Do not merge it yourself.
- **Migrations:** only add new files. Use numbers from `202612120040` upward, so they don't collide with Claude's (`2026121100xx`). Never edit an applied migration (0001–0035).
- Never touch `~/.secrets`, `android/key.properties`, `miyori.v3.local.json`, keystores or any service-account JSON. Never deploy anything to the hosted Supabase project.
- **Before a PR**, run:
  - `dart format`
  - `flutter analyze --no-pub`
  - `flutter test --no-pub -j 2`
  - `node tool/test_v3_sql.mjs` (PGlite) when SQL changes
  - `deno check` on every Edge Function you touch
- Update `docs/v3-status.md` and `docs/IMPLEMENTATION_STATUS.md` (Vietnamese) when you close a blocker.

## Tasks (priority order)

| ID | Task | Done when |
| --- | --- | --- |
| C1 | **Sealed-file cleanup worker.** Nothing calls `miyori_v3_sealed_file_cleanup_batch`. Add a caller: either a `run_jobs` step or an Edge Function plus a pg_cron script in `supabase/operations/`, modelled on the media/photo cleanup. It must delete the listed objects from `miyori-sealed-files` and then confirm them. | SQL suite case plus `deno check`. The blocker line is removed from v3-status. |
| C2 | **`job_content_release` recheck.** Before notifying, recheck `sealed_gate` and that the revision is still current. | New migration and a SQL test where a replaced or regated revision does not notify. |
| C3 | **`deno check` sweep.** Type-check every function in `supabase/functions/` and fix the errors. | All pass. List any you could not fix in the PR. |
| C4 | **UI polish, motion.** Add Hero transitions for shared-gallery photo → viewer and partner avatar → profile. Replace the remaining `CircularProgressIndicator` loading states with `Skeleton`/`SkeletonList` (`lib/ui/motion.dart`). Respect Reduce Motion. | Widget tests still pass. `grep CircularProgressIndicator lib/ui` only shows button-inline spinners. |
| C5 | **UI polish, layout.** Audit `lib/ui/*` for hard-coded paddings, and for `Scaffold` bodies that skip `Frame`/`Content`, so spacing stays consistent at 360 dp width and text scale 1.3. Use `Content`, `FabDock` and block spacing from `design.dart`. | Before and after screenshots in the PR, using golden-free widget tests at 360×780 with text scale 1.3 that assert no overflow. |
| C6 | **Account deletion tests.** Add widget tests for the OAuth re-auth path in `lib/ui/cloud_account_deletion.dart` (Google user: the button reads "Confirm with Google"; the error text is neutral). | Tests pass. |
| C7 | **E2EE identity hardening (design first).** Identity changes are not signed by the previous identity, and sessions are not bound to a device. Write a short design in `docs/e2ee-identity-hardening.md`, then implement it. | The design PR is reviewed by the owner before any code. |

## From Codex security reviews (2026-12-11 morning, read-only)

Already fixed in the current tree:
- `verify_jwt = false` for every function.
- RTDN looks up the purchase by token without `subscriptionId`.
- Unbound Lifetime claims are off unless `MIYORI_BILLING_UNBOUND_LIFETIME=allow`.

Re-verify each item below against the current tree before fixing it.

| ID | Severity | Task |
| --- | --- | --- |
| C8 | High | **Media uploads.** Signed upload URLs can still land after cancel, unpair or cleanup, leaving uncharged orphans that block account deletion. The Storage object size is not bound to the reserved bytes. Limit signed upload URL lifetime, sweep late objects, and enforce the size at reservation and verification. Files: `202612110029_*`, `functions/miyori-media`. |
| C9 | High | **Sky moments.** A partner can forge sky moments that permanently reserve sources and eat the 10,000-row shared quota. Sky keys can be squatted or moved. Derive claims from verified sources and enforce canonical IDs server-side. Make star keys immutable and add per-member quotas. File: `202612110032_*`. |
| C10 | High | **Admin TOTP.** An admin granted before enrolling TOTP can self-enroll and gain access. Require a factor verified at provisioning, and require the session to have used that factor. Also: retrying a job must revalidate the sealed release time; job rows should show coarse lag, not exact due times; fix the overview throttle race. File: `202612110031_*` and `tool/v3_supabase/admin.mjs`. |
| C11 | High | **E2EE.** Bundle this with C7. Sessions are not bound to a device. `device_certify` accepts any 64 bytes. `identity_set` needs no proof from the old identity. A capsule owner can release a contribution earlier than the contributor saw. Design first, owner review before code. |
| C12 | Medium | **Push.** A queued push can show a preview after the recipient switched to generic. Re-render in `authorize_push`, set an explicit APNs/FCM expiry, and make sure ordinary activity cannot delay security alerts. Fix the job cancel and lease races. Files: `202612110030_*`, `functions/dispatch-miyori-push`. |
| C13 | Medium | **Billing.** Replacement Play tokens (`linkedPurchaseToken`) can leave two accounts entitled. Make the claim path supersede the linked token. |

Out of scope for Codex: Play Console, Google Cloud, Firebase, Supabase dashboard and secrets, signing, store listing, and pushing a release.

## Status (2026-12-11)

- Merged and deployed: C1 (0040, `miyori-sealed-cleanup`, cron job 12), C2 (0041), C10 (0043), C13 (0044, billing functions redeployed), C12 (0045, dispatcher redeployed; TTL kept at 10 min / 24 h instead of Codex's 0).
- C8 is on branch `codex/C8` (ca04bc6), **not merged**. Its upload policy relies on Storage passing `size`/`contentLength` to RLS. Before deploying it, run the loopback Storage suite (`tool/v3_supabase/memories.mjs`) against a local stack on the same Storage version as the hosted one. Its migration number 0042 is below 0043/0044: renumber it (for example to 0046) or push with `--include-all`.
- Merged: C6 (tests only). C4 was stopped part-way by the owner; partial, uncommitted work is left in worktree `../Miyori-codex-C4` (branch `codex/C4`). Codex is paused until the owner resumes it.
- C3 done by Claude (2026-12-12): Deno 2.9.9 installed at C:/tmp/deno (npm). All 7 functions pass `deno check` after a one-line type fix in `_shared/media_checks.ts`. C9 merged and deployed (0048). C14 merged and deployed as 0049 (renumbered from 0047): E2EE sync off in the app (`MIYORI_E2EE_SYNC` default `off`) and on the server (`e2ee_sync` flag false, 12 RPCs guarded). C7/C11 deferred until E2EE is re-enabled. C4 merged (Hero + skeletons, 277 tests). C5 merged (spacing + 360dp/1.3 overflow test, 279 tests). Codex queue empty.
