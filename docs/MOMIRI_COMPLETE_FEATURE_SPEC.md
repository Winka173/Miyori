# MOMIRI --- COMPLETE FEATURE SPECIFICATION & IMPLEMENTATION MASTER PROMPT

## Product-wide functional requirements for Codex

**Document purpose:** This is the detailed functional specification for
the complete Momiri couples app. It supplements the existing Momiri
Master Prompt. The existing Master Prompt remains authoritative for the
overall product vision, technology constraints, architecture principles,
monetization policy, and release expectations. This document expands the
actual behavior and completeness requirements of every selected feature.

**Instruction to Codex:** Read this entire document before
implementation. Do not implement only the first module. Every module
below is in scope. Do not silently omit, downgrade, replace, or fake a
capability. If a capability depends on a platform permission, device
capability, operating-system limitation, or a real-time service,
implement the best truthful supported experience, explain the limitation
in the UI where necessary, and document any required configuration.
Never display fake partner activity, fake synchronization, fake
distance, fake camera capture, fake delivery, or fake purchase state.

------------------------------------------------------------------------

# 1. PRODUCT-WIDE RULES

## 1.1 Product definition

Momiri is a private shared digital world for exactly two romantic
partners. The app should feel like a living space belonging to the two
people: a place to preserve memories, express affection, plan
experiences, communicate through thoughtful asynchronous interactions,
and see the relationship evolve.

It is not merely: - A relationship-duration counter. - A generic chat
application. - A social network. - A photo gallery with a romantic
theme. - A collection of disconnected mini-tools.

All modules should contribute to one coherent shared relationship space.

## 1.2 Exactly-two-person relationship model

-   A relationship contains exactly two member slots: Partner A and
    Partner B.
-   A user may create a private space and invite one partner.
-   A relationship must not become a group, family, or multi-person
    workspace.
-   Each member has their own account identity, profile, avatar,
    preferences, permissions, and device sessions.
-   Clearly distinguish the current user from their partner throughout
    the UI.
-   Never expose private data from one relationship to another.
-   A user must be able to leave a relationship, unlink a partner, and
    understand what happens to shared content before confirming.
-   Handle invite expiration, revoked invites, already-used invites,
    wrong-account acceptance, deleted accounts, and a partner who is
    already linked elsewhere.
-   Pairing must require an explicit acceptance by the invited partner.
    Do not pair automatically just because someone opens a link.
-   Provide a clear recovery/re-pairing flow that does not accidentally
    merge two unrelated relationship spaces.

## 1.3 Consistent relationship data

Every shared object should have, where appropriate: - Stable unique
ID. - Relationship ID. - Creator/member ID. - Created timestamp and
last-updated timestamp. - Optional event/occurrence timestamp distinct
from creation time. - Visibility/access scope. - Sync status:
local-only, pending, synced, conflict, or failed. - Soft-delete/trash
state where recovery is supported. - Optional media references rather
than duplicated binary data. - Version/revision metadata for conflict
handling.

Use timezone-aware timestamps. Display dates and durations in the user's
locale while preserving the canonical timestamp. Do not infer a date
from a device's current timezone without a clear conversion rule.

## 1.4 Shared, personal, and private content

Make content visibility explicit: - **Shared:** both partners can see
and interact with it. - **Personal:** visible only to its creator. -
**Private letter/capsule:** only the intended recipient can open it,
subject to the feature's rules. - **Draft:** not yet published or
shared. - **Archived/trashed:** hidden from normal views but recoverable
according to retention rules.

Never assume that a feature is shared simply because it appears inside
the couple app. Give users an understandable visibility indicator before
publishing sensitive content.

## 1.5 Core interaction standards

-   Every major feature needs empty, loading, success, offline,
    permission-denied, error, and retry states where relevant.
-   Every destructive action needs confirmation and clear consequences.
-   Support undo for reversible actions where practical.
-   Prevent duplicate submissions from repeated taps.
-   Preserve user input if a network operation fails.
-   Show optimistic UI only when the underlying action can be safely
    reconciled.
-   Never show a success state until the local action has succeeded; for
    remote delivery, distinguish "saved on this device", "waiting to
    sync", and "available to both partners".
-   Add accessibility labels, scalable text, sufficient contrast, touch
    targets, keyboard support where relevant, and screen-reader
    semantics.
-   Support Vietnamese and English localization architecture. Do not
    hardcode user-facing strings throughout business logic.
-   Use consistent date, time, number, and distance formatting.
-   Respect system light/dark mode if supported by the chosen design
    system, while preserving Momiri's visual identity.

## 1.6 Notifications and privacy

-   Notifications must be opt-in and configurable by category.
-   Avoid exposing sensitive letter or memory contents on lock-screen
    notifications by default.
-   Let users choose notification previews.
-   Prevent notification spam from rapid repeated Love Pings or edits.
-   Use local notifications for local scheduled reminders where
    possible.
-   Use remote notifications only where the architecture genuinely
    supports delivery to the partner's device.
-   A notification must never imply that a partner has read or seen
    something unless that status is reliably known.

## 1.7 Synchronization truthfulness

-   The app must distinguish local persistence from cross-device/partner
    synchronization.
-   Show a subtle sync state when relevant: synced, syncing,
    offline/pending, or attention required.
-   Queue offline changes and retry safely.
-   Use idempotent operations to prevent duplicate records after
    retries.
-   Define conflict resolution for edits made by both partners.
-   Never silently overwrite a newer partner edit with stale local data.
-   Handle media upload interruption, retry, cancellation, and partial
    upload.
-   Do not claim that iCloud Drive or Google Drive alone provides
    real-time cross-platform partner sharing. Follow the sync
    architecture in the existing Master Prompt and document any provider
    limitations.
-   If a genuine two-user shared service is required, do not simulate it
    with local-only data. Surface the real infrastructure/configuration
    requirement and implement a clean provider abstraction.

------------------------------------------------------------------------

# 2. APP SHELL, ONBOARDING, ACCOUNT, AND COUPLE PAIRING

## 2.1 First launch

Create a polished first-launch experience that explains Momiri in a few
concise screens: 1. A shared little world for two. 2. Keep memories and
meaningful moments. 3. Stay close through small daily interactions. 4.
Build plans and future experiences together.

Requirements: - Skippable where appropriate. - Do not force users to
grant camera, photo, location, or notification permissions during the
first screen. - Request each permission contextually when the user first
uses the relevant feature. - Preserve onboarding progress if the app is
closed. - Avoid long registration forms before users understand the
product.

## 2.2 Account and profile

Each partner profile should support: - Display name/nickname. - Profile
photo or avatar. - Optional birthday. - Optional pronouns or preferred
form of address only if product design requires it. - Personal timezone
and locale. - Notification preferences. - Privacy preferences. -
Account/session management. - Sign-out and account deletion flow where
supported.

Do not require users to disclose sensitive personal details to use the
core app.

## 2.3 Create a couple space

The creator should: - Create a new couple space. - Set a relationship
display name or choose a suggested one. - Optionally enter the
relationship start date. - Choose whether to show the relationship
counter publicly within the couple space (default private to the two
members). - Customize the initial shared-world appearance. - Receive a
unique invitation method.

