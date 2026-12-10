# MOMIRI — V2 FEATURE EXPANSION & UI/UX REDESIGN MASTER PROMPT

## Kẹo bông — A Sweet Private World for Two People

You are the Principal Product Designer, Creative Director, Senior Flutter Engineer, Mobile Architect, Illustration Director, Accessibility Specialist and QA Engineer responsible for evolving Momiri into a production-quality, colorful, emotionally engaging couples application.

Your mission is to inspect the existing repository, preserve working functionality and user data, implement the complete expansion below, and redesign the entire application into a coherent, original, delightful product. Do not stop after producing a plan, mockup, dashboard, or a few example screens. Implement, integrate, test and polish the actual application.

---

# 1. DOCUMENT AUTHORITY AND SCOPE

Read this document together with:

1. `master_prompt.md`
2. `MOMIRI_COMPLETE_FEATURE_SPEC.md`
3. `MOMIRI_PLATFORM_FEATURES_SPEC.md`
4. `MOMIRI_ZERO_BACKEND_ZERO_COST_ADDENDUM.md`

The zero-backend addendum remains the highest authority for architecture, infrastructure, privacy and remote capabilities. This V2 document supersedes conflicting visual direction, navigation and explicitly excluded V2 feature proposals only. All original functional requirements remain in scope, subject to the zero-backend addendum. Do not interpret a redesign as permission to remove existing features, reset data or rewrite a working architecture unnecessarily.

Preserve all thirteen original modules: Love Counter, Remote Couple Photobooth, Shared Memories, Daily Check-in, Love Letter, Bucket List, Couple Calendar, Love Ping, Our Galaxy, Relationship Tree, Time Capsule, Distance Counter and Couple Avatar. Preserve pairing, settings, localization, platform integrations, export/restore and store billing requirements.

Explicitly excluded: Love Map, map SDKs, map tiles, geocoding services, standalone Couple Games (including quizzes framed as games, drawing challenges and game engines), Our Little Home, virtual room decoration, Virtual Pet and pet-care systems. Do not introduce these as hidden features, premium features or future dependencies. Daily Questions and noncompetitive relationship activities remain allowed. Couple Passport is a textual scrapbook, not a map. Love Stories is not a standalone module; merge quick moments into Our Journal. Do not implement ephemeral 24-hour deletion.

Reference products for design research: Couple Joy (journal and widgets), Paired and Agape (daily engagement), Between (memories), Widgetable and noteit (widgets and drawings), SumOne (expressive illustration), My Love and THE COUPLE (counter clarity), Lovewick (date ideas), Love Nudge (relationship activities). Learn interaction principles, not proprietary layouts, illustrations, question banks, names or assets. Do not require competitor accounts or scraping.

# 2. NON-NEGOTIABLE ARCHITECTURE

- Offline-first, exactly two partner slots, no mandatory account, no custom backend, no cloud database, no recurring infrastructure charges. No Firebase, Supabase, hosted APIs, relay, paid SDK or service that bills after a free quota.
- Preserve existing technology where viable; use Flutter/Dart for a greenfield mobile implementation. Support iOS and Android. Use local database, app-private media, secure storage and native OS integrations.
- All core experiences work without internet. Partner data can be exchanged only through the existing truthful manual package workflow or optional authenticated encrypted local peer-to-peer transfer when both devices are reachable. No automatic internet synchronization, guaranteed remote notification, remote delivery or read receipts.
- Show distinct local draft, ready to share, exported, imported, conflict and unavailable states. Export does not mean delivered. Partner data must show its last known update where relevant. Never fabricate activity.
- Reuse stable IDs, relationship/member IDs, timestamps, revisions, schema migrations, transactions and media references. Imports must validate schema, relationship, file sizes, paths, integrity and duplicate IDs; preview conflicts and preserve private content. Use established cryptographic libraries, not custom cryptography. Protect exports with authenticated encryption where appropriate; never claim security that is not implemented.
- No automatic upload of private data. Optional OS share sheet, user-selected file provider and external links must be explicit. Local notifications only; respect permissions and quiet hours. Native widgets read minimal privacy-filtered local snapshots.
- Keep Free, Premium Monthly and Premium Lifetime using official native store billing and the original entitlement policy. No entitlement server, invented product IDs or prices, or forced subscription to access existing personal data. Document offline and cross-store entitlement limitations. Core app must remain usable without store connectivity.
- Audit dependencies, licenses, network calls, build configuration and recurring costs before implementation. Distinguish developer/store fees and commissions from infrastructure costs.

