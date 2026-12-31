# Miyori on Windows

Added 2026-12-31 for the Microsoft Store. The same Dart app runs on the PC. What Windows does itself is in `packages/miyori_windows` (C++), and the app asks `onPc` ([lib/core/desk.dart](../lib/core/desk.dart)) where a PC differs. Nothing a PC cannot do is shown on it.

## Layout and keys

- From 900 px wide the tabs stand down the left side (`CandyRail`) with the couple above them. Below that the window has the phone's layout and its floating bar. The smallest window is 400 × 600.
- `Frame(beside:, pinned:)` puts a second column beside the first in a wide window. Home, Settings, avatars, pairing and the booth use it. `DeskEditor` puts an editor's tools beside its page (scrapbook, print layers).
- Ctrl+1 to Ctrl+4 open the tabs. Esc, Alt+Left and the mouse's back button go back.
- The wheel is a pinch on a print or a scrapbook page, with Shift a turn (`WheelPinch`). Rows of chips drag sideways with the mouse.
- Texts that speak of a phone have a PC version in [lib/ui/pc_words.dart](../lib/ui/pc_words.dart), with the Vietnamese in `vi_labels.dart`. `test/windows_test.dart` looks for phone words on the PC.

## What works through Windows

| Part | How |
| --- | --- |
| Vault | `sqflite_common_ffi` with its own `sqlite3.dll`; the hook settings in `pubspec.yaml` keep that library out of the phone builds. The key is in Windows' protected storage (`flutter_secure_storage`). |
| Sign-in | The system browser comes back with `miyori://auth/callback`. The Store package registers the scheme. A second start hands its link to the open window. |
| Reminders | Scheduled Windows notices. They arrive while Miyori is closed. |
| Photos | Windows' Open dialog. HEIC photos become JPEG. |
| Videos | Playback, thumbnails and the optimized copy use Media Foundation. |
| Camera, voice notes | `camera_windows` and `record`, after Windows allows them. |
| Saving | Pictures\Miyori, or a Save as dialog for backups and PDFs. A file that exists is never replaced. |
| App lock | PIN, or Windows Hello. The lock also hides the window from screenshots. |
| Plus | Lifetime, as a durable Microsoft Store add-on. |

## Not on a PC

These have no control, text or permission there: home-screen widgets and Widget Studio, haptics, shake to hug, app icon shortcuts, recording a video, sharing into Miyori, push notices about the partner while Miyori is closed, setting the wallpaper, and the 1-month, 6-month and 1-year plans. Plus bought on a phone opens on the PC after sign-in.

## Build

```powershell
./tool/windows/bootstrap.ps1      # pub get and plugin links, no Developer Mode needed
flutter build windows --release --split-debug-info=build/symbols --dart-define-from-file=miyori.v3.local.json
dart run msix:create --build-windows false
```

Raise `msix_version` in `pubspec.yaml` with every upload and leave its last part 0. The `clsid` of `toast_activator` is the GUID in `lib/core/device.dart`; it never changes. The package is unsigned, because the Store signs it.

## Selling Plus

1. In Partner Center create a durable add-on `miyori_plus_lifetime` and note its Store ID (12 letters and digits).
2. Register an Entra app. Add its client ID to Miyori under Product collections and purchases in Partner Center.
3. Apply `supabase/migrations/202612310053_miyori_v3_microsoft_store.sql`, deploy `verify-miyori-purchase`, and set the Edge secrets `MIYORI_MICROSOFT_TENANT_ID`, `MIYORI_MICROSOFT_CLIENT_ID`, `MIYORI_MICROSOFT_CLIENT_SECRET` and `MIYORI_MICROSOFT_PRODUCTS` (`lifetime:<Store ID>`).
4. Put the Store ID in `MIYORI_WINDOWS_LIFETIME_ID` and build again.

Without the ID nothing is sold on the PC, and the Plus page says that Plus is bought in the phone app and opens here after sign-in.

## Checked and not checked (2026-12-31)

Run on Windows 11 with the release build: onboarding, the four tabs, narrow and wide windows, a memory with a PNG, a HEIC photo and an optimized video (19.5 MB became 13.6 MB), playback, the saved wallpaper, links into a running window, and the reminders in Windows' own schedule.

Not checked on a PC: Google sign-in and sync, a real Store purchase and the server's check of it, the camera and microphone, Windows Hello, sharing, the Save as dialogs, and a click on a notice. `deno check` was not run on the changed Edge Function; its Node tests and the SQL tests pass.
