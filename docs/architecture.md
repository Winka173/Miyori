# Architecture and data control

Calendar series store changes and cancellations under the original calendar date of each occurrence. Moving one occurrence keeps its identity for responses, reminders and links. Event duration uses a civil-day offset and an optional end time. Events with a named time zone use the bundled IANA database and export as UTC instants. Legacy events without a zone keep floating local time. All-day ranges use an exclusive end date in iCalendar. Reminder times use the event's zone while quiet hours follow the device. [RFC 5545](https://www.rfc-editor.org/rfc/rfc5545)

Print Studio saves an encrypted draft against the session revision. Finished prints retain their frame crops and ordered layers with the session and keep their original captures. The editor and PNG renderer share their layer painter. Layer positions, type size, rotation and opacity are relative to the print canvas, so reopening or exporting the same composition at another resolution preserves the layout. Source frames and settings can travel in an explicitly shared session package. A saved Memory keeps the print image that was originally copied to it. Long strips scale down as needed to stay within an 8,192-pixel height and roughly 12 megapixels.

```mermaid
flowchart LR
  UI[Flutter modules] --> World[World]
  World --> DB[Local SQLite with encrypted records]
  World --> Media[App-private originals and thumbnails]
  Key[Keychain or Android secure storage] --> DB
  World --> Device[OS widgets and reminders]
  Picker[Files, Drive, or Sharesheet] <--> Package[Encrypted Miyori package]
  Package <--> World
  UI --> Store[Optional Play Billing or StoreKit]
```

## Authoring and storage

- SQLite keeps stable entry IDs, author IDs, UTC update instants, civil occurrence dates, visibility, operation IDs, revisions and tombstones. Local edits and imported metadata commit in batches.
- The vault encrypts database payloads, preferences and common unsaved editor drafts with AES-GCM. The key stays in platform secure storage. Originals and thumbnails are kept in app-private files. The payload encryption covers metadata and package exports. The app relies on OS protection for originals while they are on-device.
- Onboarding drafts store the setup step, names, start date and selected photo in the encrypted settings table. Creating a space or restoring into a fresh installation removes the draft in the same SQLite transaction.
- Original photos and videos remain available for export. Image thumbnails and video preview frames are generated locally. Video optimization is optional and creates a 720p MP4 on supported devices with Media3 or AVFoundation. Attachments have a 48 MiB limit.
- The app does not use system cloud backup for its local app directory. Uninstalling, clearing app data or losing the device can remove the only copy. Set a passphrase on an encrypted backup and store it somewhere you can recover.
- Upgrades use the existing database and preserve IDs. A migration of a previously cloud-connected installation retains cached entries authored by its former local account and the space metadata. Former partner records and files never downloaded from the previous system are excluded. Older format-1 ZIP archives can be reviewed and restored into an empty installation.

## Files and Drive

A recovery package can contain saved entries, available originals, unresolved versions and local preferences. Save an editor draft as a record before exporting it. A transfer package contains selected eligible shared entries and their attachments. It excludes personal entries, location samples, read receipts and preferences. An incoming package is opened in temporary app-private staging. Its contents are applied only after confirmation. The system picker can copy exported encrypted files to an installed provider such as Google Drive or iCloud Drive. The provider and any storage quota are controlled by the user.

The first accepted transfer establishes a partner ID on that installation. Once known, outgoing transfers include the intended recipient ID. Partner IDs scope imports and prevent accidental mixing with unrelated spaces. A transfer passphrase authenticates the package contents as a unit. Share it with the intended partner through a separate channel. These packages do not prove a person's identity or restrict copies that have already been exported.

The encrypted format starts with an authenticated version header, a random salt, a random nonce prefix and declared length. PBKDF2-HMAC-SHA-256 derives a per-package key. AES-256-GCM authenticates the package in 1 MiB chunks using a unique nonce and authenticated chunk index. A stream of validated records and referenced original files is extracted from the protected archive after authentication. A package is limited to 512 MiB. Larger libraries can be transferred in sections.