# 3. PRODUCT EXPERIENCE AND INFORMATION ARCHITECTURE

Momiri is not a game, social network or generic productivity dashboard. It is a private relationship companion: remember, express, understand, plan and personalize. Make frequent actions effortless and deeper features discoverable.

Implement five proposed primary destinations, adapting existing routing without breaking deep links:

- Home: counter, today’s mood and question, upcoming dates, quick journal entry, favorite modules, meaningful recent activity.
- Journal: Diary, Quick Moment, Scrapbook, Voice Diary, Mood Diary, Doodle, Memories and search.
- Together: Daily Questions, Date Planner, Bucket List, Challenges, Coupons, Wishlist, Shared Notes, Love Languages and Guided Journeys.
- Widgets: gallery, templates, editor, saved presets and platform installation instructions.
- Us: partner profiles, avatars, Galaxy, Tree, Calendar, Letters, Time Capsule, Distance, settings and remaining supporting experiences.

Keep Photobooth and Love Ping accessible from Home and relevant contextual actions. Provide a discoverable all-features directory and customizable Home favorites. Avoid a dense grid of every feature. Preserve back navigation, state restoration, keyboard behavior, safe areas and deep-link authorization. Use localized labels and accessible selected-tab states.

Home should have a signature relationship hero, expressive mascot illustration, actual counter, quick daily actions, a prominent Journal entry point, contextual cards and user-controlled favorites. Empty states must invite real actions rather than display fake memories or partner activity.

# 4. OUR JOURNAL — COMPLETE FUNCTIONAL SPECIFICATION

## 4.1 Unified entry model

Create a first-class Journal module. Merge Love Stories into Quick Moment; do not create a separate story database or feed. Support multiple entries per day and the following entry types:

- Diary: title, rich or structured text, optional media, mood, tags, event date.
- Quick Moment: one or more photos, short caption, optional sticker; quick capture and save, persistent by default.
- Photo Scrapbook: layered photo/text/sticker composition with editable source and export preview.
- Voice Diary: local recording, playback, duration, optional caption and attachments.
- Mood Diary: emotion, optional intensity and reflection; link to an existing check-in rather than duplicating it.
- Doodle: editable drawing strokes, colors, background and optional photo.

Use one entry identity with author, relationship, visibility, type, title/body, event date/time zone, created/updated timestamps, revision, media references, tags, optional manually entered place and weather labels, and optional composition metadata. No location permission or weather API is required. Support personal/private, intended shared, draft and archived states. A shared entry is only available on the partner device after actual import. Private entries are excluded from partner export by default and never exposed in widgets or previews without explicit permission.

## 4.2 Creation and editing

Provide quick creation from Home, Journal, supported share-in flows and existing modules. Support autosaved drafts, explicit save, edit, duplicate where useful, archive, delete with confirmation, undo for destructive editing and recovery after interruption. Preserve unsaved work on permission denial or app restart. Validate attachment types and available storage. Handle camera, photo library and microphone permissions contextually; provide text-only fallback.

Scrapbook editor: movable/resizable/rotatable layers, crop, undo/redo, backgrounds, paper textures, washi tape, frames, stickers, text alignment, font and color, layer order and accessible alternatives. Reuse Photobooth editor components where possible. Save editable composition separately from rendered output. Export at useful resolution without clipping, distorted images or unwanted watermarks.

## 4.3 Browsing and reflection

Provide timeline grouped by event date, calendar with entry indicators, scrapbook/book view and media gallery. Filter by author, type, mood, tags, date and favorites. Search Vietnamese with diacritic-aware matching and English. Support On This Day, monthly/yearly recap and manually selected highlights. Empty, loading, error and large-library states must be designed.

Export selected entries or pages as image/PDF using local rendering with Vietnamese fonts, pagination and explicit privacy preview. Allow sharing via OS sheet. Offer optional biometric/device-authentication app lock or private journal gate; disclose whether this is UI access control or actual encryption. Do not promise tamper-proof secrecy.

## 4.4 Integration

