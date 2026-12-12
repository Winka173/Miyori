# V2 Android implementation and acceptance

The V2 prompt extends the original Master Prompt, complete feature spec and platform spec. This matrix records local and file-transfer coverage. The [V3 matrix](v3-status.md) covers the newer architecture and premium requirements. The current app name is Miyori. Android is the current release target. See the [original acceptance matrix](features.md) for the earlier modules.

## V2 feature matrix

| Area | Status | Delivered and remaining work |
| --- | --- | --- |
| Navigation and Home | Partial | Five destinations with selected-tab restoration. Home offers Journal creation and persisted favorites. Photobooth, Love Ping and the original directory remain reachable. Full route polish and device-wide restoration acceptance remain. |
| Kẹo bông and Theme Studio | Partial | §10 was rewritten for Kẹo bông in December 2026. The shared components are built: candy cards, the candy button, ribbons, stickers, the candy number, the mesh backdrop, the flower hill, the floating tab bar and the painted chibi. Codex drew 5 full-body poses and 6 bust moods each for An and Minh. Runtime skin and outfit tint masks recolour them, and the vector chibi stays as the fallback. Full-body poses and three bust moods have hand-drawn 4-frame idle loops plus nine 12 fps action frames (breath, blink, wave, jump, heartbeat, laugh), and breathing runs in code at the display refresh rate. First run is a five-step onboarding: a hero welcome, your name, your chibi with the full wardrobe (and a Surprise me shuffle), your partner and the date you got together, then how you connect (cloud invite code, offline encrypted file, or later). The draft is saved at every step. A wardrobe in Couple avatars offers 24 outfit colours, 14 patterns, 112 hats, glasses and neck accessories that follow every animation frame, and 72 costumes in six groups. The picker opens on Everyday, which has 20 casual looks including a two-halves couple tee. The other groups are Outings (beach, four swimwear sets, surf, resort, mountain trek, camping, travel, festival and more), Sleep & home, Occasions, Around the world (traditional dress from 14 countries and regions) and Sports & jobs. Bundled fonts are Baloo 2, Nunito and Mali. Home, Journal, Together and Us use them, and every `Panel`, `Section`, `Empty` and `Scene` follows. Feature screens dropped the old tinted panels and webp scenes for candy tones and the chibi sky. The §10.7 motion kit (`lib/ui/motion.dart`) is wired in: lively chibis (blink, breathe, lean, hop), kinetic titles and ribbons, typed text, rolling counters, flying hearts, celebrations, the shutter flash and countdown, Polaroid develop, envelope, gift, capsule and cookie openings, flip cards, stamps, star pop-in, tree growth, tab icon moves and jelly page transitions. Offscreen tabs pause. Eight palettes remain in light and dark. Codex also painted the second art pass, listed in [art-direction-keobong.md](art-direction-keobong.md) §4.9:
- 36 feature icons (`CandyIcon` in feature grids, empty states and Home rows);
- 27 photo-strip and keepsake stickers that older builds show as the glyph;
- six sticker-framed print templates that fit any frame count;
- painted clouds and a flower hill in light mode;
- seven An and Minh vignettes for empty, offline and error states and the onboarding story cards;
- the four virtual gifts;
- a new app icon on Android (legacy and adaptive) and iOS.

