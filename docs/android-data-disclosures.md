# Miyori Android data disclosures

This inventory describes the guest and cloud-enabled Android builds. Match the public privacy notice and the Play Console Data safety answers to the build and provider configuration that will be distributed. Hosting regions, contact details, enabled providers and their retention settings belong to the published notice. [Google Play Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en)

| Data | When it leaves the device | Purpose and access |
| --- | --- | --- |
| Email address, provider identity, account ID and session metadata | When a user creates a cloud account or signs in | Supabase Auth manages the account and device sessions. The configured email provider delivers the sign-in or verification code. Google and Apple receive their respective sign-in requests when the user chooses them. |
| Relationship date, paired-account IDs and invitations | When a user opens a cloud space, pairs or shares the relationship date | Supabase stores membership and mediates access. Invite tokens expire after 30 minutes and the database stores their hashes. |
| User-created text and interactions | When sharing selected plans, goals, milestones, playlist entries, notes, wishlist items, standalone Firsts, Coupons, answers, preset moods, pings or Photobooth directions | Supabase stores shared records for the couple. Daily Questions reveals the partner answer after both submit. The preset mood API carries the mood and time. Coupon requests and confirmations are visible to paired accounts. |
| Manually entered expenses | When a user publishes an expense to the cloud space | Supabase stores the amount, currency, category, payer, date and notes for the paired accounts. The Android document picker can save the displayed rows to a user-selected destination. |
| Optional care profile and Passport | When a user publishes selected care details or a standalone text visit | The paired account can read the chosen preferences and affection details, or the typed place, date, stamp and notes. A Passport entry does not request the device location. Allergy and boundary fields stay on the device unless the user explicitly sends an encrypted file. |
| Virtual gift cards | When a user publishes a wrapped gift | Supabase stores the artwork identifier and optional message for the paired accounts. Drafts and bundled illustrations stay on the device. Users may explicitly share an image or an encrypted package through Android. |
| Photos and printed layouts | When a user explicitly uploads to the shared gallery or submits a Photobooth frame or proof | The device produces a bounded JPEG without the original embedded metadata. Supabase verifies the file and stores it in a private bucket. Partner access follows gallery membership or Photobooth state and approvals. |
| Shared date ideas and Love Ping notes | When a user publishes a custom date idea, adds a pick to the shared Date Jar, or adds a note to a Love Ping | Supabase stores the idea title, notes, price text and tags, the jar pick title, or the note of up to 80 characters for the paired accounts. Notifications stay generic. |
| Approximate location and time zone | When a user shares their current area or supplies an approximate place | Supabase provides an expiring sample to the paired account. The device calculates the displayed distance. Samples expire after 24 hours and can be revoked earlier. The distance widget shows the last distance only when the user turns it on, and app lock hides it. |
| Presence and notification data | When presence is enabled or a device opts in to push | Supabase keeps temporary presence leases and stores push registration tokens for FCM. Push content contains a generic update. Cloud data is read after opening the app with an authorized session. |
| Purchases | When a user opens the store purchase or restore flow | Google Play processes the purchase. The app's current billing path handles Lifetime. The release inventory needs an update before hosting server-verified receipts or enabling subscriptions. |
| Network and diagnostic metadata | When cloud endpoints or platform services are contacted | Verify actual access logs, device information, retention and subprocessors for the selected Supabase, SMTP, OAuth, FCM and Play services. |

Microphone audio is recorded only while the user records a Voice Diary entry or a Voice of Love note, after a short explanation and the RECORD_AUDIO permission. Recordings are app-private files. They are not uploaded, not sent to a server and not transcribed, and leave the device only in an encrypted backup or transfer file the user sends. PDF and image exports (Journal, Relationship Book, Love Wrapped, wallpapers, scrapbook pages) are made on the device and are not encrypted once the user saves or shares them. Setting a wallpaper uses the SET_WALLPAPER permission and sends nothing off the device.

The optional birthday and home time zone in a profile stay on the device. They travel only inside an encrypted package the user sends. Save to gallery writes a Photobooth print to the device photo library through Android MediaStore, where other apps with photo access can read it. The diagnostic report in Help & About is copied only when the user taps it and holds the app version, platform, language, on/off settings and recent error types, with no names, entries or media.

Guest data and local-only Journal entries, letters, capsules, private check-in notes and unsynced drafts live in the encrypted device store. Local copies can be exported as encrypted files. A person's file picker can save an export in their own cloud drive. Sharing a file, link or picture through the operating system transfers it to the destination the user chooses.

Cloud synchronization uses HTTPS and server authorization. The service can process explicitly synchronized text and JPEGs to provide the shared features. Individual device records and backup files have their own encryption. Publish this distinction alongside the feature-level privacy controls.

## Wave 3 cloud data (signed-in users only)

- **Shared Memories.** Uploaded only when the user shares them:
  - Photos: JPEG, at most 2048 px and 6 MB, with EXIF/GPS removed.
  - Voice recordings: m4a, at most 3 minutes.
  - Videos: mp4, at most 60 seconds and 50 MB, with metadata boxes blanked.
  - Comments and reactions are stored server-side.
  - Media is readable only through signed URLs that expire after 120 seconds.
- **End-to-end encrypted sync (opt-in).**
  - Journal entries, letters, capsules and their attachments are uploaded as ciphertext that Miyori cannot read. Per-device public keys, platform device labels and an encrypted recovery backup are uploaded with them.
  - The server sees the author, type, timestamps, padded sizes, opening time and time zone.
  - Private keys stay in secure storage on the device.
- **Purchases.** Store purchase tokens are verified server-side and the verified plan is stored per couple.
- **Notification preferences.** Categories and quiet hours are stored per account. Notices contain no content.
- **Avatar and sky.** The user's avatar look and shared sky moments sync to the couple space.
- **Guest migration.** Only the kinds the user ticks are copied to the couple space. Local data is unchanged.
- **Operators.** Operators see aggregate counts only, behind MFA, and every operator action is audited.

## Deletion, export and retention

Android account deletion is available in **Settings → Our cloud space → Delete account**. A separate HTTPS page allows the same request using email verification and the account's enrolled authenticator. Deletion ends cloud access and closes affected shared spaces, then removes cloud objects and the Auth account. A completed receipt can be checked for 30 days. Saved files, local entries and copies already downloaded by a partner can remain.

**Settings → Backup & transfer** provides device backup and authorized cloud export. **Settings → Erase device data** removes the local space from the current device. The app store handles cancellation of a recurring store purchase.

Before distribution, publish the verified deletion URL, the operator's privacy contact and the actual backup and operational log retention periods. Include provider details and update the notice when hosted media, analytics, billing verification or any additional cloud data is enabled. [Google Play account deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en)