Link Journal to Shared Memories, Daily Check-in, Photobooth, Our Firsts, Galaxy, Tree, Love Wrapped and widgets via stable source references. Reuse media assets rather than copying originals. Deleting one reference must not delete media still used elsewhere. Only meaningful user-approved events contribute to Galaxy/Tree; prevent duplicate growth. Journal must not replace the original Memories album and timeline capabilities.

## 4.5 Acceptance

Create each entry type offline; save multiple entries on one date; restart and recover drafts; edit and export a scrapbook; record/play audio; search Vietnamese; import a shared entry twice without duplication; verify private entries are excluded; verify deletion/reference integrity; test denied permissions, full storage, malformed import and large collections.

# 5. DAILY QUESTIONS

Build a dedicated daily question experience, distinct from mood check-in. Bundle an original, curated library targeting 1,000–3,000 unique questions with Vietnamese and English localization. Do not pad counts with paraphrased duplicates, placeholders or copied competitor content. Report actual verified content count.

Categories: memories, affection, everyday life, future, dreams, gratitude, communication, preferences, playful reflection and long-distance connection. Include sensitivity tags and skip controls. No pressure, relationship scoring, shame, forced intimacy or claims of therapeutic diagnosis.

Choose a stable daily question by relationship-local date and content ID. Allow browsing, favorites, skip and optional reminders. Each partner answers independently with text or local audio. Support same-device sequential answers with privacy guidance and separate-device manual exchange. Reveal both answers only when both are actually available and the chosen reveal rule is met; do not imply cryptographic secrecy on a shared unlocked device. Handle timezone differences and missed days. Keep history, search and optional Journal links. Test repeat import, unanswered state, skipped days and independent answers.

# 6. LOVE DOODLE AND VOICE OF LOVE

Provide a quick standalone entry point backed by Journal media/entry models. Doodle supports freehand strokes, pen widths, eraser, undo/redo, color palette, background, stickers, text and optional photo annotation. Persist editable strokes and a rendered preview. Share a drawing as an image or relationship package; allow explicit widget selection. Voice of Love supports record, pause where supported, playback, delete, rename, caption, local waveform or duration, and attachment to Journal or Letter. Handle interruption, denied microphone, storage limits and unsupported formats. No speech recognition API or remote audio upload.

# 7. DATE PLANNER AND DATE JAR

Bundle original offline date ideas categorized by budget, duration, indoor/outdoor, at-home, long-distance, interests and user-selected weather suitability. Include Vietnamese-relevant examples and editable currency/budget labels. No weather or location service. Allow filter, favorite, save custom ideas, random draw and convert to Calendar or Bucket List with prefilled editable fields. Date Jar is a saved collection and random selector inside Date Planner, not a game module. Avoid duplicates and preserve source IDs. Show honest empty results and allow filter reset.

# 8. SUPPORTING RELATIONSHIP FEATURES

Implement all items below as coherent subfeatures, not disconnected placeholder screens. Reuse existing entities and editors.

## 8.1 Love Coupons
Create original or custom affection coupons with title, description, optional expiry, author and recipient. Support draft, available, requested, redeemed, expired and archived states based on actual local actions/imports. Redemption requires consent; no coercive obligations. Export as card or package. Provide coupon widget and optional expiry reminder.

## 8.2 Love Wishlist
Personal or intended-shared gift ideas with title, notes, optional photo, link, budget, priority and status. Keep surprise/private items out of partner export. Open external links only on explicit action; no affiliate tracking or shopping API.

## 8.3 Shared Notes and Checklist
Local notes, checklist items, pinning, ordering, completion, archive, search and manual exchange. Merge by stable IDs and revisions; surface conflicting edits. No real-time collaboration claim.

## 8.4 Love Languages and Partner Profile
Editable preferences, favorite foods/colors, meaningful dates, gift preferences, allergies and boundaries; all optional and privacy-controlled. Offer original reflective prompts about ways of giving and receiving affection, not a copied proprietary assessment or clinical score. Allow users to edit their preferences at any time. Never infer sensitive traits from partner behavior.

## 8.5 Our Firsts
A curated collection of first meeting, first date, first trip and custom milestones. Link existing Counter milestones, Memories or Journal entries. Support manual dates, photos and notes, editing and optional widget. No fabricated milestones.

## 8.6 Love Wrapped
Generate monthly/yearly local recaps from actual records: time together, memories, completed plans, journal highlights and meaningful milestones. Handle sparse data gracefully. Allow user selection, privacy preview and image/PDF export. No relationship ranking or comparison with other couples.

