# V2 Android implementation and acceptance

The V2 prompt extends the original Master Prompt, complete feature spec and platform spec. This matrix records local and file-transfer coverage. The [V3 matrix](v3-status.md) covers the newer architecture and premium requirements. The current app name is Miyori. Android is the current release target. See the [original acceptance matrix](features.md) for the earlier modules.

## V2 feature matrix

| Area | Status | Delivered and remaining work |
| --- | --- | --- |
| Navigation and Home | Partial | Five destinations with selected-tab restoration. Home offers Journal creation and persisted favorites. Photobooth, Love Ping and the original directory remain reachable. Full route polish and device-wide restoration acceptance remain. |
| Sweetheart Pop and Theme Studio | Partial | Eight local palettes in light and dark modes, default reset and a new ImageGen hero for Home and setup. Three existing palette IDs keep their preferred color family. Mascot pose library, widget/theme styling parity and the complete original-screen redesign remain. |
| Our Journal | Partial | Diary, Quick Moment, Mood Diary and Doodle use one persistent record type. Includes private-by-default drafts, timeline, calendar, gallery, search, flags, archive, trash, restoration and optional encrypted transfer. Memories and Check-ins open linked entries. Voice Diary, layered Photo Scrapbook, photo annotation, full export, more filters and other source integrations remain. |
| Daily Questions | Partial | Existing bilingual catalog of 31 original prompts, UTC selection, history and independent device answers with manual exchange. The 1,000–3,000 target, content-ID migration to relationship time zone, browsing, skips, same-device flow and audio remain. |
| Love Doodle and Voice of Love | Partial | Doodle stores bounded editable strokes and an original 1440-pixel PNG. Freehand, eraser, undo/redo, pen controls and a keyboard-accessible stamp are available. Photo annotation, text/sticker controls, direct image sharing and voice capture/playback remain. |
| Date Planner and Date Jar | Partial | 14 original ideas with English and Vietnamese text, filters, favorites, a local jar, custom ideas and creation links to Calendar and Bucket List. Further device and accessibility acceptance remains. |
| Love Wishlist | Implemented | Gift title, notes, optional photos, HTTPS links, budget, priority, status, private surprises, search and filters. Selected shared records can travel by encrypted package. V3 synchronizes opted-in text ideas. |
| Shared Notes and Checklist | Implemented | Drafts, note search, device pinning, archive, checklist completion and order, and manual encrypted exchange. Stable task IDs preserve completion when items are reordered or renamed. V3 synchronizes selected shared notes and presents conflicting revisions. |
| Couple Playlist | Implemented | Together and the music date idea open private-by-default playlists. Users add and edit tracks, artists and notes, reorder tracks, and choose when to open an HTTPS music link. Eligible lists support encrypted file exchange and opt-in V3 synchronization. |
| Couple Expenses | Implemented | Together and Date Planner open a private-by-default expense editor. The ledger supports corrections, 20 currencies, currency-specific precision, payer and category, grouped totals, filtering and CSV export through the Android document picker. A user can explicitly share an expense using a package or V3 synchronization. |
| Our Firsts | Implemented | Create a first meeting, date, trip or custom first with a date, photos and notes. Link an existing milestone, Memory or Journal entry and open it from the collection. Linked photos use the original record. Select a shared first for the Android widget. |
| Love Coupons | Implemented | Custom and bundled coupon drafts, optional expiry, request, withdrawal, consent, decline and archive. Supports image cards, encrypted requests and replies, local expiry reminders and two Android widget surfaces. |
| Love Languages and Partner Profile | Implemented | Private care details, reflection prompts, per-field sharing, encrypted file transfer and revocable V3 synchronization of eligible fields. Two-device acceptance remains. |
| Couple Passport | Implemented | Dates, place names, notes, up to eight photos, four stamp styles and linked Memories or Journal. Unique-country and visit counts come from saved visits. Text-only standalone visits support opt-in synchronization. The V3 matrix tracks cloud source and photo links. |
| Fortune Cookie | Implemented | Sixteen original bilingual messages, deterministic daily reveal, additional notes, saved favorites, Android sharing and reduced-motion support. Favorites are included in local encrypted backup. |
| Virtual Gifts | Implemented | Four original static illustrations, private drafts, optional messages and PNG card export. Gift recipients see imported cards or gifts synced after explicit publication. Offline transfer validates authorship and deduplicates imports. |
| Remaining supporting features | Open | Voice of Love, Wrapped, Challenges and Journeys, Wallpapers and Books remain separate V2 work items. |
| Widget Studio | Partial | Android has 15 native content designs with compact and expanded layouts. The gallery shows real saved previews and requests installation through the launcher. The Years, Months and Days widget was pinned and opened the counter on Android API 36. Catalog expansion, 50 distinct templates, saved design presets and further native acceptance remain. |
| Localization and accessibility | Partial | The new navigation, themes, planner catalog, Journal actions and native widget strings include Vietnamese. Existing contrast tests cover all palette foregrounds in both modes. Full copy review, text scaling and TalkBack coverage remain. |
| Offline exchange and billing | Partial | Journal content extends the authenticated file workflow. Private entries are eligible for full-device backup and excluded from partner transfer. Plus Lifetime remains the applicable optional purchase. Play signatures, product configuration and live license tests require external setup. |