Imports compare operation IDs and up to 32 known ancestor operations. Repeated or known older versions are left alone. A proven descendant can replace its predecessor. Incomparable edits remain in Settings for review. File names are constrained to generated IDs and extension characters. Originals sharing the same ID are compared before reusing them. Remote clocks and file-modified times are not used to choose which edit wins. Disconnecting removes former partner entries and blocks packages authored by that device. Past exports remain under the recipient or file provider’s control.

## Relationship history

The tree awards one point per shared memory, milestone, completed goal and reached anniversary. A Memory made from a goal is linked to that goal's existing mark. The encrypted ledger records the source ID and award date in the same transaction as qualifying local edits and accepted imports. Renaming, reopening or deleting a source retains its earned point. History hides titles for deleted or personal entries and drops marks from the disconnected partner. Recovery backups include the ledger. Records of removed features (check-ins, notes, expenses, galaxy, stars) stay in the vault, in backups and in the cloud mirror (`retiredKinds` in `lib/core/domain.dart`); no screen lists them and their old links open Home.

## Platform surfaces

- Widgets receive a versioned, opt-in snapshot. Titles and pictures each require permission inside Miyori and are suppressed by app lock. A selected album can contribute only shared memories. Android stores at most six memory previews and selects by local civil date at each launcher callback, including when Flutter is inactive. Widget callbacks follow the operating system update interval. An instance can hide details or use the compact layout independently. Calendar and mood widgets check the saved date before presenting it as current.
- App lock uses the OS screen-lock credential or enrolled biometric. It covers the Flutter navigator while inactive and requires authentication after backgrounding or starting a new process. Android protects window captures while the setting is on. iOS covers the app-switcher snapshot and permits ordinary foreground screenshots. The lock protects app access. The vault key retains its existing OS protection.
- Android and the iOS Share Extension stage bounded attachments and a manifest in app-controlled folders excluded from OS backups. Files are published as a single batch after all copies finish. Miyori can open the corresponding editor or package review only in the foreground after unlock. A saved incoming Memory is keyed to its original batch to prevent a duplicate after interruption. Erasing a local space clears the inbox.
- Local reminders use the platform's notification scheduler and validated route payloads. Quiet hours shift due reminders to the end of the quiet period. Due time is approximate where the OS delays work. Widget timelines and Android update callbacks also follow OS scheduling.
- Milestone presets use civil-day and calendar-month offsets, clamped to the last day of shorter months. Each preset creates an editable date. Celebration is a revision of the shared milestone record. Reminder lead times are device preferences. Calendar events created from a milestone have a stable source link and use its date as the initial value. Future milestones appear on Home and reach the Tree when their date arrives.
- The optional Android icon badge uses one silent local notification. Its count comes from the same bounded unread import list as the in-app inbox. Reading, hiding, clearing or locking updates cancels or reduces the indicator. Its body is generic and tapping opens Imported activity. Launchers control whether they show a dot or a count.
- The scrapbook derives month groups and album membership from local entries and builds media cells on demand. Album covers reference a memory ID. The album view resolves covers and members against active, visible records so moving a memory to Trash or making it private immediately removes it from shared albums. Albums and their order are included in device backups. Selective transfers exchange individual memories. On This Day uses civil dates, treats February 29 as February 28 in non-leap years, and excludes private, hidden and deleted memories. Its reminder uses a generic preview and opens the collection.
- In-app custom scheme links use `miyori://open/v1/<destination>[/<uuid>]`. Routes validate the target kind, local visibility, optional space ID and deletion state. Verified HTTPS links need ownership and configuration of a release domain.
- Capsule and letter content can remain locked in the UI until the receiving device's clock reaches the selected time. A recipient with the package passphrase can independently read its archive. Remote push, server time, cross-device read receipts, hosted accounts, continuous network synchronization and automatic location sharing are outside this architecture.

## Visual identity

Miyori uses petal pink, cream and cherry plum, with apricot light in its painted scenes. Fraunces carries display headings, and Plus Jakarta Sans supports reading and controls. The two lantern sprites give the icon its silhouette. The home and Photo Booth scenes use ImageGen originals optimized for mobile. The interactive tree and layered avatars draw from local data.

