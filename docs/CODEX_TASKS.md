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

Out of scope for Codex: Play Console, Google Cloud, Firebase, Supabase dashboard and secrets, signing, store listing, and pushing a release.