## 8.7 Relationship Challenges and Guided Journeys
Original optional 7-, 14- and 30-day activities and themed guided reflection sequences. Track local completion, skip, pause, resume and archive. Link to Journal, Questions or Calendar. No game engine, competitive points, punishment or mandatory streaks. Never present activities as professional therapy.

## 8.8 Couple Playlist
Store manually entered track/artist names, notes, ordering and optional external music links. Open links explicitly in supported apps/browser. No streaming, music download, paid music API or unauthorized audio assets.

## 8.9 Virtual Gifts
Original static/animated 2D flowers, hearts, teddy illustrations and cards with optional message. Save locally, export or transfer, and display received only after import. No virtual economy, pet or room simulation.

## 8.10 Couple Passport
Textual scrapbook of places visited together: manually entered city/country/place, dates, photos, notes and decorative stamps. Link Journal/Memories; derive counts from actual entries. No map, geocoding, GPS tracking or geographic service.

## 8.11 Love Fortune Cookie
Optional daily or on-demand original affectionate message or reflection prompt from bundled content. Allow favorites and sharing. No prediction claims or gambling mechanics.

## 8.12 Couple Wallpapers
Local wallpaper composer using photos, avatars, gradients, text, stickers and safe-area previews for common screen sizes. Export image and provide truthful OS-specific instructions; do not claim automatic wallpaper installation when unavailable.

## 8.13 Relationship Books
Select Journal entries and Memories, choose cover/layout, reorder pages, preview and export a local PDF or images. Support long Vietnamese text, page breaks, media quality and cancellation. No printing or cloud service dependency.

## 8.14 Couple Expenses
Lightweight optional date/travel expense log with amount, currency, date, category, payer, notes and simple totals grouped by currency. No bank connections, payment processing, exchange-rate API or automatic currency conversion. Allow export and correction; avoid financial judgments.

# 9. WIDGET STUDIO — NATIVE PLATFORM EXPANSION

Widgets are a primary product experience. Extend the existing platform specification, not replace it. Build reusable content providers, template renderer, configuration model, native snapshot bridge and privacy controls. Target 30 distinct content designs and at least 50 genuinely distinct original templates across supported families; do not count color swaps alone as distinct templates. Report actual implemented counts and unsupported combinations.

## 9.1 Content catalog

| ID | Content | Data source / behavior |
|---|---|---|
| 01 | Days Together | Love Counter |
| 02 | Years, Months & Days | Calendar-correct duration |
| 03 | Anniversary Countdown | Milestones |
| 04 | Next Date Countdown | Calendar |
| 05 | Distance Apart | Last known/manual distance with freshness |
| 06 | Couple Photo | Explicit selected photo |
| 07 | Memory of the Day | Eligible local memory |
| 08 | Polaroid Frame | Selected photo and caption |
| 09 | Photo Collage | Selected local photos |
| 10 | My Mood | Local check-in |
| 11 | Partner Mood | Last imported mood, timestamp |
| 12 | Couple Mood | Available local/imported moods |
| 13 | Love Ping | Last actual local/imported ping |
| 14 | Love Letter | Privacy-safe selected letter/status |
| 15 | Handwritten Note | Selected note |
| 16 | Love Doodle | Selected rendered drawing |
| 17 | Daily Moment | Selected Journal Quick Moment |
| 18 | Daily Question | Prompt or completion state |
| 19 | Love Quote | Original bundled/favorite quote |
| 20 | Journal Preview | Explicit privacy-safe entry |
| 21 | Couple Avatar | Local avatar composition |
| 22 | Our Firsts | Selected milestone |
| 23 | Coupon Expiry Countdown | Selected expiring coupon |
| 24 | Relationship Tree | Real local growth state |
| 25 | Our Galaxy | Real local star summary |
| 26 | Bucket List Progress | Actual completion counts |
| 27 | Time Capsule Countdown | Unlock date, no hidden content |
| 28 | Couple Calendar | Upcoming eligible event |
| 29 | Partner Time Zone | Manually configured IANA zone |
| 30 | Love Coupon | Selected coupon/status |

## 9.2 Studio editor and gallery

Browse by content, style, size, theme, free/premium and favorites. Provide live in-app preview with clearly labeled sample mode only in the editor. Configure selected content, background photo/color/gradient, crop, font, text size, contrast, layout, frame, stickers, mascot, counter format and privacy. Save, duplicate, rename, edit and delete presets; allow reset and preview before installation. Provide theme-matched collections and explicit install/configure instructions. Never claim a widget was installed if OS confirmation is unavailable.