Android widgets now use the Kẹo bông surface and colours, with a dark-mode set. The sky gradients stay code-drawn so they follow the palettes. Still to do: device profiling of the motion on modest phones, and more hair styles. |
| Our Journal | Implemented | Diary, Quick Moment, Mood Diary, Doodle, Voice Diary and Photo Scrapbook use one persistent record type. Includes private-by-default drafts, timeline, calendar, gallery, search, archive, trash, restoration and optional encrypted transfer. Filters combine entry type, mood, tags, flags, author and a date range and are remembered on the device. A page-turning book view reads a period one entry per page. One entry can be shared as an image card, a period exported as a PDF, and a Relationship Book PDF built from chosen chapters (Memories, Journal, Firsts, Passport visits, opened letters); private entries go in only when their owner ticks the option. Memories and Check-ins open linked entries. Scrapbook photos crop freely (drag the corners, edges or the whole crop, with screen-reader actions and a reset); the crop is a normalized rectangle in the layer, the original file is untouched, and older pages load without one. The Relationship Book lets each person arrange its pages per chapter (drag by the handle or Move up/Move down; new entries go at the end of their chapter, Date order restores the default) and choose a cover from six palette styles plus an optional photo from the book itself. The arrangement is a private `relationship_book` record kept in backups, never transferred; without one the book prints in date order with the classic cover. |
| Daily Questions | Partial | A bundled bank of 1,071 original bilingual questions in categories, with stable IDs. The first 31 keep their original IDs, so older answers still match. The question changes at local midnight. Users can skip, save favorites, browse the library by category, choose categories and answer together on one device. Cloud pairs use catalog version 2 (migration 0023). Audio answers remain. |
| Love Doodle and Voice of Love | Implemented | Doodle stores bounded editable strokes and an original 1440-pixel PNG, can draw over a photo from the gallery or Memories, and adds text and painted sticker layers that can be moved, resized and rotated. Undo/redo covers strokes, layers and the photo, and the PNG shares directly. Voice Diary entries and Voice of Love notes record up to three minutes of AAC audio with a level meter, pause/resume, discard and re-record, and play back with a waveform and seek bar. Voice Diary entries are private by default, go into encrypted backups but never into transfers or cloud sync, and show clear empty, recording, paused, saving and error states (permission denied or blocked with a Settings link, microphone busy, storage full; a failed save keeps the take for another try). The take logic is `VoiceTake` in `lib/core/voice.dart`, unit-tested, with widget tests at 1.3 text scale on 360 dp, reduced motion, screen-reader labels and old journal payloads. Recordings stay in app-private files and travel only in encrypted packages. Device acceptance of recording remains. |
| Date Planner and Date Jar | Implemented | 75 original bilingual ideas (the first 14 keep their ids) in nine categories with cost and duration filters, favorites, a local jar and draws, custom ideas, and links to Calendar, Bucket List, Expenses and Playlist. A custom idea can be shared and published, and the couple keeps a shared Date Jar in the cloud (migration 0024). |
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
| Love Wrapped, Challenges, Wallpapers and Books | Implemented | Love Wrapped recaps a month or year from on-device records as swipeable story cards with an optional title-free PNG export. Twelve challenges and six guided journeys (174 bilingual steps) track progress, streaks, pause, restart and set-aside, and travel in encrypted packages. Couple Wallpapers render five templates (day counter, flower hill with both chibis, dated photo, a two-phone matching pair and quotes) at the screen size, then share, save to the gallery or set as the wallpaper on Android. Relationship Books are listed under Our Journal. |
| Widget Studio | Partial | Android has 15 native content designs with compact and expanded layouts. The gallery shows real saved previews and requests installation through the launcher. Widget designs offer 28 named templates (23 that differ in layout, art, sticker or picture; the rest change colours or text size) over 10 palettes, two layout families, two background arts and six corner stickers, and can be saved as named presets. A style applies to every copy of a widget type and only adds privacy or compactness to the per-widget settings. The 50-template target, per-instance styles, lock-screen variants and native rendering checks on devices remain. |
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

- C4 adds Hero transitions from a shared photo thumbnail to its viewer and from the Together avatar to the partner profile. Reduce Motion disables both flights and keeps page and list loading skeletons still.
- C5 aligns page and action dock spacing with the shared layout and fixes compact Settings and Paywall overflows. Widget tests scroll Home, Together, Journal, Memories, Settings, Paywall and Inbox at 360 × 740 logical pixels and 1.3× text scaling in English and Vietnamese.
- Kẹo bông tokens and components live in `lib/ui/keobong.dart`. The theme and palettes are in `lib/ui/design.dart`. Strawberry `#DE4A74`, the candy gradient `#E4507A → #C73A61`, Ink `#4A2C33` and Cream `#FFF6F3` anchor the system. Fixed mint, butter, sky, lavender and rose tones color the cards. White text appears only on the candy gradient and the evening hero sky. The legacy `SweetheartPop` constants remain for older call sites.
- Fraunces and Plus Jakarta Sans remain bundled, with their SIL Open Font License files in `assets/fonts`. Existing Flutter, storage/crypto, picker/video, sharing, notifications and billing packages remain in the lockfile. This increment adds no packages. Android widgets use local XML, Kotlin and the existing Flutter method channel.
- The locally bundled Momo and Miri illustration was generated for Miyori. It depicts a peach bunny and cream bear in a scrapbook. [Asset inventory](art-direction.md)
- Research informed the placement of the Journal, daily question, date ideas and widgets. [Couple Joy](https://couplejoyapp.com/) · [Paired](https://www.paired.com/) · [Between](https://between.us/?lang=en)

Direct Dart package licenses were inspected in the installed versions recorded by `pubspec.lock`. Transitive notices remain available through Flutter's bundled license registry.

| License family | Direct packages |
| --- | --- |
| Apache 2.0 | `app_links`, `cryptography`, `flutter_timezone` |
| MIT | `archive`, `file_picker`, `geolocator`, `image`, `uuid` |
| BSD-style | `camera`, `flutter_local_notifications`, `flutter_secure_storage`, `image_picker`, `in_app_purchase`, `in_app_purchase_android`, `intl`, `local_auth`, `material_ui`, `path`, `path_provider`, `quick_actions`, `share_plus`, `sqflite`, `timezone`, `url_launcher`, `video_player`. The development packages `flutter_lints` and `sqflite_common_ffi` use BSD-style licenses as well. |

## Wave 3 cloud follow-ups

- **Avatar:** call sites now read `partnerAvatar(world)`, which prefers the partner's synced look.
- **Shared Memories and comments:** the memory detail page shows comments, the album page has cloud sharing, and Photobooth prints can be saved as memories.
- **Settings:** Notification settings replace the old quiet-hours tile, and Cloud space shows storage use and Encrypted space.

## Verification and release

See [verification results](verification.md) for the tests and build checks and [release setup](release.md) for run commands, signing and store configuration. Google Drive, Play purchase and restore, TalkBack, full camera and codec coverage, and more complete V2 functionality are release gates. iOS is planned for a later acceptance pass.
