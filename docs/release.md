# Build and release

The bundle ID is `com.apps.winka.miyori`. Android runs from API 24 and launcher shortcuts from API 25. iOS runs from 15 and lock-screen widgets from 16.

The current release target is Android. Keep the iOS build, signing and device acceptance for the follow-up release.

## Android

Use Flutter 3.50.2, Android SDK Platform 37 and JDK 21. A clean debug APK is suitable for local QA. Build a release App Bundle after setting up your distribution keystore in the ignored `android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`.

```sh
flutter build apk --debug --target-platform android-x64
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
flutter build appbundle --release --split-debug-info=build/symbols --dart-define-from-file=miyori.v3.local.json
```

The release package includes ARMv7, ARM64 and x86-64. Verify that each packaged ABI has both `libapp.so` and `libflutter.so` alongside any libraries contributed by Android plugins.

For the cloud build, start with `miyori.v3.example.json`, fill the public values for the target environment and follow the [V3 staging setup](v3-status.md#isolated-development-and-staging). The example defaults build in guest mode. Store signing and a verified staging cloud build are separate release gates.

## iOS

On macOS, run `flutter pub get`, then build in Xcode or use the commands below. Sign Runner, MiyoriWidget and MiyoriShare with the same team. Provision `group.com.apps.winka.miyori` for all three App IDs. The extension bundle IDs are `com.apps.winka.miyori.widget` and `com.apps.winka.miyori.share`.

```sh
flutter build ios --simulator
flutter build ipa --release --split-debug-info=build/symbols --dart-define-from-file=miyori.local.json
```

## Windows

The Microsoft Store build, its package and what it needs on the server are in [windows.md](windows.md).

## Optional native store setup

Miyori runs offline without billing settings. The current Plus Lifetime product uses the existing non-consumable flow. The V3 Monthly and Lifetime cloud entitlement rollout requires server verification and Play sandbox acceptance.

| Public build key | Purpose |
| --- | --- |
| `MIYORI_LIFETIME_PRODUCT` | Product ID configured in App Store Connect or Play Console |
| `MIYORI_SIGN_IN_METHODS` | Comma list of `email`, `google`, `apple`; empty offers all three. List only providers enabled in Supabase Auth (email needs custom SMTP for the 6-digit code template) |
| `MIYORI_E2EE_SYNC` | `off` by default and for release 1.0. The exact value `on` enables encrypted sync in the app. Cloud writes also require the server's `e2ee_sync` flag from migration `202612120049`. |
| `MIYORI_MONTHLY_PRODUCT`, `MIYORI_SIXMONTH_PRODUCT`, `MIYORI_YEARLY_PRODUCT` | Subscription product IDs (1 month, 6 months, 1 year); see `docs/RELEASE_STATE.md` |
| `MIYORI_PLAY_LICENSE_KEY` | Google Play app's RSA public license key for device-side receipt signature checks |
| `MIYORI_WINDOWS_LIFETIME_ID` | Store ID of the Microsoft Store add-on for Plus Lifetime; empty sells nothing on Windows ([windows.md](windows.md)) |
| `MIYORI_PRIVACY_URL`, `MIYORI_TERMS_URL` | HTTPS privacy and terms documents for the release listing and paywall |
| `MIYORI_LINK_HOST` | Optional release domain allowed by the Dart parser |

Use the Apple and Google sandbox accounts to test purchase, cancellation, pending payments, restore, Google account changes, refunds and revoked access. Apple uses verified StoreKit 2 entitlements. Android checks Google Play's current purchase inventory and the signed purchase record. No server-side fraud or refund polling is part of this build. Purchases restore through the same store and account. [Apple current entitlements](https://developer.apple.com/documentation/storekit/transaction/currententitlements) · [Google Play billing security](https://developer.android.com/google/play/billing/security)

## Files and links

The Android save picker uses the Storage Access Framework. On iOS it uses a native document export picker. Test Files, Google Drive and iCloud Drive only on devices with those providers available. Check that the recipient can open a copy and that the source app is still usable with the provider unavailable. [Android document providers](https://developer.android.com/training/data-storage/shared/documents-files) · [iOS document picker](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller)

For verified links, provision a release HTTPS domain, serve Android `/.well-known/assetlinks.json` with the production signing fingerprint and Apple `/.well-known/apple-app-site-association` with the Team ID and bundle ID. Add the corresponding Android verified intent filter and Apple Associated Domains entitlement. Serve a browser fallback from the same domain. The custom scheme and local file transfer work without a domain. [Android App Links](https://developer.android.com/training/app-links/verify-android-applinks) · [Apple associated domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains)

## Wave 3 operations

- **Migrations.** Apply 0027–0032 in order.
- **Edge Functions.** Deploy `verify-miyori-purchase`, `miyori-store-notifications` and `miyori-media`, each with `verify_jwt = false`. Set `MIYORI_MEDIA_CRON_SECRET`.
- **Vault secrets.** Create `miyori_media_url` and `miyori_media_cron_secret`.
- **Cron scripts.** As the database owner, run `supabase/operations/schedule_jobs.sql`, `schedule_media.sql` and `schedule_admin_audit_prune.sql`.
- **Store consoles.** Create the subscription and lifetime products in Play Console and App Store Connect. Put their IDs in the dart-defines; never hard-code them.
- **Granting admin access.** Follow the [admin provisioning instructions](admin/README.md) to bind each grant to a verified TOTP authenticator.
- **Hosting `docs/admin/`.**
  - Serve it from a private static HTTPS host.
  - Its `config.json` (gitignored) holds only the URL and the publishable key.
  - Send `frame-ancestors 'none'`, a `connect-src` pinned to the project origin, `X-Frame-Options: DENY` and `Cache-Control: no-store`.
  - When upgrading supabase-js, update the URL, the CSP path and the SRI hash together.
- **Retention.**
  - Admin audit log: 400 days.
  - Finished jobs and outbox rows: 30 days.
  - Push devices: 120 days.
  - Deletion receipts: 30 days.
  - Unfinished media uploads: 2 hours.
  - Media after unpairing: 30 days.
- **Legal.** `docs/legal/` (privacy policy and terms) contains placeholders and [CONFIRM] items that need an owner decision and legal review.

## Android acceptance before release

- Install signed Android builds on two phones. Create two distinct local identities, exchange an encrypted package in both directions, then test replay, conflicting edits, partner disconnect, offline restore and failed export.
- Use native Files and Google Drive through the Android picker and Sharesheet. Share photos, videos, text and a package into Miyori with the app closed and open. Verify that confirmation, cancellation and erase clear their respective staged data.
- On Android, queue a share while app lock is on. Recreate the app process and unlock to review the original batch. After saving the Memory, reopen Miyori and confirm that there is a single copy. Repeat with an encrypted package and confirm the passphrase prompt.
- Enable app lock with both a biometric and a device credential where supported. Verify cancellation, cold launch, background return, app-switcher privacy and a pending share or shortcut while the app is locked.
- Add the 15 current Android widget types. Verify dates, opening destinations, privacy changes, removal, re-adding, restart and large text. Cover the selected Firsts, Love Coupons and Coupon Expiry widgets alongside the existing catalog.
- Resize Calendar, Counter and Check-in widgets and configure a second copy with compact and private options. Enable widget pictures, select a shared album and verify that app lock clears pictures and titles.
- Enable daily Memory rotation and check the next launcher refresh after local midnight with Miyori closed. Confirm that a tap opens the memory shown and that changing the album or enabling app lock clears the prior previews.
- Turn on the app icon badge, import a partner's shared package and test unread, read, hide and app-lock changes. Check the behavior on launchers that show a dot and launchers that expose a number.
- Grant, deny and revoke notification permissions. Test anniversary and milestone lead times, cold and warm notification taps, quiet hours, DST, Android reboot, records edited after scheduling and privacy in notification previews.
- Check orientation, camera permission changes, video codecs, large imports, missing files and low disk space. Audit TalkBack, text scaling and Vietnamese copy on devices.
- In Memories, select several images and videos together in the Android picker. Confirm persistence after relaunch, try a one-minute camera clip and verify preview, seek, mute and sharing of original files. Review month navigation and rapid scrolling on a library large enough to exceed the screen cache, then check album deletion with the same records still in the timeline.
- In V2, switch among all five primary tabs and verify the Journal, Widgets and Together routes from a cold launch. Save and reopen Diary, Quick Moment, Mood Diary and Doodle. Exercise privacy, drafts, replay and the Date Jar conversion links while offline. Compare the test results with the [V2 matrix](v2-status.md).
- Complete Google Play sandbox verification, privacy policy publication, store disclosures, signing and distribution checks.
- Verify account deletion in Android and at the hosted HTTPS deletion URL with a staging account. Confirm that the partner loses cloud access, the worker removes stored photos, and the receipt reaches completion. Use the [Android data inventory](android-data-disclosures.md) for the privacy notice and Play Console.