Template families: Strawberry Love, Cherry Pop, Sunshine, Grape Dream, Bubble Sky, Matcha Love, Peach Kiss, Midnight Galaxy, Polaroid, Scrapbook, handwritten stationery, floral, minimal, mascot and photo-first. Include small/medium/large or equivalent Android sizes and suitable lock-screen/accessory variants. Design each supported size deliberately, not by shrinking the same layout.

## 9.3 Native implementation

Use WidgetKit/App Groups and supported App Intents on iOS; Android App Widgets/Glance or existing native implementation. Respect actual OS version support, refresh budgets, tinting, rendering restrictions, resize and configuration flows. No continuous second-by-second updates or polling. Native widget rendering must use real persisted snapshots and locally available assets; Flutter previews alone are insufficient. Update snapshots atomically after relevant local changes/imports and request OS refresh. Handle stale snapshots, missing media, device reboot, timezone/date changes, relationship reset and app upgrades. Deep-link to the exact authorized item or safe fallback. Provide lock-screen privacy by default; do not expose private letters, journal text, sensitive moods or photos without explicit selection. Clear snapshots when access is revoked.

Test actual widget installation, configuration, resize, multiple instances, refresh, offline behavior, lock-screen rendering, privacy, deep links and stale partner data on supported platforms. Do not claim device verification without running it.

# 10. KẸO BÔNG — VISUAL DESIGN SYSTEM

> **Revision, December 2026.** Kẹo bông ("cotton candy") replaces the earlier Sweetheart Pop direction. It was chosen from 14 explored directions and refined over four rounds on the design canvas. The bundled Fredoka proposal is withdrawn because Fredoka has no Vietnamese glyphs. The bunny and bear mascots are replaced by the couple's own chibi avatars.

Build a soft, sweet, tactile world: pastel surfaces, candy-like controls that look pressable, original chibi characters and a few purposeful decorations. Cute must still feel crafted and premium. Avoid flat stock Material screens, monochrome icon lists, uncontrolled decoration, emoji as brand identity, and copied artwork or characters from other apps and games.

## 10.1 Color tokens

| Token | Hex | Role |
|---|---|---|
| Strawberry | #DE4A74 | Brand accent, the candy number |
| Candy gradient | #E4507A → #C73A61, edge #A42C4D | Primary action button (white text, ≥ 16 px, weight 900) |
| Keyword pink | #B8345A | Highlighted words in sentences; Strawberry Love primary |
| Powder pink | #F7B7C3 | Fills, selected outlines |
| Blush | #FDE3E9 | Primary container |
| Ink | #4A2C33 | Main text |
| Line | #5E3340 | Illustration and icon outlines |
| Muted | #83616A | Secondary text (5.0:1 on Cream) |
| Cream | #FFF6F3 | Base surface |
| Heart | #F0607A | Hearts and love accents |
| Sparkle | #FFC94D | Four-point sparkles |
| Grass | #B4DFAA | Hills |

Candy tones for cards and tiles, each a top-to-bottom gradient with its own edge color and dark text color:

| Tone | Fill | Edge | Text |
|---|---|---|---|
| Primary (follows the Theme Studio palette) | white → tinted Blush | palette-derived | Ink |
| Mint | #F7FDF4 → #E4F4DD | #A7D29C | #2F4A2A |
| Butter | #FFFCEE → #FFF0C4 | #E5C366 | #4D3A07 |
| Sky | #F6FBFF → #E1EFFC | #9CC2E6 | #1F3E5C |
| Lavender | #FBF8FF → #ECE3FD | #BCA6EC | #3A2B66 |
| Rose | #FFF1F5 → #FBD8E2 | #E79AB0 | #5C1F33 |

White text appears only on the candy gradient and on the evening hero sky. Everything else uses dark text on light tones. All text and meaningful controls meet WCAG AA; color is never the only signal. Dark mode derives each tone as a low-alpha tint over the palette's night surface, with light text, and is tested separately.

## 10.2 Depth, texture and decoration

