# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Miyori ("Our little world") is a Flutter couples app. It is **local-first**: a guest space works fully offline with encrypted on-device storage. An optional Supabase backend (V3) adds an account, couple pairing and selected shared features. Android is the current release target. iOS (app + WidgetKit + Share Extension) builds but device acceptance is deferred. "Miyori" is a provisional name. Older spec files still say "Momiri".

## Commands

Toolchain: Flutter 3.50.2 (bundled Dart), JDK 21, Android SDK Platform 37, NDK 28.2.13676358. Android minSdk 24, iOS 15. Windows (Microsoft Store) is built with Flutter 3.50.3: read [docs/windows.md](docs/windows.md); a feature a PC cannot do is hidden with `onPc`, and new text that speaks of a phone needs a line in `lib/ui/pc_words.dart`.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter test test/expenses_test.dart                 # single file
flutter test test/core_test.dart --plain-name "..."  # single test by name
flutter run --dart-define-from-file=miyori.v3.local.json
flutter build apk --debug --target-platform android-x64
flutter build appbundle --release --split-debug-info=build/symbols --dart-define-from-file=miyori.v3.local.json
```

- With no dart-defines the app builds in **guest mode** (no cloud). For cloud, copy `miyori.v3.example.json` to `miyori.v3.local.json` (gitignored) and fill in the public values only. Never put service keys there.
- Local Supabase: `supabase start` using `supabase/config.toml`, then apply the numbered migrations in order. For an Android debug build against it, run `adb reverse tcp:54321 tcp:54321` and point the URL at `http://127.0.0.1:54321`. Release builds require HTTPS.
- Backend tests (Node, deps live outside the repo):
  - `node tool/test_v3_sql.mjs`: pure SQL/RLS tests against PGlite. Set `MIYORI_SQL_NODE_ROOT` to a scratch dir with `@electric-sql/pglite` installed.
  - `node tool/test_v3_supabase.mjs`: integration tests against a **loopback-only** local Supabase stack. Set `MIYORI_TEST_NODE_ROOT`, `MIYORI_TEST_SUPABASE_URL`, `MIYORI_TEST_MAIL_URL` and `MIYORI_TEST_SUPABASE_KEY`. Feature suites are opt-in through flags such as `MIYORI_TEST_LIVE_LOVE=1`, `MIYORI_TEST_COUNTER=1`, `MIYORI_TEST_TOGETHER=1`, `MIYORI_TEST_BOOTH=1` and `MIYORI_TEST_SHARED_QUESTIONS=1`. The full list is in [docs/v3-status.md](docs/v3-status.md#reproducible-checks).
  - `deno check supabase/functions/<fn>/index.ts` type-checks Edge Functions.

## Architecture

**`lib/core/`** contains domain logic and persistence, with no widgets. **`lib/ui/`** contains screens. [lib/main.dart](lib/main.dart) bootstraps the vault key, opens the `World`, optionally the `CloudAccount`, and handles deep links, quick actions, app lock and routing.

- **Everything is an `Entry`** ([lib/core/domain.dart](lib/core/domain.dart)). Each one is a generic record with `id`, `kind` (a string such as `'memory'`, `'virtual_gift'`), `owner`, `scope` (`shared`/`private`), a JSON `data` map, `operation` ID plus `ancestors` (used to merge edits), `revision`, `dirty`, `deleted` (tombstone) and an optional `releaseAt` (sealed letters and capsules). A new feature usually means a new `kind` constant and a `validX(Json data)` validator in its own `lib/core/<feature>.dart`, not a new table.
- **`World`** ([lib/core/model.dart](lib/core/model.dart)) is the single `ChangeNotifier` app state. It holds entries in memory, applies visibility (`private` entries are visible only to their owner), handles imports and conflicts, and layers in the cloud plans mirror.
- **`Vault`** ([lib/core/storage.dart](lib/core/storage.dart)) is SQLite (`entries`, `settings`, `conflicts`). Payloads and preferences are AES-GCM encrypted with a key held in platform secure storage. Media originals and thumbnails are app-private files.
- **Offline transfer and backup** ([lib/core/backup.dart](lib/core/backup.dart), [backup_crypto.dart](lib/core/backup_crypto.dart)) use encrypted `.miyori` packages (PBKDF2 + chunked AES-256-GCM). Imports resolve by operation-ID ancestry. Clocks never decide which edit wins. Incomparable edits become conflicts that the user reviews. Personal entries are excluded from transfers. A new shareable kind must be wired into backup/transfer eligibility.
- **Cloud (V3)** consists of the `lib/core/cloud_*.dart` files. Supabase tables live in a private schema (`miyori_cloud`) with RLS, and clients call **narrowly granted RPCs** rather than tables. Shared plans use an encrypted outbox, a mirror and a pull cursor stored in SQLite settings, partitioned by account and couple. Realtime messages are content-free hints. Sensitive records stay on-device. Users explicitly choose what to publish.
- **Backend** lives in `supabase/`:
  - `migrations/` holds sequentially numbered SQL files (`YYYYMMDDNNNN_miyori_v3_<feature>.sql`). Always add a new migration. Don't edit applied ones.
  - `functions/` holds Deno Edge Functions (push dispatch, photos, account deletion).
  - `operations/` holds pg_cron scheduling scripts that the DB owner runs manually.
- **Typical feature footprint** (see commit `1472606`, virtual gifts):
  - core model + validator
  - UI page
  - `destination.dart` route
  - `main.dart` wiring
  - entries in `together.dart`/`inbox.dart`/`cloud_space.dart`
  - backup/transfer
  - `cloud_plans.dart` kind registration
  - SQL migration
  - cases in both `tool/test_v3_*.mjs` scripts
  - a Dart test
  - `vi_labels.dart` strings
  - a docs update to the status files
- **Deep links** use `miyori://open/v1/<destination>[/<uuid>]`, parsed and validated in [lib/core/destination.dart](lib/core/destination.dart).
- **Native surfaces**: Android has widgets, the share intent and launcher callbacks in `android/app/src/main/kotlin/app/miyori/miyori/`. iOS has the `MiyoriWidget` and `MiyoriShare` targets. Widgets receive an opt-in, privacy-redacted snapshot ([lib/core/widget_snapshot.dart](lib/core/widget_snapshot.dart)) that app lock suppresses.

## Conventions

- UI imports `package:material_ui/material_ui.dart`, **not** `package:flutter/material.dart`.
- **i18n** (English + Vietnamese) does not use ARB files. UI code writes English strings and wraps them in `context.miyoriLabel('...')` or `LocalizedText('...')`. Vietnamese translations go in the `miyoriViLabels` map in [lib/ui/vi_labels.dart](lib/ui/vi_labels.dart), keyed by the exact English string. Parameterized or plural strings are methods on `MiyoriStrings` in [lib/ui/strings.dart](lib/ui/strings.dart). Add a Vietnamese entry for every new user-facing string; `test/vietnamese_text_test.dart` fails without one. `Frame`, `Section` and `Empty` translate their titles; pass `localizeTitle: false` / `localize: false` for a title the user wrote. Sounds: UI sounds use `MiyoriFeedback.sound` (never takes audio focus); anything that plays or records borrows it through `MediaFocus` ([lib/ui/media_focus.dart](lib/ui/media_focus.dart)).
- Dates are civil-day strings (`dayKey`) unless they are real instants (UTC). Respect leap-day, DST and time-zone handling as described in [docs/architecture.md](docs/architecture.md).
- Visual system is **Kẹo bông** (V2 prompt §10, rewritten December 2026). Its tokens and components are in [lib/ui/keobong.dart](lib/ui/keobong.dart), which `design.dart` re-exports: `KeoBong`, `CandyCard`/`CandyTone`, `CandyButton`, `Ribbon`, `Sticker`, `PopNumber`, `SkyDecor`, `FlowerHill`, `Chibi` and `FloatingNavBar`. The theme and the eight Theme Studio palettes are in [lib/ui/design.dart](lib/ui/design.dart). There, `Panel`, `Section`, `Empty`, `Scene` and `FeatureGrid` already use Kẹo bông. Scaffolds are transparent because every page route paints `KeoBongBackdrop` (`KeoBongPageTransitions`). Fonts are Baloo 2 (display), Nunito (body) and Mali (stickers only). Fraunces and Jakarta remain only for print layers and keepsakes. The legacy `SweetheartPop` and muted constants (`ink`, `petal`, `paper`…) still exist for older call sites. The art prompt pack is [docs/art-direction-keobong.md](docs/art-direction-keobong.md). Use semantic fg/bg pairs that pass WCAG AA. Never put white text on a bright accent without checking contrast. Respect Reduce Motion. Motion (V2 §10.7) lives in [lib/ui/motion.dart](lib/ui/motion.dart), also re-exported by `design.dart`: `KineticText`, `TypeText`, `RollingNumber`, `Burst`, `Stamp`, `StaggerIn`, `FlipCard`, `Develop`, `Envelope`, `Treasure`, `flyHearts`, `celebrate` and `cameraFlash`. `LivelyChibi` and `ChibiCouple` live in `lively_chibi.dart` on the mesh of `puppet.dart`; each action's own scene is in `moments.dart`; the painted love tree is `love_tree.dart` ([motion contract](docs/CHIBI_MOTION_CONTRACT.md)). `Chibi` is painted art, not vector:
  - Sprites are webp files with `-skin` and `-outfit` tint masks, idle frames `-1`…`-3` and 12 fps action frames `-4`…`-12` (base poses and the smile, happy and love busts; costumes have only `-1`…`-3`).
  - The wardrobe (outfit colours, patterns, accessories on per-frame anchors, costumes) is in `lib/ui/wardrobe.dart`.
  - `chibi_anchors.dart` and `wardrobe_data.dart` are generated by `tool/chibi/`. Never hand-edit them.
  - Endless loops check `KeoBong.loops`, which is off under `flutter test`. Ambient loops must be timer-started one-shots (`AmbientPulse`), never `repeat()`, so `pumpAndSettle` can finish. Animated text keeps a plain `Text` in the tree so finders and semantics still work. Illustration assets are `.webp` files in `assets/illustrations/`. Painted feature icons (`CandyIcon`, mapped by `featureArt` in `lib/ui/keobong_icons.dart`) and print stickers (`printStickers` in `lib/core/print_layers.dart`) live under `keobong/icons/` and `keobong/stickers/`. They are generated by `tool/chibi/gen_art.ps1`, `batch_art.ps1` and `art_cut.py`. Their generation process is in [docs/art-direction.md](docs/art-direction.md).
- Tests use `sqflite_common_ffi` (`sqfliteFfiInit()` + `databaseFactoryFfi`) with a temp directory and `Vault.open(...)`. Run async I/O inside `tester.runAsync` in widget tests.
- After shipping a feature, update the status docs ([docs/v3-status.md](docs/v3-status.md), [docs/IMPLEMENTATION_STATUS.md](docs/IMPLEMENTATION_STATUS.md) in Vietnamese, [docs/v2-status.md](docs/v2-status.md)) and [docs/android-data-disclosures.md](docs/android-data-disclosures.md) if data collection changes.

## Specs and docs

Spec precedence: [docs/MOMIRI_V3_SUPABASE_BACKEND_MASTER_PROMPT.md](docs/MOMIRI_V3_SUPABASE_BACKEND_MASTER_PROMPT.md) (authorizes Supabase, overrides conflicting earlier rules) > [V2 prompt](docs/MOMIRI_V2_FEATURE_EXPANSION_UI_UX_MASTER_PROMPT.md) > [master_prompt.md](master_prompt.md), [complete feature spec](docs/MOMIRI_COMPLETE_FEATURE_SPEC.md) and [platform spec](docs/MOMIRI_PLATFORM_FEATURES_SPEC.md).

Other docs:
- [docs/architecture.md](docs/architecture.md): data formats and merge rules
- [docs/release.md](docs/release.md): signing, dart-define keys, the native acceptance checklist
- [docs/verification.md](docs/verification.md): past QA results
- [docs/dependency-audit.md](docs/dependency-audit.md)
- [docs/account-deletion/](docs/account-deletion/): static web deletion page