## 2.4 Invite partner

Support the available reliable invitation methods, such as: - Shareable
invitation link. - QR code. - Short invitation code if the
backend/provider supports secure validation.

Invitation requirements: - Explain that the invitation is for one person
only. - Have an expiry policy. - Allow revocation and regeneration. -
Show pending/accepted/expired/revoked state. - Do not reveal the
creator's private account details in the invite. - Prevent invite reuse
and brute-force guessing. - Deep-link into the app; if the app is
absent, route to an appropriate store page or web fallback. - After
acceptance, show both partners a clear pairing confirmation.

## 2.5 Unpair, leave, and account deletion

Before unpairing: - Explain which shared items remain, become
inaccessible, or are deleted according to the actual data policy. -
Offer export/backup if available. - Require an explicit confirmation. -
Avoid deleting a partner's personal content without a clear
legal/product basis. - Handle the case where one partner leaves while
the other is offline. - Revoke active invitations and access tokens. -
Prevent stale cached data from being displayed as current shared data
after access is revoked.

------------------------------------------------------------------------

# 3. HOME --- THE SHARED WORLD DASHBOARD

Home should feel personal, alive, and useful, not like a generic grid of
feature buttons.

## 3.1 Main content

Show a thoughtfully prioritized composition of: - Couple avatars and
relationship identity. - Relationship duration / next milestone. - A
prominent daily check-in status. - A memory highlight or "on this day"
item when real data exists. - Upcoming calendar event or anniversary. -
Bucket-list progress. - Recent shared activity. - A contextual Love Ping
action. - Entry points to the shared Galaxy and Relationship Tree.

Do not show empty widgets as fake activity. When there is no data, use
warm, actionable empty states.

## 3.2 Personalization

-   Allow users to reorder or hide selected home sections if feasible.
-   Remember the user's layout.
-   Use meaningful defaults for first-time users.
-   Do not let customization make essential navigation inaccessible.
-   Adapt layout for small phones, large phones, tablets, and different
    text scales.

## 3.3 Activity feed

The activity feed should show meaningful shared events: - A memory was
added. - A letter was delivered or opened, where known. - A bucket-list
item was completed. - A calendar event was created or updated. - A
milestone was reached. - A Galaxy star or Tree growth event was
created. - A check-in was submitted.

Activity requirements: - Identify which partner performed the action. -
Show event time in a human-friendly format. - Deep-link to the related
item. - Avoid exposing private content in the feed. - Allow filtering or
grouping if the feed becomes long. - Do not create feed entries for
every trivial edit.

------------------------------------------------------------------------

# 4. LOVE COUNTER --- RELATIONSHIP DURATION AND MILESTONES

## 4.1 Setup

-   Let the couple set their relationship start date.
-   Support date correction with a clear explanation of how the counter
    changes.
-   Support optional start time only if the product can handle timezone
    changes consistently.