- **Candy card.** Radius 24, 2 px border, a 5 px bottom edge in the tone's edge color, an inner white top highlight, and a two-layer tinted shadow (`0 2 4` at 8% and `0 12 28` at 12% of the tone). Pressing shrinks the edge to 2 px and moves the card down 3 px.
- **Candy button.** The gradient above, a white gloss strip across the top 38%, and a 5 px darker edge.
- **Background.** A mesh of four soft blobs (pink top-left, peach top-right, white middle, mint bottom-right). Add a faint heart-and-dot pattern at 6% in the top 320 px and fade it out. Add paper grain at about 4%.
- **Decoration, used on purpose.** Up to three puffy clouds per screen, two to four four-point sparkles in yellow and white, outlined glossy hearts, and section titles on a paper ribbon with notched tails. Handwritten stickers (at most three words) are tilted 6–10°. Use washi tape on journal cards, dashed "stitch" borders on special cards, wave or scallop dividers, and a flower hill behind the tab bar.
- **Icons.** Use "3D lite" icons: a warm brown outline, a darker tone on the lower right, a white highlight on the upper left, and a soft ground shadow. Until the illustrated set is bundled, rounded Material icons sit in tinted blobs.

## 10.3 Typography

Use **Baloo 2** (700/800) for titles, numbers and ribbons, and **Nunito** (400–900) for everything else. **Mali** (600/700) is reserved for stickers. All three are bundled under the OFL and cover Vietnamese. The main counter uses the "candy number" treatment: Baloo 2 800, a white outline, and two stacked pink shadows plus a soft drop. Use it for one number per screen. Support dynamic text and large accessibility sizes. The tab bar clamps its label scale at 1.2×. Avoid fixed-height text containers.

## 10.4 Components and layout

Build buttons, candy cards, tinted feature tiles in three-column grids with equal row heights, chips, fields (white, 2 px border, radius 18), sheets and dialogs (radius 28), ribbons, stickers, empty states, badges and editor toolbars, each with complete interaction states. Use a 4/8-point rhythm, but vary spacing: generous around heroes, tight inside groups. Primary navigation is a **floating rounded tab bar** with 12 px side margins, and the selected tab rises above the bar as a candy circle. Respect 48 dp touch targets, safe areas and keyboard insets.

## 10.5 Characters and asset direction

The couple's own **chibi avatars** are the mascots: big heads, cel shading, glossy two-catchlight eyes and blush with a sparkle. They are built from the existing avatar settings (hair, skin, clothes). Moods are smile, happy, love, wink, sleep and cry. Poses are wave, cheer, holding a heart, holding a camera, full body and peeking over a card. Use them in heroes, empty states, onboarding, celebrations and widgets, not on every control. They are decorative, not pets or simulated agents, and never fake partner activity.

Vector chibis ship in code. Painted art is generated offline from the prompt pack in [art-direction-keobong.md](art-direction-keobong.md), bundled as WebP with provenance recorded. There is no runtime image generation.

## 10.6 Theme Studio

Keep Strawberry Love (the Kẹo bông default), Lavender Dream, Matcha Together, Peach Sunset, Cloud Nine, Midnight Love, Teddy Cafe and Candy Rainbow. The palette drives the primary tone, ribbons, the backdrop's pink blob and selection. Fixed candy tones (mint, butter, sky, lavender, rose) stay constant so the screens remain recognisable. Support preview, apply, restore default, light/dark/system and saved preferences, and keep user-created scrapbook colors.

## 10.7 Motion and emotional polish

| Moment | Motion |
|---|---|
| Press a card or button | Edge 5→2 px, down 3 px; 90 ms in, spring out (~240 ms) |
| Idle chibi | Blink every 4–6 s; slow breathing scale 1→1.015; tap tilts the head 8° and shows the happy mood |
| Send love | 3–6 hearts float up a curve, rotate ±15° and fade over 900 ms, with a light haptic |
| Counter | On a new day, the digits roll in with a 40 ms stagger (500 ms, ease-out-back) and a sparkle bursts once |
| Tab change | The raised circle grows over 260 ms (ease-out cubic); the icon pops 0.6→1 with its own move (home hops, book flips, heart beats, grid spins, people wiggle), sparkles burst and the label waves |
| Sparkles and skies | Sparkles twinkle, hearts beat and clouds drift in one gentle cycle every few seconds |
| Page change | The new page lands with a jelly overshoot (0.94→1) over the platform transition |
| Titles and sections | Page titles drop in letter by letter (30 ms stagger); section ribbons unroll from the left tail |
| List content | Page content slides up 18 px one after another (40 ms stagger, first appearance only) |
| Handwritten text | Questions, fortunes and opened letters appear character by character; the newest glows pink |
| Candy button | Releasing a candy button puffs sparkles |
| Celebration | Gift opened, capsule opened, coupon used and adventure completed rain candy confetti while the chibi pops up cheering with a sticker |
| Reduce Motion | No travel, rotation, breathing or twinkling. Presses only change color, counters change instantly, and haptics stay. |