## Data and privacy

- Journal and local date ideas use the existing encrypted `entries` table and stable UUID/revision lineage. The logical kinds are `journal` and `date_idea`. Journal uses `data.entryType` to distinguish subtypes, `date` for grouping, `createdAt` and `timeZone` metadata, and the existing `media` array for local attachment references. Drafts use the encrypted settings table. Existing rows and media stay at their original IDs and paths.
- Selective packages accept eligible shared Journal, Wishlist, Notes, Playlist, Expense, Firsts and Coupon records. A linked First includes its reference. Include the original eligible Memory or Journal entry in the same package to make its photos available on the receiving device. Coupons use the current record revision, with the recipient sending back a response and the issuer sharing the confirmation. Date ideas, the Date Jar and appearance preferences are local and can be restored from a device backup.
- Doodles store normalized coordinates and a local PNG preview. Package validation bounds path counts, coordinate ranges, colors and widths before records are applied. Journal links reuse existing attachment IDs and do not copy source originals. App lock remains a device-authentication UI gate. SQLite row payloads and backups have their existing encryption boundaries.
- No runtime image-generation calls, backend, cloud database, tracking SDK or paid runtime SDK were added. Transfer depends on explicit OS sharing or a user-selected file provider. Billing uses the existing native store integration, with developer fees and commissions separate from infrastructure.

## Android widget catalog

| Content | Local source |
| --- | --- |
| Days Together, Years/Months/Days and Anniversary Countdown | Civil relationship start date |
| Daily Check-in and Daily Question | Date-qualified local status |
| Calendar | Upcoming eligible occurrences |
| Love Ping | Composer shortcut |
| Memories | Shared totals, opt-in title or preview |
| Bucket List | Active goals |
| Tree and Galaxy | Local growth and shared-star summary |
| Couple Avatar | Opt-in names and local illustration |
| Our Firsts | Selected shared moment title and date |
| Love Coupon and Coupon Expiry | Selected shared coupon, state and expiry date |

The 15 Android content designs share two native size layouts. The count excludes color and size variants. iOS widget acceptance is deferred.

## Design, research and dependencies

- Semantic colors live in `lib/ui/design.dart`. Sweetheart Pop includes Candy Pink `#FF4D8D`, Tangerine `#FF8645`, Grape Purple `#9561F5`, Bubble Blue `#459EFF`, Fresh Mint `#2DCEA0` and Dark Plum `#38243D`. Saturated colors accent surfaces. Text and actions use separate contrast-checked roles.
- Fraunces and Plus Jakarta Sans remain bundled, with their SIL Open Font License files in `assets/fonts`. Existing Flutter, storage/crypto, picker/video, sharing, notifications and billing packages remain in the lockfile. This increment adds no packages. Android widgets use local XML, Kotlin and the existing Flutter method channel.
- The locally bundled Momo and Miri illustration was generated for Miyori. It depicts a peach bunny and cream bear in a scrapbook. [Asset inventory](art-direction.md)
- Research informed the placement of the Journal, daily question, date ideas and widgets. [Couple Joy](https://couplejoyapp.com/) · [Paired](https://www.paired.com/) · [Between](https://between.us/?lang=en)

Direct Dart package licenses were inspected in the installed versions recorded by `pubspec.lock`. Transitive notices remain available through Flutter's bundled license registry.

| License family | Direct packages |
| --- | --- |
| Apache 2.0 | `app_links`, `cryptography`, `flutter_timezone` |
| MIT | `archive`, `file_picker`, `geolocator`, `image`, `uuid` |
| BSD-style | `camera`, `flutter_local_notifications`, `flutter_secure_storage`, `image_picker`, `in_app_purchase`, `in_app_purchase_android`, `intl`, `local_auth`, `material_ui`, `path`, `path_provider`, `quick_actions`, `share_plus`, `sqflite`, `timezone`, `url_launcher`, `video_player`. The development packages `flutter_lints` and `sqflite_common_ffi` use BSD-style licenses as well. |

## Verification and release

See [verification results](verification.md) for the tests and build checks and [release setup](release.md) for run commands, signing and store configuration. Google Drive, Play purchase and restore, TalkBack, full camera and codec coverage, and more complete V2 functionality are release gates. iOS is planned for a later acceptance pass.