-   Let users choose the wording/label (e.g. "together since", "our
    day").
-   Allow a custom anniversary title.
-   Clearly state whether the date is visible only to the couple.

## 4.2 Counter display

Display: - Years, months, and days in a human-readable form. - Optional
total days. - Optional next anniversary countdown. - Optional
weeks/hours only if accurate and not visually noisy. - A compact home
version and a detailed screen.

Requirements: - Correctly handle leap years and month lengths. - Do not
calculate months by dividing days by 30. - Define whether the
relationship day itself is Day 1 or Day 0 and apply consistently. -
Handle timezone and daylight-saving changes without the date
unexpectedly shifting. - Refresh at the correct local date boundary. -
Provide an accessibility-friendly text alternative.

## 4.3 Milestones

Provide editable milestones such as: - 1 week. - 30 days. - 50 days. -
100 days. - 6 months. - 1 year. - Yearly anniversaries. - Custom
milestones.

Each milestone: - Has title, date/threshold, optional note, optional
photo, and completion/celebration state. - Can be edited without
changing the underlying relationship start date. - Can trigger a
tasteful in-app celebration. - Can create a Calendar item and a Galaxy
star with user consent or clear automatic behavior. - Must not generate
duplicate celebrations every time the screen opens.

## 4.4 Anniversary reminders

-   Allow reminder timing: same day, one day before, one week before, or
    custom.
-   Allow per-milestone notification settings.
-   Avoid duplicate reminders across devices.
-   Explain when a reminder is local to one device versus shared/remote.

------------------------------------------------------------------------

# 5. REMOTE COUPLE PHOTOBOOTH --- COMPLETE FEATURE SPECIFICATION

This is a signature feature and must be treated as a substantial camera
and creative-editing experience, not a simple camera screen.

## 5.1 Product experience

The Photobooth lets two partners create a coordinated photo composition
even when they are physically apart. It must also work for partners in
the same place, where practical.

The experience should feel playful, guided, expressive, and easy to
understand. The result should look intentionally composed rather than
like two unrelated photos pasted together.

## 5.2 Entry points and session creation

Users can: - Start a new remote Photobooth session. - Join a pending
session from a partner invitation. - Start a local/same-device or nearby
workflow if supported by the platform and architecture. - Open a saved
unfinished session. - Browse previous Photobooth creations.

Session states: - Draft. - Waiting for partner. - Partner joined. -
Capturing. - Ready for composition. - Editing. - Completed. -
Expired/cancelled. - Failed/retry required.

A session must show: - Who created it. - Which partner is expected. -
Session creation time. - Expiration time if applicable. - Selected
layout/template. - Capture progress for both partners. - Whether each
capture is uploaded, local, or still pending.

## 5.3 Invitation and joining

-   Send a partner notification/in-app invitation when the real
    infrastructure supports it.
-   Provide a deep link to the session.
-   Show a waiting screen with a friendly explanation.
-   Allow the creator to cancel or resend the invitation.
-   Allow the invited partner to accept or decline.
-   Do not allow a third person to join.
-   Validate that the joining account is the paired partner.
-   Handle expired links, revoked sessions, already-completed sessions,
    and wrong relationship IDs.
-   If the partner is offline, preserve the session and explain that the
    partner has not joined yet.

## 5.4 Camera permission and readiness

Before capture: - Explain why camera permission is needed. - Request
permission only at the point of use. - Handle denied, permanently
denied, restricted, and unavailable camera states. - Offer a settings
shortcut when the OS requires it. - Explain when photo-library
permission is needed for imported images. - Show camera preview only
after permission is granted. - Handle camera initialization failures and
device rotation. - Avoid black preview screens without an error
message. - Keep controls reachable and prevent accidental capture while
the camera is initializing.

## 5.5 Capture workflow

Each partner should be able to: - Switch front/rear camera where
supported. - See a live preview. - Toggle flash/torch where supported. -
Use a countdown (e.g. 3, 5, or 10 seconds). - Capture a photo. - Retake
before submitting. - Review the result. - Optionally import a photo from
the gallery if the selected template permits it. - Apply framing
guidance before capture. - Confirm and submit the capture.

Capture controls: - Large shutter button. - Countdown control. - Camera
switch. - Flash control when supported. - Grid/guides toggle. - Retake
and confirm actions. - Clear capture status.

The app should preserve the selected capture if the user navigates away
unexpectedly, subject to privacy and storage policy.

## 5.6 Pose and framing guidance

Provide helpful composition tools: - Silhouette/outline guide for head
and upper body. - Face placement guide. - Eye-line guide. - Safe-area
guide for different layouts. - Left/right partner positioning
guidance. - Optional mirrored preview. - Optional pose examples and
simple pose prompts. - Instructions such as "leave space on your left
for your partner" or "place your face inside the outline".

Guidance must be optional and dismissible. Do not claim AI pose
detection unless actual on-device or remote pose detection is
implemented. If no pose detection exists, use static overlays and manual
alignment.

## 5.7 Templates and compositions

Provide a rich template system, not one fixed split-screen layout.

Template categories may include: - Side-by-side. - Top/bottom. -
Matching portrait frames. - Two halves of one scene. - Heart-shaped
composition. - Polaroid pair. - Film-strip sequence. - Chat-bubble /
scrapbook composition. - Long-distance "holding hands" illusion using
complementary hand positions. - Seasonal and anniversary designs. -
Minimal editorial layouts. - Multi-frame photo strips.

Each template definition should specify: - Template ID and version. -
Canvas aspect ratio. - Partner A/B image regions. - Crop and fit
rules. - Masks/shapes. - Text/sticker anchor points. - Safe zones. -
Background assets. - Whether the layout supports imported images. -
Whether it supports more than one frame per partner.

Templates must be responsive and produce a consistent export independent
of screen size.

## 5.8 Coordinated capture and multi-frame sessions

Where supported by the synchronization architecture: - Allow the creator
to choose a multi-frame sequence. - Show each partner the same capture
step. - Use an agreed countdown or capture order. - Clearly indicate
whose turn it is. - Preserve each frame independently. - Allow retakes
per frame without discarding the entire session. - Show progress such as
"2 of 4 frames completed". - Recover gracefully if one partner
disconnects. - Do not imply perfectly simultaneous capture unless the
implementation can guarantee timing within a stated tolerance.

## 5.9 Editing studio

After both captures are available, open a dedicated editor.

Image operations: - Reposition. - Crop. - Zoom. - Rotate. - Flip where
appropriate. - Change fit/fill behavior. - Adjust brightness, contrast,
saturation, warmth, highlights, shadows, and sharpness if implemented. -
Apply filters. - Add borders and frames. - Change background color,
gradient, texture, or selected background asset. - Adjust opacity for
overlays. - Undo/redo. - Reset an individual adjustment. - Reset the
full composition with confirmation.

Creative assets: - Stickers. - Doodles. - Hearts. - Stars. - Sparkles. -
Handwritten-style captions. - Date stamps. - Location labels only when
the user explicitly adds them. - Custom text. - Decorative tape and
scrapbook elements. - Frames and photo corners. - Seasonal packs.

Editing interactions: - Select an element. - Drag to move. - Pinch to
resize/rotate on touch devices. - Layer ordering. - Duplicate. -
Delete. - Lock/unlock. - Snap/alignment guides. - Safe-area
indicators. - Text editing with font, size, color, alignment, and shadow
controls. - Undo/redo history that does not grow without limit. -
Prevent accidental loss when leaving the editor.

Do not ship controls that appear functional but do nothing. If a
particular adjustment is not supported, omit it from the UI.

## 5.10 Export and save

-   Export at a defined high-quality resolution.
-   Preserve aspect ratio.
-   Avoid unexpected borders or clipping.
-   Use a suitable image format and compression level.
-   Save to Momiri Memories.
-   Optionally save to the device gallery after explicit
    permission/action.
-   Allow sharing through the operating system share sheet.
-   Keep an editable project record if the app supports reopening and
    editing.
-   Store source captures and final composition with clear storage
    policy.
-   Show progress for large exports.
-   Handle insufficient storage and interrupted export.
-   Never report "saved to gallery" unless the OS confirms the save.

## 5.11 Photobooth privacy and safety

-   Only the paired partner can access the session.
-   Make it clear whether raw captures are shared immediately or only
    after confirmation.
-   Provide delete controls for individual captures and completed
    compositions.
-   Avoid retaining unnecessary temporary camera files.
-   Do not upload camera frames continuously.
-   Do not use face recognition or biometric identification unless
    explicitly designed, consented to, and technically justified.
-   Do not automatically publish a capture to Memories before the user
    understands the sharing behavior.

## 5.12 Photobooth integrations

With user-visible behavior and no duplicate records: - Save completed
creations to Shared Memories when the user chooses. - Offer a related
Galaxy star. - Offer a milestone link if the session celebrates an
anniversary. - Optionally attach a calendar date. - Add one meaningful
activity-feed entry. - Allow the creation to be used as a couple
avatar/banner if the user chooses.

------------------------------------------------------------------------

# 6. SHARED MEMORIES --- PHOTOS, VIDEOS, TIMELINE, ALBUMS

## 6.1 Purpose and structure

Memories is the couple's shared archive of meaningful moments. It must
support browsing, organizing, revisiting, and preserving content over
time.

Primary views: - Timeline. - Albums. - Map view only if location
metadata is explicitly available and enabled. - Favorites. - On this
day. - Media grid. - Memory detail.

## 6.2 Add memory

Allow users to: - Capture a photo. - Record/import a video within
supported size/duration limits. - Select multiple photos/videos. - Add a
text-only memory. - Add a memory from Photobooth. - Add a memory from
another Momiri module. - Add title, caption, date, optional tags, and
optional album. - Choose Shared or Personal visibility before saving.

Show upload/sync progress when applicable. Preserve metadata such as
original capture date when reliable, but let the user correct the memory
date.

## 6.3 Timeline

-   Sort by the event date, not merely upload date.
-   Group by day/month/year.
-   Provide fast scrolling by year or month.
-   Show media thumbnails with appropriate loading placeholders.
-   Handle large libraries through pagination/virtualization.
-   Avoid loading every full-resolution image at once.
-   Provide filters by partner, media type, album, tag, and date range.
-   Clearly distinguish memories created by each partner.
-   Support empty, loading, offline, and failed-media states.

## 6.4 Memory detail

Show: - Full media viewer. - Caption/title. - Event date and creation
information where relevant. - Creator. - Album and tags. - Visibility. -
Related Photobooth session or module, when available. - Favorite
toggle. - Edit metadata. - Share/export. - Delete and restore where
supported. - Previous/next navigation.

For video: - Play/pause. - Seek. - Duration. - Mute/volume. - Loading
and playback error states. - Respect system audio behavior.

## 6.5 Albums and organization

-   Create, rename, cover, reorder, and delete albums.
-   Add/remove multiple items.
-   Support smart collections such as Favorites, Photobooth,
    Anniversaries, and On This Day if useful.
-   Deleting an album must not unexpectedly delete its media.
-   Make album visibility clear.
-   Support empty albums with useful guidance.

## 6.6 Search and filters

Search by: - Title. - Caption. - Tags. - Album. - Date. - Creator. -
Media type.

Do not claim image-content search or OCR unless implemented. Search
should handle accents/diacritics appropriately for supported languages.

## 6.7 On This Day

-   Surface memories from the same calendar date in previous years.
-   Account for leap-day behavior.
-   Allow users to hide a memory from resurfacing.
-   Do not resurface deleted, private-to-partner, or restricted content.
-   Allow notification opt-out.
-   Never fabricate a memory if there is no matching item.

## 6.8 Storage management

-   Show approximate local and cloud storage use when available.
-   Support thumbnail caching.
-   Avoid deleting original media merely to clear cache.
-   Provide clear controls for download/remove local copy where the
    architecture supports it.
-   Explain what deleting a memory does to both partners' access and
    backups.
-   Handle failed uploads and orphaned media references.

------------------------------------------------------------------------

# 7. DAILY CHECK-IN --- MOOD AND DAILY MESSAGE

## 7.1 Daily flow

Each partner can submit a daily check-in consisting of: - Mood
selection. - Optional intensity/energy level. - Optional short
message. - Optional prompt response. - Optional sticker/emoji. -
Optional visibility choice if personal check-ins are supported.

The flow should be fast enough to complete in under a minute.

## 7.2 Mood system

Create a thoughtful mood set, for example: - Happy. - Loved. - Calm. -
Excited. - Grateful. - Tired. - Stressed. - Sad. - Anxious. -
Overwhelmed. - Not sure.

Requirements: - Use clear labels and accessible icons. - Do not treat
moods as diagnoses. - Allow users to skip mood selection and write a
message only. - Allow editing or deleting today's check-in. - Avoid
judgmental language when a partner has not checked in.

## 7.3 Prompts

Provide rotating optional prompts: - What made you smile today? - What
would make tomorrow easier? - What are you grateful for today? - What is
one thing you want to tell me? - What do you need from me right now?

Prompt requirements: - Avoid repeating the same prompt too frequently. -
Allow skipping. - Allow a custom prompt only if both partners can
understand it. - Avoid implying that a partner must answer.

## 7.4 Shared check-in view

-   Show each partner's latest check-in.
-   Clearly show "not checked in yet" without shame or pressure.
-   Allow a thoughtful response/reaction.
-   Show history in a calendar or timeline.
-   Provide filters by partner and date.
-   Avoid public leaderboards, streak shaming, or competitive scoring.

## 7.5 Streaks and reminders

-   Streaks must be optional.
-   Define whether both partners or either partner count toward a
    streak.
-   Handle missed days and timezone differences consistently.
-   Do not reset a streak due to a sync delay.
-   Allow reminder time and quiet hours.
-   Avoid making emotional participation feel like an obligation.

------------------------------------------------------------------------

# 8. LOVE LETTER --- PRIVATE LETTERS AND SCHEDULED OPENING

## 8.1 Letter creation

A user can write a letter to their partner with: - Title/subject. - Rich
text or a carefully scoped formatting set. - Optional photos or small
attachments. - Optional decorative stationery/theme. - Optional
signature. - Draft save. - Preview before sending. - Send now or
schedule for later.

## 8.2 Delivery and opening states

Use explicit states: - Draft. - Scheduled. - Sending/pending sync. -
Delivered to shared service/device where verifiable. - Available to
recipient. - Opened, only if opening telemetry is reliably implemented
and disclosed. - Failed. - Cancelled.

Do not confuse "delivered" with "read". Do not display a read receipt if
the app cannot reliably know the letter was opened.

## 8.3 Scheduled letters

-   Let the sender choose a date/time and timezone.
-   Explain whether scheduling depends on the sender's device being
    online or on a reliable server scheduler.
-   Allow editing/cancelling before the scheduled time.
-   Handle daylight-saving/timezone changes.
-   Do not send early because a device clock is wrong.
-   If reliable server scheduling is unavailable, do not present it as
    guaranteed delivery. Offer a clearly labeled local reminder
    alternative.

## 8.4 Recipient experience

-   Show a sealed envelope or letter card.
-   Reveal sender and delivery date.
-   If the sender chose a scheduled opening time, enforce it only when a
    trusted time source/service supports it.
-   Otherwise explain the limitation and avoid pretending the content is
    cryptographically sealed.
-   Provide an intentional reading experience.
-   Allow reply with another letter or a reaction.
-   Allow saving to a private/shared archive according to visibility
    settings.

## 8.5 Privacy and editing

-   Letters should be private to the intended couple members.
-   Drafts are visible only to the author unless explicitly shared.
-   Provide delete/archive controls.
-   Clarify whether a sent letter can be edited or recalled.
-   Never silently alter a letter after delivery.
-   Attachments follow the same access policy as the letter.

------------------------------------------------------------------------

# 9. COUPLE BUCKET LIST --- SHARED GOALS AND EXPERIENCES

## 9.1 Core model

A bucket-list item represents something the couple wants to do,
experience, learn, visit, or achieve together.

Fields: - Title. - Description. - Category. - Priority/importance. -
Optional target date. - Optional estimated budget. - Optional place. -
Optional cover image. - Creator. - Status. - Completion date. - Notes
and related memories.

## 9.2 Categories

Include useful categories such as: - Travel. - Food. - Dates. -
Learning. - Adventure. - Home. - Fitness/wellbeing. - Creative. -
Milestones. - Custom.

## 9.3 Status workflow

-   Idea.
-   Planned.
-   In progress.
-   Completed.
-   Paused.
-   Archived.

Allow both partners to update status. Show who made the change. Avoid
losing notes when status changes.

## 9.4 Views and organization

-   List view.
-   Board/status view.
-   Category filters.
-   Upcoming/target-date view.
-   Completed experiences.
-   Search and sort.
-   Favorites/pinned items.

## 9.5 Completion experience

When an item is completed: - Ask for completion date if it is not
known. - Offer a note and photo. - Offer to create a Memory. - Offer a
Calendar entry for a celebration. - Offer a Galaxy star and Tree growth
event. - Prevent duplicate integrations if the user retries. - Show a
tasteful celebration, not an intrusive animation every time the item is
opened.

## 9.6 Collaboration

-   Show recent edits.
-   Handle simultaneous changes.
-   Preserve both partners' notes where possible.
-   Allow comments or lightweight discussion only if it adds clear
    value.
-   Avoid turning the bucket list into a full project-management system.

------------------------------------------------------------------------

# 10. COUPLE CALENDAR --- EVENTS, DATES, ANNIVERSARIES

## 10.1 Calendar views

Provide: - Month view. - Agenda/list view. - Upcoming events. - Optional
week view if it fits the design. - Quick jump to today. - Clear visual
distinction between event types.

## 10.2 Event types

-   Anniversary.
-   Date night.
-   Trip.
-   Birthday.
-   Bucket-list activity.
-   Personal reminder.
-   Custom event.
-   Milestone.

## 10.3 Event creation

Fields: - Title. - Start date/time. - Optional end date/time. - All-day
toggle. - Timezone. - Location (optional). - Description/notes. - Event
type/color. - Reminder schedule. - Participants (the two partners
only). - Related bucket-list item or memory. - Visibility if personal
events are supported.

## 10.4 Recurrence

Support sensible recurrence: - Yearly. - Monthly. - Weekly. - Custom
recurrence only if robustly supported.

Handle edits to one occurrence versus the entire series. Handle deleted
occurrences. Avoid duplicate reminders after timezone changes.

## 10.5 Calendar integrations

-   Offer OS calendar export/add-to-calendar only with explicit action.
-   Do not imply that external calendar changes sync back unless
    implemented.
-   Handle permission denial gracefully.
-   Deep-link from related Memories, milestones, and bucket-list items.

## 10.6 Reminders

-   Configurable reminders.
-   Quiet hours.
-   Local versus remote reminder clarity.
-   Duplicate suppression.
-   Timezone-safe scheduling.
-   Reschedule/cancel when an event changes.

------------------------------------------------------------------------

# 11. LOVE PING --- QUICK AFFECTION ACTIONS

## 11.1 Purpose

Love Ping is a low-friction way to tell a partner "I'm thinking of you"
without composing a message.

## 11.2 Ping types

Provide a curated set such as: - Hug. - Kiss. - Miss you. - Thinking of
you. - Good morning. - Good night. - You got this. - Thank you. -
Heart. - Custom short message.

Use expressive but tasteful motion/visual feedback.

## 11.3 Sending

-   One-tap send for common pings.
-   Optional add a short note.
-   Show a confirmation animation.
-   Prevent accidental repeated sends.
-   Rate-limit or group rapid duplicate pings.
-   Show pending state if offline.
-   Clearly distinguish queued from delivered.

## 11.4 Receiving

-   Display an in-app incoming ping.
-   Use notification only according to preferences and platform
    capability.
-   Let recipient react or send a ping back.
-   Preserve a lightweight ping history.
-   Allow mute/quiet hours.
-   Do not create a full chat system unless explicitly part of the
    product scope.

## 11.5 Customization

-   Allow selecting a favorite quick action.
-   Optional haptic feedback.
-   Optional sound, off by default or controlled by settings.
-   Respect reduced-motion and silent modes.

------------------------------------------------------------------------

# 12. OUR GALAXY --- RELATIONSHIP EVENTS AS STARS AND CONSTELLATIONS

## 12.1 Concept

Our Galaxy is a visual representation of the couple's shared history.
Meaningful relationship moments become stars, and related events can
form constellations.

It must be more than a decorative background. Every visual object must
correspond to real, understandable data.

## 12.2 Galaxy content

Potential star sources: - Relationship start. - Anniversaries. -
Milestones. - Memories. - Completed bucket-list items. - Photobooth
creations. - Special letters, only if the user chooses to represent them
without exposing private content. - Custom moments.

## 12.3 Star creation

Each star should have: - Stable ID. - Event title. - Event date. - Short
description. - Source module/reference. - Optional thumbnail. - Optional
category/type. - Position/visual seed. - Visibility. - Created/edited
metadata.

Allow users to: - Create a custom star. - Edit title/description/date. -
Choose from a controlled style set. - Pin/favorite a star. - Hide or
remove a star. - Open the related source item.

## 12.4 Galaxy navigation

-   Pan and zoom.
-   Tap a star to open its detail.
-   Show labels on selection, not all at once.
-   Provide accessible list/timeline alternative.
-   Support small screens and reduced motion.
-   Avoid placing stars so close that they become impossible to tap.
-   Use deterministic layout so stars do not randomly move on every app
    launch.
-   Provide a reset-to-fit action.

## 12.5 Constellations

-   Let users group related stars into a constellation.
-   Give a constellation a name and optional description.
-   Support automatic suggested groupings only if clearly labeled as
    suggestions.
-   Do not create fake relationship interpretations or emotional
    diagnoses.
-   Allow manual repositioning or style selection if feasible.

## 12.6 Empty and growth states

When the couple has few events: - Show a beautiful but honest
introductory galaxy. - Explain how real moments become stars. - Do not
populate it with fake personal events. - As real events are added,
animate new stars gently.

## 12.7 Integrations

Offer star creation after: - A milestone. - A completed bucket-list
item. - A special memory. - A Photobooth creation. - A custom event.

Do not force automatic creation without a clear setting or user
confirmation.

------------------------------------------------------------------------

# 13. RELATIONSHIP TREE --- GROWTH THROUGH SHARED EXPERIENCES

## 13.1 Concept

The Relationship Tree is a visual metaphor for the relationship growing
through meaningful shared experiences. It must not judge the
relationship or punish users for inactivity.

## 13.2 Growth inputs

Possible growth events: - Completing a bucket-list item. - Adding a
meaningful memory. - Reaching an anniversary. - Completing a shared
challenge if such a challenge is included. - Creating a custom
milestone. - Participating in a shared activity.

Do not make growth depend solely on daily app opens or streaks.

## 13.3 Growth model

Define a transparent, stable growth model: - Experience points or growth
units are earned from meaningful events. - Duplicate event references
cannot award growth repeatedly. - Editing an event does not
automatically award points again. - Deleting an event follows a
documented policy. - Growth is cumulative and does not decay. -
Inactivity never kills, withers, or punishes the tree. - Avoid
pay-to-grow mechanics. - Keep the growth rules understandable.

## 13.4 Visual stages

Create several meaningful stages, for example: - Seed. - Sprout. - Young
tree. - Growing tree. - Mature tree. - Flourishing tree.

Each stage should have: - Distinct art. - Smooth transition. - A short
explanation. - A record of the events that contributed to growth.

## 13.5 Customization

-   Tree species/style options.
-   Pot/ground/background options.
-   Seasonal decoration if appropriate.
-   Optional keepsakes/ornaments representing milestones.
-   Accessibility-friendly alternative to animation.

## 13.6 Detail view

Show: - Current stage. - Growth progress to next stage. - Recent growth
events. - Total meaningful events contributing to the tree. - History of
stage changes. - Related Memories or Bucket List items.

Never suggest that the state of a virtual tree reflects the actual
health or quality of a relationship.

------------------------------------------------------------------------

# 14. TIME CAPSULE --- SEALED FUTURE MESSAGES AND MEDIA

## 14.1 Creation

A user can create a capsule containing: - Title. - Message. - Photos. -
Short video if supported. - Optional voice recording if supported. -
Intended opening date/time. - Timezone. - Recipient: partner, self, or
both if the product supports these modes. - Optional theme/cover. -
Optional category or occasion.

## 14.2 Capsule states

-   Draft.
-   Sealed.
-   Waiting for opening date.
-   Ready to open.
-   Opened.
-   Cancelled/deleted.
-   Failed/pending sync.

## 14.3 Sealing behavior

-   Explain exactly what "sealed" means.
-   If content is merely hidden by the UI, do not claim cryptographic
    protection.
-   If true encryption is implemented, document key management and
    recovery implications.
-   Prevent opening before the scheduled time using a trusted source
    where required.
-   If trusted time enforcement is not available, label the feature as a
    personal reminder/commitment rather than a tamper-proof lock.

## 14.4 Opening

-   Show an intentional reveal experience.
-   Respect reduced motion.
-   Allow opening only when permitted by the capsule's rules.
-   Show the original creation date.
-   Preserve the content after opening.
-   Offer to save the revealed content to Memories.
-   Allow a reaction or response.
-   Do not automatically publish private content to the shared timeline.

## 14.5 Management

-   List upcoming, ready, opened, and archived capsules.
-   Allow edits before sealing.
-   Define whether sealed capsules can be cancelled.
-   Explain what happens if one partner unpairs or deletes their
    account.
-   Handle media upload failure before sealing.
-   Never seal a capsule whose required content is not safely persisted.

------------------------------------------------------------------------

# 15. DISTANCE COUNTER --- OPT-IN PARTNER DISTANCE

## 15.1 Privacy-first principle

Distance is optional. The app must remain fully useful when location
sharing is disabled. Never pressure users to share their location.

## 15.2 Consent and control

-   Both partners must understand what is shared.
-   Each partner independently opts in.
-   Show a clear sharing indicator.
-   Allow pause, revoke, or delete location sharing at any time.
-   Explain approximate versus precise location.
-   Prefer approximate location if it satisfies the feature.
-   Do not collect location continuously by default.
-   Request OS permission contextually.
-   Handle "while using", "always", denied, restricted, and
    approximate-location permission states.
-   Never bypass OS privacy controls.

## 15.3 Distance calculation

-   Show distance between the latest permitted location samples.
-   Clearly display when each sample was last updated.
-   Show "unavailable" or "location not shared" instead of a fake value.
-   Define units (km/mi) and rounding.
-   Handle stale locations.
-   Do not imply live tracking if updates are periodic or only happen
    while the app is open.
-   Do not show a map unless the user explicitly enables it and the map
    provider is available.

## 15.4 Location lifecycle

-   Define update frequency and battery impact.
-   Stop updates when sharing is paused/revoked.
-   Avoid background tracking unless it is essential, supported,
    disclosed, and approved by platform policies.
-   Do not store a long location history by default.
-   Provide a clear delete-history action if history exists.
-   Do not expose exact coordinates in activity feeds or notifications.

## 15.5 Edge cases

-   Partner has no location permission.
-   Partner is offline.
-   Partner's location is stale.
-   GPS is unavailable.
-   Location services are disabled.
-   User changes timezone or travels.
-   User revokes permission at OS level.
-   User pauses sharing while an update is pending.

------------------------------------------------------------------------

# 16. COUPLE AVATAR --- CUSTOMIZABLE PARTNER AVATARS

## 16.1 Purpose

Couple Avatar gives the two partners a playful visual identity used
throughout Momiri. It must support individual identity and a combined
couple composition.

## 16.2 Avatar editor

Provide customization options based on the actual asset system: - Skin
tone range. - Hair styles and colors. - Face shape/features. - Eyes and
eyebrows. - Accessories. - Clothing/top styles. - Optional
glasses/headwear. - Background. - Pose. - Couple arrangement.

Avoid stereotypes and ensure options are not unnecessarily
gender-locked.

## 16.3 Partner and couple modes

-   Individual avatar editor for each partner.
-   Couple pose/composition editor.
-   Preview in home header, profile, Memories, and other supported
    surfaces.
-   Support fallback initials/profile image if no avatar is created.
-   Keep each partner's avatar editable independently.

## 16.4 Asset and rendering requirements

-   Use a consistent art style.
-   Use layered assets or a well-defined compositing system.
-   Ensure combinations align correctly.
-   Avoid visual clipping at different sizes.
-   Cache rendered avatars.
-   Keep asset loading performant.
-   Provide a default avatar that looks intentional.
-   Do not use AI-generated personal likeness claims or face
    transformation unless explicitly supported and consented to.

## 16.5 Sharing and export

-   Let users preview the combined avatar.
-   Allow saving/exporting an avatar image if supported.
-   Allow using it as a profile or shared-world cover.
-   Do not overwrite original profile photos without confirmation.

------------------------------------------------------------------------

# 17. CROSS-FEATURE INTEGRATION

The app should feel integrated, but integrations must be optional and
avoid duplicate records.

## 17.1 Integration matrix

-   Love Counter milestone → Calendar reminder; optional Galaxy star;
    optional Tree growth.
-   Photobooth completion → Memories; optional Galaxy star; optional
    couple avatar/banner.
-   Memory creation → optional Galaxy star; optional Tree growth only
    when the user chooses or according to transparent rules.
-   Daily Check-in → home dashboard and check-in history; do not
    automatically expose private text in the activity feed.
-   Love Letter → notification and letter archive; never expose letter
    content in Galaxy or feed.
-   Bucket List completion → completion memory; optional Calendar
    celebration; optional Galaxy star; Tree growth.
-   Calendar anniversary → Love Counter milestone reference where
    appropriate; avoid duplicate event records.
-   Love Ping → lightweight activity history; no automatic Galaxy star
    or Tree growth.
-   Time Capsule opening → optional Memory; preserve original privacy.
-   Distance Counter → home widget only when both consent and data
    freshness permit.
-   Couple Avatar → home/profile/relationship identity surfaces.

## 17.2 Integration behavior

-   Every integration should reference the source record by stable ID.
-   Retrying an integration must not create duplicates.
-   Deleting the source should not leave broken navigation.
-   If a source becomes private, related previews must respect the new
    privacy state.
-   Ask for consent at the moment it is understandable, or provide a
    clear settings control.
-   Do not make users configure a large integration matrix before using
    the app.

------------------------------------------------------------------------

# 18. SETTINGS, PRIVACY, HELP, AND DATA CONTROL

## 18.1 Settings sections

Include: - Account and profile. - Couple space. - Appearance. -
Language. - Notifications. - Privacy and permissions. - Location
sharing. - Media/storage. - Sync status. - Subscription/purchases. -
Backup/export. - Help and about. - Legal documents.

## 18.2 Data export

Where technically supported: - Export memories and metadata. - Export
letters and text content in a readable format. - Export bucket-list
items and calendar events. - Export profile and relationship settings. -
Explain whether media originals are included. - Provide progress and
failure recovery. - Do not promise a complete export if some
provider-held data cannot be retrieved.

## 18.3 Delete data

-   Delete individual items.
-   Empty trash where applicable.
-   Delete the user's account.
-   Leave/unpair from a relationship.
-   Explain impact on the other partner.
-   Require confirmation for irreversible actions.
-   Respect applicable platform and privacy requirements.
-   Ensure deleted data is not resurrected by stale offline queues.

## 18.4 Help and support

Provide contextual help for: - Pairing. - Sync. - Camera/photo
permissions. - Location permissions. - Scheduled letters/capsules. -
Purchases and restore. - Data export/deletion. - Known platform
limitations.

------------------------------------------------------------------------

# 19. MONETIZATION AND ENTITLEMENTS

Follow the monetization model defined in the existing Master Prompt. Do
not invent a different pricing strategy.

## 19.1 Purchase experience

-   Clear Free and paid feature comparison.
-   Transparent price, billing period, renewal terms, and trial terms if
    any.
-   Native platform purchase flow or the approved billing provider.
-   Restore purchases.
-   Handle pending, cancelled, failed, refunded, expired, and renewed
    states.
-   Handle offline entitlement checks gracefully.
-   Do not claim purchase success before the store confirms it.
-   Do not duplicate entitlements across accounts incorrectly.
-   Do not make core user data inaccessible after subscription
    expiration.

## 19.2 Feature gating

-   Centralize entitlement checks.
-   Avoid scattered hardcoded paywall booleans.
-   Clearly label paid features before users invest time creating
    content.
-   Do not destroy, hide permanently, or lock access to previously
    created user memories when entitlement changes.
-   Ensure Free users can still access and export their own data
    according to the product policy.

## 19.3 Testing

-   Sandbox purchase tests.
-   Restore tests.
-   Subscription renewal/expiration tests.
-   Lifetime purchase tests.
-   Account switching tests.
-   Offline tests.
-   Store rejection/verification error states.

------------------------------------------------------------------------

# 20. DESIGN SYSTEM AND UX QUALITY BAR

## 20.1 Visual identity

Momiri should feel: - Warm. - Cute but not childish. - Romantic without
being overly sugary. - Calm, intimate, polished, and modern. -
Distinctive enough to be recognizable as a standalone product.

Avoid: - Generic admin dashboards. - Excessive pink gradients on every
screen. - Unrelated card grids. - Emoji-only visual design. -
Inconsistent icon styles. - Default-looking form controls. - Overly
dense screens. - Decorative animations that slow down routine actions.

## 20.2 Components

Create reusable, consistent components for: - Buttons and icon
buttons. - Input fields. - Bottom sheets/dialogs. - Navigation. - Empty
states. - Loading/skeleton states. - Error/retry states. - Media
thumbnails. - Avatar components. - Date/time pickers. - Confirmation
flows. - Sync indicators. - Toast/snackbar feedback. - Section headers
and list rows.

## 20.3 Motion

-   Use motion to explain state changes and celebrate meaningful
    moments.
-   Keep routine interactions fast.
-   Respect reduced-motion settings.
-   Avoid blocking navigation with long animations.
-   Avoid repeated celebration animations when revisiting old records.

## 20.4 Responsive and accessibility

-   Test compact and large phones.
-   Test tablet layouts if supported.
-   Support dynamic text scaling.
-   Ensure contrast and readable typography.
-   Provide semantics for icons and images.
-   Ensure keyboard navigation for applicable platforms.
-   Do not encode meaning only through color.
-   Test screen readers on critical flows.

------------------------------------------------------------------------

# 21. TECHNICAL IMPLEMENTATION EXPECTATIONS

## 21.1 Architecture

Follow the existing repository and the architecture constraints in the
original Master Prompt. Before changing architecture: - Inspect current
code and dependencies. - Identify existing modules and reusable
infrastructure. - Preserve working code. - Avoid unnecessary rewrites. -
Avoid package/application ID changes. - Avoid adding paid services or
ongoing operational dependencies without explicit justification. - Keep
provider-specific services behind interfaces.

## 21.2 Data and media

Define models and relationships for: - User/profile. - Couple
relationship. - Invitation. - Relationship settings. - Love
Counter/milestone. - Photobooth
session/capture/template/project/export. - Memory/media/album/tag. -
Daily check-in. - Letter/attachment/schedule. - Bucket-list item. -
Calendar event/recurrence/reminder. - Love Ping. - Galaxy
star/constellation. - Tree state/growth event. - Time Capsule. -
Location-sharing consent/sample. - Avatar configuration/rendered
asset. - Notification preferences. - Sync operation/conflict. -
Entitlement/purchase state.

Use migrations. Do not rely on destructive schema changes during
upgrades. Add indexes for common queries. Avoid storing large media
blobs in tables if the platform storage architecture provides a better
solution.

## 21.3 Reliability

-   Handle app termination during writes.
-   Handle network loss at every remote operation.
-   Retry with backoff where appropriate.
-   Make operations idempotent.
-   Detect stale data.
-   Protect against duplicate notifications.
-   Avoid memory leaks in camera and media flows.
-   Dispose camera controllers and media resources correctly.
-   Avoid unbounded image caches.
-   Handle low storage.
-   Handle OS permission changes while the app is in background.

## 21.4 Security

-   Enforce relationship-level authorization at the data/service layer,
    not only in UI.
-   Validate every remote record's relationship membership.
-   Use secure token storage.
-   Do not log private letters, message contents, location coordinates,
    or media URLs unnecessarily.
-   Use secure transport.
-   Avoid exposing private media through guessable public URLs.
-   Define media access and deletion policies.
-   Validate deep links and invitation tokens.
-   Protect against replay and duplicate actions where relevant.

## 21.5 Observability without privacy abuse

-   Use non-sensitive diagnostic logging.
-   Do not log personal content.
-   Make error messages actionable.
-   Provide a way to copy diagnostic information if needed.
-   Do not add invasive analytics or third-party tracking without clear
    product justification and disclosure.

------------------------------------------------------------------------

# 22. REQUIRED QA AND ACCEPTANCE TESTS

Do not mark a module complete merely because its main screen renders.
Each module must pass functional tests and manual scenario review.

## 22.1 Pairing

-   Create a couple space.
-   Invite partner.
-   Accept on a second account/device.
-   Reject invite.
-   Expire/revoke invite.
-   Try to accept with the wrong account.
-   Attempt a third member.
-   Unpair while one device is offline.
-   Reconnect and verify access is revoked correctly.

## 22.2 Love Counter

-   Normal date.
-   Leap day.
-   Month-end dates.
-   Timezone change.
-   Corrected start date.
-   Anniversary reminder.
-   No duplicate milestone event.

## 22.3 Photobooth

-   Camera permission granted/denied/permanently denied.
-   Front/rear camera.
-   Capture/retake/confirm.
-   Partner waiting/offline/rejoins.
-   Expired session.
-   Wrong partner attempts to join.
-   Multi-frame capture.
-   Template change.
-   Crop/rotate/filters/stickers/text.
-   Undo/redo.
-   Export.
-   Insufficient storage.
-   Save to Memories.
-   Retry interrupted upload.
-   Ensure no duplicate memory after retry.

## 22.4 Memories

-   Single and multi-media add.
-   Text-only memory.
-   Large video.
-   Metadata correction.
-   Album creation and deletion.
-   Search/filter.
-   Favorite.
-   Offline media.
-   Restore from trash.
-   Delete behavior across both partners.
-   On This Day and leap day.

## 22.5 Daily Check-in

-   Both partners submit.
-   One partner skips.
-   Edit today's check-in.
-   Offline submission and later sync.
-   Timezone boundary.
-   Quiet-hour reminder.
-   Private versus shared content.

## 22.6 Love Letter

-   Draft.
-   Send now.
-   Schedule.
-   Edit/cancel before send.
-   Recipient offline.
-   Attachment failure.
-   Open/read status accuracy.
-   Unpair behavior.
-   Ensure private content does not leak into activity feed.

## 22.7 Bucket List

-   Create/edit/delete.
-   Status transitions.
-   Both partners edit.
-   Complete and add photo.
-   Trigger integrations once only.
-   Search/filter.
-   Offline update and conflict.

## 22.8 Calendar

-   All-day event.
-   Timed event.
-   Recurrence.
-   Edit one occurrence.
-   Edit whole series.
-   Timezone changes.
-   Reminder reschedule.
-   Delete event.
-   Related bucket-list/milestone navigation.

## 22.9 Love Ping

-   Send and receive.
-   Repeated taps.
-   Offline queue.
-   Quiet hours.
-   Notifications disabled.
-   Partner unpaired.
-   Ping history.

## 22.10 Galaxy

-   Empty state.
-   One star.
-   Many stars.
-   Pan/zoom.
-   Open related source.
-   Edit and delete star.
-   Stable positions after restart.
-   Private source does not leak.

## 22.11 Relationship Tree

-   Initial stage.
-   Growth event.
-   Duplicate event does not double count.
-   Delete/edit source behavior.
-   Inactivity does not decay tree.
-   Stage transition.
-   Accessibility/reduced motion.

## 22.12 Time Capsule

-   Draft.
-   Seal.
-   Future opening date.
-   Timezone changes.
-   Attempt early open.
-   Media upload interruption.
-   Open and save to Memories.
-   Unpair/account deletion.
-   Verify claims about sealing match actual security.

## 22.13 Distance Counter

-   Both opt in.
-   One partner opts out.
-   Permission denied.
-   Approximate location.
-   Stale sample.
-   GPS unavailable.
-   Offline.
-   Pause/revoke.
-   No unauthorized background tracking.
-   No location leak in notifications/logs.

## 22.14 Couple Avatar

-   Default avatar.
-   Edit each partner independently.
-   Change layers.
-   Couple composition.
-   Small/large rendering.
-   Cache invalidation.
-   Export.
-   Fallback profile photo/initials.

## 22.15 Cross-cutting

-   Fresh install.
-   Upgrade from previous schema.
-   App killed during operation.
-   Offline mode.
-   Slow network.
-   Duplicate requests.
-   Low storage.
-   Permission revoked from OS settings.
-   Account switching.
-   Relationship switching.
-   Dark/light mode.
-   Large text.
-   Screen reader.
-   Small screen.
-   App background/foreground.
-   Notification disabled.
-   Restore purchase.

------------------------------------------------------------------------

# 23. DEFINITION OF DONE --- NO FALSE COMPLETION

A feature is complete only when all applicable criteria are met:

1.  The full user flow exists, not only a landing screen.
2.  Data persists correctly after app restart.
3.  Both partners see the correct shared state when synchronization is
    supported.
4.  Private and shared visibility rules are enforced.
5.  Loading, empty, offline, error, retry, and permission states exist.
6.  Destructive actions and recovery behavior are defined.
7.  Accessibility and responsive layout are checked.
8.  Tests cover the important success and failure paths.
9.  No visible control is inert.
10. No fake data is presented as real user data.
11. No success message is shown before the operation actually succeeds.
12. Related-module integrations are idempotent.
13. The feature has been reviewed on real devices or the best available
    platform test environment.
14. Known limitations are documented honestly.

A module must be reported as: - **Complete:** all required flows and
acceptance criteria pass. - **Partially complete:** some real flows
work; missing parts are explicitly listed. - **Blocked:** a dependency,
platform restriction, or missing configuration prevents
implementation. - **Not implemented:** no working implementation exists.

Never report "complete" for a mockup, static screen, local-only
simulation of a shared feature, or unconnected button.

------------------------------------------------------------------------

# 24. IMPLEMENTATION ORDER AND CODEX EXECUTION

Implement the whole product in a dependency-aware order. This is an
execution sequence, not permission to omit later modules.

## Phase A --- Repository audit and foundation

-   Inspect the existing repository, framework, code quality, and
    assets.
-   Map the current implementation against this specification.
-   Establish design tokens, navigation, localization, data layer,
    storage, sync abstraction, permissions, notification abstraction,
    and error handling.
-   Build the couple identity and pairing model.

## Phase B --- Core shared experience

-   Home dashboard.
-   Love Counter and milestones.
-   Shared Memories and albums.
-   Daily Check-in.
-   Love Ping.

## Phase C --- Planning and communication

-   Bucket List.
-   Couple Calendar.
-   Love Letter.
-   Time Capsule.

## Phase D --- Signature relationship world

-   Remote Couple Photobooth and editor.
-   Our Galaxy.
-   Relationship Tree.
-   Couple Avatar.
-   Distance Counter.

## Phase E --- Integration and polish

-   Cross-feature linking.
-   Activity feed.
-   Notifications.
-   Settings, privacy, export, deletion.
-   Monetization and entitlements per the original Master Prompt.
-   Performance and accessibility refinement.

## Phase F --- Verification and release preparation

-   Automated tests.
-   Manual two-account/two-device tests.
-   Android and iOS build validation.
-   Store configuration checklist.
-   Privacy and permission review.
-   Crash/error review.
-   Release notes and known limitations.

Codex must work autonomously through the implementation. Do not stop
after producing an architecture proposal or a checklist. Do not ask the
user to approve every ordinary implementation decision. Ask only when a
genuinely blocking product decision, secret, credential, external
account action, or irreversible operation is required. Use sensible
defaults for non-blocking details and document them.

------------------------------------------------------------------------

# 25. FINAL DELIVERY REPORT REQUIRED FROM CODEX

At the end, provide:

1.  **Feature completion matrix** for every module in this document,
    with Complete / Partial / Blocked / Not implemented.
2.  **What was actually implemented**, grouped by module.
3.  **Architecture summary**, including local persistence, shared sync,
    media storage, conflict handling, and security.
4.  **External setup required**, such as store configuration, provider
    credentials, entitlements, deep links, notification setup, or
    platform capabilities.
5.  **Test report**, with commands, pass/fail counts, and important
    manual scenarios.
6.  **Build report**, Android and iOS status, plus any platform-specific
    blockers.
7.  **Known limitations**, especially anything that is local-only or not
    truly synchronized between two partners.
8.  **Privacy and permission summary**, including camera, photos,
    notifications, and location.
9.  **Release readiness assessment**, with concrete remaining blockers.
10. **Next actions**, ordered by severity and impact.

Do not hide unfinished work behind optimistic language. Do not claim a
feature is production-ready if it has not been tested. Preserve the
existing app identity/package identifiers and follow the original Master
Prompt's technical and business constraints.

------------------------------------------------------------------------

# FINAL DIRECTIVE

Build Momiri as a coherent, polished, production-quality product for two
people. Treat every selected module in this specification as a real
product feature with complete user journeys, thoughtful interaction
design, persistent data, failure handling, privacy controls, and
cross-feature integration.

The goal is not to maximize the number of screens. The goal is to make
every feature genuinely useful, delightful, reliable, and complete.

**Read the entire specification, inspect the repository, create an
implementation plan internally, and then begin building. Do not stop at
planning.**