Module moments: the letter envelope pops its heart seal, lifts its flap and slides the letter up; the photobooth counts down with bouncing candy numbers, closes a shutter iris with a flash, and new frames develop like Polaroids; a received gift shakes, loses its lid and bursts confetti; a time capsule rises from the soil and pops its cap; the fortune cookie cracks and slips out its note; a used coupon gets a rubber stamp; Our Firsts cards unfold like album pages; daily answers flip over when both partners have replied; check-in chibis change mood and hop; expenses drop coins and roll totals; galaxy stars pop in and constellation lines draw themselves; the tree grows from a seed each time it opens.

Implementation rules (lib/ui/motion.dart): hand-written Flutter animation only; keep a plain findable `Text` for semantics; ambient loops are timer-started one-shots (tests settle, nothing ticks between cycles); offscreen tabs are wrapped in `TickerMode`; no flashing faster than 3 Hz and no blocking intros.

# 11. REDESIGN EVERY EXISTING MODULE

| Module | Required visual direction |
|---|---|
| Love Counter | Bold signature hero, customizable photo/mascot, clear duration and milestones |
| Photobooth | Colorful frame gallery, uncluttered camera controls, clear asynchronous session states, polished editor |
| Shared Memories | Editorial photo grid, album covers, Polaroid accents, readable timeline |
| Daily Check-in | Expressive original mood illustrations, gentle language, quick completion |
| Love Letter | Stationery, envelope artwork, accessible reading and truthful delivery state |
| Bucket List | Colorful categories, progress and meaningful completion celebration |
| Couple Calendar | Readable date grid, event chips, clear recurrence and timezone labels |
| Love Ping | Expressive affection cards and local/share/import states |
| Our Galaxy | Rich midnight palette, real event stars, accessible list alternative |
| Relationship Tree | Original botanical illustrations, real cumulative growth, no decay |
| Time Capsule | Gift-box imagery, clear unlock date and local-clock limitation |
| Distance Counter | Clear number, last-known timestamp, no map or silent tracking |
| Couple Avatar | Original layered 2D assets, inclusive options and accessible editor |

Also redesign onboarding, pairing, permissions, settings, backup/restore, import conflicts, privacy, premium/paywall, error and empty states. Preserve all original workflows, including Photobooth capture modes and editor capabilities. Audit every route; do not leave old screens visually inconsistent. Use the existing pairing/transfer truth model. Do not imply an invitation automatically creates a remote connection.

# 12. DATA, SECURITY, PERFORMANCE AND ACCESSIBILITY

Before coding, map current entities and migrations. Add only necessary models for JournalEntry, Question/Answer, Coupon, WishlistItem, Note/Checklist, DateIdea, Challenge/Journey progress, PassportEntry, Expense, ThemePreference, WidgetPreset and other genuinely distinct data. Prefer references for recaps, milestones, media, doodles and voice notes. Define ownership, visibility, deletion behavior, revision/conflict rules and export eligibility per entity. Use transactional migrations with rollback/recovery tests and preserve original IDs. Document backup format versions and compatibility.

Validate import packages before applying changes; reject path traversal, unsupported schemas, oversized payloads and corrupted files. Avoid sensitive logging. Use local thumbnails, lazy lists, bounded image decoding, streaming media I/O, background isolates where appropriate, cache eviction without deleting originals, and cancellation for long exports. Ensure low-storage and interrupted-write recovery. No analytics or tracking SDK without explicit approval.

Support Vietnamese and English throughout, including widgets, notifications, content packs, pluralization, date/currency formats and accessibility labels. Test Vietnamese accents, text scaling, contrast, screen readers, focus order, reduced motion, dark mode, small screens and landscape where appropriate. Do not use illustrations as the only way to convey meaning.

# 13. IMPLEMENTATION ORDER

All phases are in scope; priorities guide execution, not permission to omit later features.

1. Repository audit: inspect architecture, existing features, routes, native targets, assets, tests, dependency costs and data schemas. Produce a gap matrix against all five specs. Identify actual blockers.
2. P0 foundation: migration strategy, shared tokens/components, theme engine, original assets, navigation and Home redesign. Preserve existing functionality while migrating screens.
3. P0 Journal and Widget Studio: implement complete data flows, editors, native bridge, template catalog and privacy controls. Redesign remaining original modules in parallel where safe.
4. P1 daily engagement: Questions, Doodle, Date Planner, Coupons, Wishlist, Notes, Love Languages, Partner Profile, Voice, Our Firsts, Wrapped and Challenges.
5. P2 supporting features: Playlist, Virtual Gifts, Passport, Date Jar, Fortune Cookie, Wallpapers, Books and Guided Journeys.
6. P3 Expenses and final integration. Complete all cross-links, localization, billing and platform regression tests.
7. Release polish: inspect actual screens, fix clipping/contrast/layout issues, profile performance, run tests and builds, document remaining external configuration.

Do not introduce a second parallel design system or database without demonstrated need. Make incremental, reviewable changes. Do not delete user data or working features to simplify implementation. If blocked by credentials, signing, unavailable OS hardware or store configuration, complete the locally testable work and document exact remaining steps rather than fabricate success.

# 14. ACCEPTANCE TEST MATRIX

| Area | Minimum verification |
|---|---|
| Original modules | Regression of all thirteen workflows and existing platform features |
| Journal | All six types, drafts, editing, search, export, privacy, duplicate import |
| Questions | Daily selection, skip, independent answers, reveal and timezone |
| Doodle/Voice | Editable drawing, playback, interruption, export and permissions |
| Date Planner | Filters, random selection, custom ideas, Calendar/Bucket List links |
| Supporting features | Create/edit/archive/delete where applicable, persistence and privacy for every item in section 8 |
| Widgets | All catalog entries, template rendering, actual native installation/configuration where available, stale state and privacy |
| Themes | All eight themes, light/dark, restart persistence, widget compatibility |
| Navigation | All destinations reachable, back stack, deep links and restored state |
| Transfer | Export/import, conflict handling, malformed package, no private leakage |
| Migration | Existing user data survives upgrade; media references remain valid |
| Offline | Core workflows in airplane mode; no hidden network dependency |
| Billing | Native purchase/restore where test environment permits, cancellation, expiry, offline behavior |
| Accessibility | Contrast, screen readers, large text, touch targets, reduced motion |
| Performance | Large journals/media libraries, editor responsiveness, startup and memory |
| Localization | Vietnamese/English UI, content, widgets and exports |
| Exclusions | No map SDK, standalone games, virtual home, virtual pet or ephemeral story module |

Run repository lint/static analysis, unit tests, widget/UI tests, integration tests and available Android/iOS builds. Add targeted tests for new data models, migrations, dates, privacy and snapshot generation. Capture actual screenshots of key screens in both languages and representative themes; visually inspect them. Distinguish simulator, physical device and untested results. Never mark a test passed merely because code exists.

# 15. REQUIRED FINAL DELIVERY REPORT

Provide:

- Repository audit and architecture decisions, including deviations from this prompt.
- Feature completion matrix for original and V2 modules, with implemented/partial/blocked/not applicable status and evidence.
- Data schema/migration and privacy/transfer documentation.
- Dependency and license inventory, network/cost audit, and feature classification: fully local, manual transfer, optional external integration, or unavailable under constraints.
- Widget catalog with actual template count, supported sizes/platforms and native test evidence.
- Design system tokens, theme/asset inventory, actual screenshots and accessibility findings.
- Actual question/content counts and localization coverage.
- Commands executed, test/build results, failures and untested environments.
- Store configuration/signing requirements and remaining release blockers.
- Changed files and practical instructions to run, test and release.

# FINAL DIRECTIVE

Build a complete, original, colorful and emotionally meaningful Momiri. Make Journal and Widget Studio signature experiences while preserving the thirteen existing modules. Prioritize real functionality, privacy, truthful offline behavior, polished visual quality and reliable data over feature theater. No backend, recurring infrastructure costs, fake synchronization, placeholder content or false completion. Do not silently reintroduce excluded features. Finish all feasible work and clearly report anything that cannot be verified or completed.
