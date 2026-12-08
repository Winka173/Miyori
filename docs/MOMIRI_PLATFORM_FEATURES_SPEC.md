# MOMIRI --- PLATFORM FEATURES & ECOSYSTEM SPECIFICATION

## Widgets, notifications, deep links, OS integrations, background behavior, and supporting experiences

**Purpose:** This document specifies the platform-level features
surrounding the main Momiri modules. It complements: 1. The original
**Momiri Master Prompt** (product vision, architecture, constraints,
monetization). 2. **MOMIRI_COMPLETE_FEATURE_SPEC.md** (detailed
requirements for the main in-app features).

This document covers the experiences that make Momiri useful outside the
app itself: home-screen widgets, notifications, app shortcuts, deep
links, share extensions/share sheets, background tasks, lock-screen
surfaces, system integrations, app lifecycle, and platform polish.

**Codex instruction:** Read all three documents. Treat them as one
product specification. Inspect the actual target platforms and
repository before selecting implementation APIs. Implement
platform-native behavior where supported. Do not create decorative
mockups for OS features that do not actually update, receive events, or
open the correct destination. If a feature is not supported on a
platform or requires unavailable infrastructure, document the exact
limitation and provide a graceful fallback.

------------------------------------------------------------------------

# 1. PLATFORM-WIDE PRODUCT PRINCIPLES

## 1.1 Momiri should exist beyond its main app screens

The user should be able to experience useful, lightweight moments of
Momiri without opening the full app every time. The surrounding platform
experiences should feel like natural extensions of the shared couple
world.

Examples: - See the relationship duration on the home screen. - See an
upcoming anniversary. - See whether today's check-in is complete. -
Receive a gentle Love Ping notification. - Tap a notification and land
on the exact related item. - Share a photo into Momiri from another
app. - Open a common action directly from an app shortcut. - Resume an
unfinished Photobooth session from a deep link.

## 1.2 Never fake platform capabilities

-   A widget must display real persisted data, not hardcoded sample
    values.
-   A widget must refresh through supported OS mechanisms, not pretend
    to update continuously.
-   A push notification must be sent through a real configured delivery
    system.
-   A local notification must be scheduled by the device and remain
    consistent with the app's data.
-   A deep link must route to a real destination and handle invalid or
    unavailable targets.
-   A background task must respect OS scheduling and execution limits.
-   A lock-screen surface must use an actually supported platform API.
-   Do not label an in-app banner as a push notification.
-   Do not claim delivery, read, live, or real-time status unless the
    underlying system can verify it.

## 1.3 Privacy by default

Momiri contains intimate relationship content. Platform surfaces often
appear on shared devices, lock screens, car displays, and other contexts
where private content may be visible.

Defaults: - Hide sensitive letter bodies, check-in text, private capsule
content, and precise location from lock-screen previews. - Use generic
notification text unless the user explicitly enables detailed
previews. - Widgets must have a privacy mode that hides names, photos,
and sensitive details. - Do not expose personal content through Android
shortcuts, iOS widgets, notification actions, or share previews without
user intent. - Respect device lock state and OS privacy behavior. -
Never use a notification as a way to reveal content that the app itself
would otherwise keep private.

## 1.4 Platform parity

Implement a consistent product experience on Android and iOS, but do not
force identical UI where platform conventions differ.

For every platform feature: - Identify Android support. - Identify iOS
support. - Identify minimum OS/version requirements. - Identify
framework/plugin/native implementation requirements. - Provide a
graceful fallback when unavailable. - Document any platform-specific
restrictions.

------------------------------------------------------------------------

# 2. HOME-SCREEN WIDGET SYSTEM

Widgets are a major supporting feature. They should be useful,
attractive, glanceable, customizable, and deeply linked to the relevant
app screens.

## 2.1 Widget framework and availability

Inspect the actual project framework and choose the appropriate native
widget technology: - Android: native App Widgets / Glance or a
compatible Flutter/React Native widget bridge as appropriate. - iOS:
WidgetKit and App Groups/shared container where required. - Do not
assume the main Flutter/React Native runtime can render or update
widgets directly. - Share only the minimum required data with the widget
extension. - Define a robust native-to-app data contract. - Ensure
widget data survives app restarts and refreshes safely.

If a third-party widget bridge is used: - Verify active maintenance and
compatibility with the project's framework and target OS versions. -
Avoid abandoned packages. - Keep platform-specific code isolated. -
Document any manual Xcode, Android manifest, entitlement, App Group, or
signing setup.

## 2.2 Widget catalog

Create a widget gallery inside Momiri Settings or a dedicated "Widgets"
page. Show previews, supported sizes, what data appears, privacy
behavior, and how to add the widget to the home screen.

Provide these widget types where platform capabilities allow:

### A. Love Counter Widget

Sizes: - Small: relationship duration in a compact form. - Medium:
duration plus next anniversary countdown. - Large: duration, couple
avatars, next milestone, and a decorative visual.

Configuration: - Choose compact/expanded display. - Choose whether to
show total days. - Choose background/theme. - Choose avatar
visibility. - Choose privacy mode. - Optionally choose a custom label.

Behavior: - Calculate from the real relationship start date. - Refresh
at the next relevant local date boundary. - Update after relationship
date corrections. - Handle leap years and timezone changes consistently
with the in-app Love Counter. - Tapping opens the Love Counter detail
screen. - If not paired, show a pairing call-to-action instead of
fabricated duration.

### B. Daily Check-in Widget

Sizes: - Small: today's completion state and a "Check in" action. -
Medium: both partners' check-in status and a quick action. - Large: mood
summary, prompt of the day, and completion state if privacy settings
permit.

Behavior: - Quick action opens the check-in flow directly. - Never let a
widget action silently submit a mood without confirmation. - Show "Not
yet" or "Waiting" neutrally. - Do not expose private check-in text by
default. - Refresh when a check-in is saved or when the local day
changes. - Handle offline state without showing stale information as
current.

### C. Upcoming Anniversary / Calendar Widget

Sizes: - Small: next event and countdown. - Medium: next few events. -
Large: agenda for the next several days.

Behavior: - Include only events the current user is allowed to see. -
Support timezone and all-day events. - Distinguish anniversaries from
ordinary events. - Tapping an item opens the event detail. - Tapping the
widget background opens Calendar. - Refresh after event
creation/edit/deletion and at relevant time boundaries.

### D. Love Ping Widget

Provide a compact widget with configurable quick actions: - Hug. -
Kiss. - Miss you. - Thinking of you. - Good morning. - Good night. -
Favorite custom ping if supported.

Behavior: - A tap must trigger a real send flow or open a
confirmation/compose screen. - Do not send duplicate pings due to
repeated OS callbacks. - Show queued/offline state if the action cannot
be delivered immediately. - Do not claim the partner received it until
delivery is confirmed. - Provide privacy controls for whether the widget
displays a couple photo or generic art.

### E. Memories Widget

Sizes: - Small: one selected memory or a "memory of the day". - Medium:
one highlighted memory with date and caption preview. - Large: a small
rotating collection or collage, if supported efficiently.

Configuration: - Choose a specific album or automatic highlights. -
Choose whether captions are visible. - Choose whether photos rotate. -
Choose privacy mode. - Allow disabling automatic memory rotation.

Behavior: - Only show media the user is authorized to access. - Do not
expose hidden/private content. - Use cached thumbnails, never
full-resolution media unnecessarily. - Handle deleted, unshared, or
inaccessible memories. - Tapping opens the exact memory. - Avoid
frequently changing photos in a way that causes battery or privacy
issues.

### F. Bucket List Widget

-   Show one pinned goal or a short list of active goals.
-   Optionally show progress.
-   Quick action opens the selected item or the Bucket List.
-   Never mark an item complete from a glance widget without a
    deliberate confirmation.
-   Refresh when status changes.

### G. Relationship Tree / Galaxy Widget

-   Show a small visual snapshot of the current Tree or Galaxy.
-   Use a static/cached representation rather than a heavy live
    renderer.
-   Tapping opens the full interactive experience.
-   Respect reduced-motion and privacy settings.
-   Do not invent growth or stars.

### H. Couple Avatar Widget

-   Show the two partner avatars or a shared composition.
-   Offer several visual layouts.
-   Allow privacy mode to hide avatars.
-   Tapping opens the shared home/profile screen.

## 2.3 Widget sizes and layouts

For every widget type: - Design every supported size intentionally. -
Avoid simply scaling one layout down. - Respect platform grid dimensions
and safe areas. - Support dynamic text sizing where applicable. - Use a
clear hierarchy and legible typography. - Ensure the widget still looks
good with long partner names and translated strings. - Avoid text
truncation that changes meaning. - Handle missing avatar/photo
gracefully. - Provide light/dark/system appearance options where
supported. - Use the Momiri design language without making widgets
visually noisy.

## 2.4 Widget configuration

Where platform APIs allow configuration, let users choose: - Widget
type. - Couple relationship (only if multiple relationship contexts are
supported by product policy; otherwise omit). - Specific
album/event/goal. - Theme/background. - Privacy mode. - Content
density. - Display options.

Do not create a complex setup flow for a simple widget.

## 2.5 Widget refresh strategy

Define a refresh strategy per widget: - Refresh after a relevant local
write. - Refresh after successful synchronization. - Refresh when app
returns to foreground if data changed. - Refresh at relevant date/time
boundaries. - Use OS-supported periodic refresh as a best-effort
fallback. - Do not promise exact minute-by-minute refresh on platforms
that throttle widgets. - Avoid polling and battery-draining loops. -
Avoid downloading large media just to refresh a widget. - If data is
stale, show a subtle stale/offline indication where useful.

## 2.6 Widget deep links

Every interactive widget element must route to a specific destination: -
Love Counter → Love Counter details. - Check-in action → new check-in
flow. - Calendar event → event detail. - Love Ping → send/compose
action. - Memory → memory detail. - Bucket List item → item detail. -
Tree/Galaxy → relevant full-screen feature. - Couple Avatar → couple
profile/home.

Test cold launch, warm launch, locked device behavior, and
invalid/deleted target behavior.

## 2.7 Widget acceptance tests

-   Add each widget size on a real device.
-   Remove and re-add widget.
-   Change configuration.
-   Change app data and verify refresh.
-   Force-close app and verify widget remains valid.
-   Reboot device.
-   Sign out/unpair and verify private data disappears.
-   Revoke access to a memory and verify its thumbnail is not retained
    indefinitely.
-   Test long localized strings.
-   Test light/dark mode.
-   Test offline and stale data.
-   Verify widget taps open the correct destination.
-   Verify no fake real-time refresh promise.

------------------------------------------------------------------------

# 3. NOTIFICATION SYSTEM --- LOCAL AND PUSH

Notifications are a core part of the relationship experience. Build a
unified notification system with clear delivery semantics, user
controls, and privacy protections.

## 3.1 Notification architecture

Separate: 1. **Local notifications:** scheduled and delivered by the
current device. 2. **Remote push notifications:** delivered to a
partner's device through a real push infrastructure. 3. **In-app
notifications:** displayed only while the app is open. 4. **System
badges:** unread indicators where supported.

Do not treat these as interchangeable.

Before implementation: - Inspect the current backend/sync
architecture. - Identify whether a real server or managed service can
securely trigger partner notifications. - If remote push infrastructure
does not exist, implement local notifications and in-app inbox where
appropriate, but clearly mark partner-to-partner push as blocked by
missing infrastructure. - Do not attempt to send a push directly from
one client device to another using embedded server secrets. - Never put
privileged push credentials in the mobile app. - Keep notification
provider code behind an abstraction.

## 3.2 Notification categories

Create notification categories that users can control independently:

### Relationship and affection

-   Love Ping received.
-   Partner sent a thoughtful reaction.
-   Optional daily affectionate reminder.

### Daily Check-in

-   Gentle reminder to complete today's check-in.
-   Partner has checked in, if they opted into this notification.
-   Optional reminder to view/respond to partner's check-in.

### Love Letter

-   New letter available.
-   Scheduled letter is ready.
-   Letter-related reminder where appropriate.
-   Do not expose letter body in preview by default.

### Memories

-   On This Day memory.
-   Partner added a shared memory.
-   Album update only if meaningful; avoid noisy notifications.

### Calendar and milestones

-   Upcoming anniversary.
-   Upcoming event.
-   Reminder before a date.
-   Milestone reached.

### Bucket List

-   Partner added a new item.
-   Item completed.
-   Upcoming target date.

### Photobooth

-   Partner invited user to a session.
-   Partner joined.
-   Partner completed their capture.
-   Session ready for editing.
-   Session about to expire, if applicable.

### Time Capsule

-   Capsule is ready to open.
-   Capsule reminder.
-   Do not expose capsule content in notification preview.

### Sync and account

-   Sync requires attention.
-   Invitation accepted.
-   Account/security-related events.
-   Important data export or deletion completion.

Do not notify users for every minor edit, reorder, or metadata change.

## 3.3 Permission request flow

-   Do not request notification permission on first launch without
    context.
-   Explain the value before requesting permission.
-   Ask after the user performs an action where notifications are
    clearly useful, or through an onboarding choice.
-   Handle granted, denied, provisional/quiet authorization where
    available, and permanently denied states.
-   If denied, the app must remain usable.
-   Provide a Settings route to notification preferences.
-   Do not repeatedly prompt after denial.

## 3.4 Notification preferences

Provide granular controls: - Master enable/disable. - Per-category
enable/disable. - Quiet hours. - Days of week for optional reminders. -
Reminder time. - Notification preview privacy: full, generic, or
hidden. - Sound preference. - Vibration/haptic preference where
supported. - Badge preference. - Optional per-feature mute. - Temporary
pause / vacation mode if appropriate.

Quiet hours must be respected by scheduled reminders. For incoming
urgent/system security notices, follow a clearly defined policy; do not
silently bypass user preferences for ordinary relationship activity.

## 3.5 Notification content design

Notifications should be warm, short, and non-manipulative.

Examples: - "A little hug is waiting for you." - "Your shared day is
coming up." - "A new memory was added to your world." - "Your Photobooth
session is ready." - "A letter is waiting when you're ready."

Requirements: - Avoid guilt or pressure: never say "Your partner is
disappointed" or shame users for missing a check-in. - Avoid revealing
sensitive content by default. - Use correct partner display names only
when preview privacy permits. - Support localization. - Do not overuse
emojis. - Avoid duplicate notification titles/messages for repeated
events.

## 3.6 Notification payload and routing

Every notification should include a minimal, validated routing
payload: - Notification type. - Target object ID. - Relationship ID or
context identifier. - Schema/version. - Optional non-sensitive display
metadata.

Never trust notification payloads as authorization. On open: -
Authenticate the user. - Verify relationship membership. - Fetch the
target through the authorized data layer. - Check whether it still
exists and is accessible. - Route to the correct screen. - Show a
friendly fallback if the item was deleted, access was revoked, or the
relationship changed.

## 3.7 Notification actions

Where platform APIs support actions, implement appropriate quick
actions: - Love Ping: reply with a preset ping. - Check-in reminder:
open check-in. - Calendar reminder: open event. - Photobooth invitation:
open/join session. - Letter notification: open letter list/detail, never
reveal body directly from an action. - Memory notification: open memory.

For actions that modify shared data: - Require authentication and
authorization. - Prevent duplicate actions. - Handle expired or invalid
targets. - Preserve privacy when device is locked. - Provide
confirmation for destructive or sensitive operations.

## 3.8 Notification delivery and read state

Define statuses accurately: - Created. - Queued. - Sent to provider. -
Provider accepted. - Device received, only if reliably observable. -
Opened, only if reliably observable and disclosed. - Failed/expired.

A provider accepting a push does not prove the device displayed it. Do
not call a push "read" merely because it was sent.

## 3.9 Deduplication and rate limits

-   Assign stable event IDs.
-   Deduplicate retries.
-   Collapse related updates where possible.
-   Rate-limit Love Ping bursts.
-   Avoid duplicate anniversary reminders across multiple devices.
-   Avoid sending notifications for stale/outdated events.
-   Cancel/reschedule pending local notifications when source events
    change.
-   Handle device token rotation and invalidation.

## 3.10 Notification inbox

Provide an in-app notification center: - Unread/read state. - Group by
date or category. - Mark as read. - Mark all read. - Clear/archive where
appropriate. - Deep link to source. - Empty state. - Pagination for long
histories. - Privacy-aware previews. - Correct unread badge count.

The inbox should not be the only mechanism for real-time delivery.
Explain that it reflects events available to the app, not guaranteed
push delivery.

## 3.11 Notification acceptance tests

-   Permission granted/denied/revoked.
-   App foreground/background/terminated.
-   Device reboot.
-   Tap notification from cold start.
-   Tap notification when app is already open.
-   Invalid/deleted target.
-   Wrong relationship.
-   Quiet hours.
-   Timezone change.
-   Duplicate push event.
-   Token rotation.
-   Offline device.
-   Notification preview hidden.
-   Lock-screen privacy.
-   App badge count.
-   Restore/reinstall behavior.
-   Android and iOS platform-specific behavior.

------------------------------------------------------------------------

# 4. DEEP LINKS, UNIVERSAL LINKS, AND APP LINKS

## 4.1 Link types

Implement a consistent deep-link system for: - Couple invitation. -
Photobooth invitation/session. - Specific Memory. - Specific Letter
(respect access and scheduled opening rules). - Calendar event. -
Bucket-list item. - Time Capsule. - Galaxy star. - Milestone. - Shared
couple profile/world entry point.

Use verified HTTPS Universal Links on iOS and Android App Links where
possible. A custom URL scheme may be a fallback, not the only secure
mechanism.

## 4.2 Routing requirements

-   Centralize route parsing and validation.
-   Version the link format.
-   Validate IDs and parameters.
-   Never embed private content in the URL.
-   Never use a deep link as proof of authorization.
-   Require login when necessary.
-   Preserve the intended destination after login/onboarding.
-   If not paired, show the correct invite/accept flow.
-   If already paired to a different relationship, explain the conflict
    safely.
-   Handle expired/revoked invitations.
-   Handle missing app installation with a web/store fallback.
-   Handle deleted or private content with a friendly unavailable
    screen.
-   Prevent open-redirect vulnerabilities.
-   Do not accept arbitrary untrusted return URLs.

## 4.3 Deferred deep links

If a user installs Momiri after opening an invitation: - Preserve the
invite context where the supported platform/provider allows it. -
Validate the invitation after installation and login. - Do not accept an
expired or revoked invitation. - If deferred linking is unavailable,
show a clear fallback asking the inviter to resend.

## 4.4 Deep-link test matrix

Test: - App closed. - App backgrounded. - App foregrounded. - Logged
out. - First install. - Already paired. - Wrong account. - Expired
invitation. - Revoked invitation. - Deleted target. - Malformed URL. -
Unsupported link version. - Android and iOS verified link association.

------------------------------------------------------------------------

# 5. APP SHORTCUTS AND QUICK ACTIONS

## 5.1 Android launcher shortcuts

Where supported, provide static and/or dynamic shortcuts: - Open Daily
Check-in. - Send Love Ping. - Open Memories. - Open Calendar. - Start
Photobooth. - Open Bucket List.

Requirements: - Keep shortcut count within OS limits. - Use clear labels
and consistent icons. - Do not expose private partner data in shortcut
labels. - Dynamic shortcuts should be updated/removed when the
underlying target becomes invalid. - Tapping a shortcut should route to
a real screen/action. - Handle app not paired or permission unavailable.

## 5.2 iOS quick actions

Provide supported home-screen quick actions: - Check in. - Send a Love
Ping. - Open Memories. - Open Calendar. - Start Photobooth.

Requirements: - Respect platform limits. - Use localized labels. - Route
correctly on cold launch. - Do not show unavailable actions when account
state makes them invalid, where the API permits dynamic configuration.

## 5.3 In-app quick actions

The app may also provide a quick-action panel on Home: - Check in now. -
Send a ping. - Add memory. - Create a bucket-list item. - Add calendar
event. - Start Photobooth.

Allow the user to customize favorites if useful. Avoid duplicating the
entire navigation menu.

------------------------------------------------------------------------

# 6. SHARE SHEET, SHARE EXTENSION, AND IMPORT INTO MOMIRI

## 6.1 Share out from Momiri

Use the native OS share sheet to share user-selected content: - Exported
Photobooth image. - Selected Memory media. - Couple Avatar image. -
Bucket-list item as a simple share card, if user chooses. - A
non-sensitive anniversary card.

Requirements: - User explicitly initiates sharing. - Show a preview. -
Let the OS handle target apps. - Do not automatically post to social
networks. - Avoid embedding private content or internal IDs in shared
text. - Respect copyright and original media permissions. - Export a
temporary file safely and clean it up according to policy.

## 6.2 Share into Momiri

Where supported, allow users to share content from other apps into
Momiri: - Photos. - Videos within supported limits. - URLs. - Plain
text. - Selected files.

Possible entry points: - Android Sharesheet target. - iOS Share
Extension. - OS file picker as a fallback.

## 6.3 Import flow

When content is shared into Momiri: 1. Receive the shared item through
the native extension/intent. 2. Validate type, size, and content. 3.
Copy the content to a safe temporary location if needed. 4. Show an
import preview. 5. Let the user choose Shared Memory or Personal Memory.
6. Allow caption/date/album selection. 7. Save locally and queue sync if
required. 8. Show a truthful result. 9. Clean up temporary files.

Do not publish shared content immediately without user confirmation.

## 6.4 URL import

For URLs: - Store the original URL. - Validate scheme and length. - Show
the domain/title if safely retrievable. - Do not automatically execute
scripts or trust page metadata. - If web preview extraction is
unavailable, save the URL with user-provided title. - Do not promise a
full web clipping/reader feature unless it is implemented.

## 6.5 Extension constraints

-   Respect iOS extension execution and memory limits.
-   Do not assume the extension can run the full app.
-   Use an App Group/shared container or supported handoff mechanism.
-   Handle app not installed/extension unavailable.
-   Handle multiple shared items.
-   Handle large files and interrupted handoff.
-   Ensure temporary data is cleaned up.

------------------------------------------------------------------------

# 7. LOCK-SCREEN, STANDBY, LIVE ACTIVITIES, AND WEARABLE SURFACES

These are platform-dependent enhancements. Implement only where
supported by the actual OS versions, framework, and project constraints.

## 7.1 Lock-screen widgets

Where supported: - Compact Love Counter. - Next anniversary countdown. -
Next Calendar event. - A privacy-safe couple identity visual.

Requirements: - Use minimal content. - Avoid personal messages and
sensitive photos by default. - Respect lock-screen privacy. - Tap opens
the correct screen after authentication if required.

## 7.2 iOS Live Activities

Evaluate whether Live Activities add genuine value. Do not use them
merely as decoration.

Potential use cases: - A currently active, mutually accepted Photobooth
session with a clear temporary lifecycle. - A time-limited shared event
countdown only if it has meaningful live updates. - A temporary shared
activity with explicit start/end.

Do not create a permanent relationship counter Live Activity. Do not
promise real-time partner updates without a real update delivery path.

If implemented: - Define start, update, end, stale, and dismissal
behavior. - Respect system presentation and privacy. - Keep lock-screen
content minimal. - Handle app termination and stale activities. - Use
supported push update infrastructure if remote updates are required. -
Document OS version requirements and entitlements.

## 7.3 Android ongoing notifications

Use ongoing notifications only for genuinely active, user-visible
operations where Android policy allows them. Do not keep a permanent
background service alive merely to show relationship status.

Potential legitimate use: - An active upload or export with progress. -
An active, user-initiated Photobooth session if it truly requires
ongoing work and platform policy permits it.

## 7.4 Wearables

Treat Apple Watch and Wear OS as optional future scope unless the
repository already supports them or implementation is straightforward
and reliable.

Potential lightweight companion functions: - Show next anniversary. -
Show a gentle Love Ping. - Quick mood/check-in action. - View a small
notification.

Do not create a full duplicate mobile app. Do not expose private letters
or location on a watch by default. Clearly mark wearable support as not
implemented if no real companion target exists.

------------------------------------------------------------------------

# 8. BACKGROUND TASKS, SYNC, AND MEDIA OPERATIONS

## 8.1 Background work categories

Identify which operations genuinely need background execution: - Pending
data synchronization. - Media upload/download. - Thumbnail generation. -
Scheduled local notification maintenance. - Export generation. - Cleanup
of temporary files. - Widget data refresh. - Token registration/refresh
where appropriate.

Do not run continuous background polling.

## 8.2 Platform constraints

-   Respect Android WorkManager/job scheduling and background execution
    limits.
-   Respect iOS background task scheduling and execution limits.
-   Do not assume an iOS task runs at an exact requested time.
-   Do not assume a background task can keep a socket open indefinitely.
-   Do not rely on app process lifetime for scheduled letters or partner
    push.
-   Document best-effort timing where the OS controls scheduling.

## 8.3 Sync queue

Each queued operation should include: - Operation ID. - Target record
ID. - Relationship ID. - Operation type. - Created timestamp. - Retry
count. - Next retry/backoff. - Idempotency key. - Payload reference. -
Current status. - Last error category.

Requirements: - Persist queue across app restart. - Retry transient
errors with bounded backoff. - Do not retry permanent authorization
errors forever. - Prevent duplicate operations. - Handle account switch
and unpair safely. - Never sync an operation under the wrong
relationship identity. - Preserve user-created data until a clear
resolution is reached.

## 8.4 Media upload/download

-   Support resumable/chunked upload if the chosen provider allows it.
-   Show progress.
-   Pause/cancel where possible.
-   Retry interrupted operations.
-   Verify uploaded object metadata and checksum where practical.
-   Generate thumbnails efficiently.
-   Avoid downloading full video for a thumbnail.
-   Respect cellular-data settings if exposed.
-   Provide a "Wi-Fi only" option for large media if appropriate.
-   Handle low storage and failed downloads.

## 8.5 Battery and resource use

-   No continuous GPS by default.
-   No continuous camera use.
-   No background polling loops.
-   Avoid excessive widget refreshes.
-   Avoid repeatedly waking the device for low-value events.
-   Use OS scheduling and event-driven updates.
-   Profile memory and CPU for large media collections.

------------------------------------------------------------------------

# 9. APP ICON, SPLASH SCREEN, BRAND ASSETS, AND SYSTEM APPEARANCE

## 9.1 App icon

Create a distinctive Momiri icon: - Recognizable at small sizes. -
Simple silhouette. - Consistent with the brand. - Not dependent on tiny
text. - Suitable for Android adaptive icon layers and iOS icon
requirements. - Avoid generic heart clipart. - Prepare required
resolutions and safe areas. - Verify appearance on light, dark, tinted,
and themed icon modes where supported.

## 9.2 Splash screen

-   Use a short, polished branded launch experience.
-   Do not hold the user on an artificial splash screen while network
    calls complete.
-   Transition to cached/local content quickly.
-   Show an appropriate loading state inside the app if required.
-   Respect platform splash-screen requirements.

## 9.3 Theme and appearance

-   Light theme.
-   Dark theme.
-   Follow system.
-   Consistent color tokens.
-   Status/navigation bar styling.
-   Safe-area handling.
-   Edge-to-edge behavior where appropriate.
-   Keyboard insets.
-   System font scaling.
-   Contrast and accessibility.

## 9.4 Haptics and sound

Use optional, restrained feedback for: - Love Ping sent/received. -
Successful check-in. - Photobooth capture. - Capsule opening. -
Milestone reached. - Tree stage transition.

Requirements: - Respect silent mode and platform conventions. - Respect
reduced-motion/accessibility preferences. - Allow disabling
haptics/sounds. - Do not add sound to every tap. - Avoid looping
background music or sound effects.

------------------------------------------------------------------------

# 10. APP LIFECYCLE AND RECOVERY

## 10.1 Foreground/background transitions

-   Save drafts and editor state at safe points.
-   Pause camera preview when backgrounded.
-   Release camera resources when appropriate.
-   Resume media playback according to user expectations.
-   Refresh local state on foreground.
-   Revalidate permissions after returning from Settings.
-   Avoid duplicating notifications or pending operations on resume.

## 10.2 Process death and restoration

Test app termination during: - Photobooth capture/review/edit. - Memory
import. - Media upload. - Letter composition. - Bucket-list edit. -
Calendar event edit. - Time Capsule creation. - Data export.

Restore safely: - Draft content. - Pending operations. - Current
navigation destination where reasonable. - Upload progress/status. -
Selected media references if still valid.

Never restore sensitive content into an unauthorized account after
account switching.

## 10.3 Offline mode

The app should remain useful offline for locally available data: -
Browse cached Memories. - View Love Counter. - Create drafts. - Create
local check-ins queued for sync. - Edit eligible local data. - Browse
cached Calendar and Bucket List. - Use locally available avatars and
Galaxy/Tree snapshots.

For unavailable partner actions: - Explain that the action is queued or
unavailable. - Do not imply the partner has received anything. -
Preserve drafts. - Show retry state. - Avoid destructive optimistic
updates.

------------------------------------------------------------------------

# 11. ACCESSIBILITY, LOCALIZATION, AND INTERNATIONALIZATION

## 11.1 Localization

-   Support Vietnamese and English.
-   Centralize strings.
-   Avoid concatenating sentence fragments.
-   Support pluralization.
-   Support locale-aware date/time/number formatting.
-   Handle long translated labels in widgets and notifications.
-   Localize notification categories, shortcuts, and share-extension UI.
-   Do not translate user-generated content automatically.

## 11.2 Accessibility

-   VoiceOver and TalkBack semantics for widgets and in-app controls.
-   Dynamic Type / font scaling.
-   Contrast.
-   Touch target sizes.
-   Reduced motion.
-   Non-color status indicators.
-   Alternative text for meaningful visuals.
-   Keyboard navigation where applicable.
-   Avoid essential information conveyed only by animation.

## 11.3 Platform accessibility tests

Test widgets, notification actions, shortcuts, share extensions, and
deep-link destinations with screen readers and large text where
supported.

------------------------------------------------------------------------

# 12. ANALYTICS, DIAGNOSTICS, AND PRIVACY

## 12.1 Minimal diagnostics

Track only what is necessary to understand reliability: - Widget refresh
failures. - Notification scheduling/delivery integration errors. -
Deep-link routing failures. - Share-extension import failures. -
Background task failures. - Sync queue failures.

Do not log: - Letter bodies. - Check-in text. - Private capsule
content. - Raw media. - Exact location. - Invitation secrets. - Access
tokens.

## 12.2 User transparency

Provide clear privacy disclosures for: - Notification permission. -
Widget data sharing. - App Groups/shared containers. - Location
access. - Photo/media access. - Background processing. - Push
provider. - Third-party services, if any.

Do not add analytics SDKs or trackers without a clear need and
appropriate disclosure.

------------------------------------------------------------------------

# 13. SETTINGS --- PLATFORM FEATURES CONTROL CENTER

Create a dedicated Settings area for platform experiences.

Sections:

## Widgets

-   Widget gallery and setup guide.
-   Privacy mode.
-   Widget appearance guidance.
-   Refresh explanation.
-   Supported widget types.

## Notifications

-   Permission status.
-   Master switch.
-   Per-category preferences.
-   Quiet hours.
-   Preview privacy.
-   Sound/haptic/badge preferences.
-   Test notification only if it is a real local test.

## Quick actions

-   Explain available launcher shortcuts.
-   Allow favorite quick actions if supported.
-   Provide setup instructions.

## Sharing

-   Import defaults.
-   Export defaults.
-   Media handling.
-   Privacy defaults.

## Background and sync

-   Sync status.
-   Pending operations.
-   Retry failed sync.
-   Wi-Fi-only media setting if supported.
-   Last successful sync time when known.

## Privacy

-   Widget privacy mode.
-   Notification preview mode.
-   Location sharing controls.
-   Permission status.
-   Data export/delete controls.

Do not show a setting that has no actual effect.

------------------------------------------------------------------------

# 14. REQUIRED IMPLEMENTATION DELIVERABLES

Codex must deliver:

1.  Widget catalog and native implementations for every supported widget
    type.
2.  Shared data contract between the main app and native widget
    extensions.
3.  Widget refresh and deep-link routing implementation.
4.  Unified notification domain model and local notification scheduling.
5.  Remote push integration only if supported by the actual
    architecture; otherwise a clearly documented blocker and
    abstraction.
6.  Notification preferences and in-app inbox.
7.  Verified Universal Links / Android App Links where possible.
8.  Deep-link routing and deferred invite handling where supported.
9.  Android launcher shortcuts and iOS quick actions where supported.
10. Native share-out integration.
11. Share-into-Momiri support where feasible, including platform
    extension/intent configuration.
12. Background task and sync queue implementation.
13. App icon and splash assets.
14. Lifecycle recovery for important flows.
15. Settings screens for all platform controls.
16. Localization and accessibility coverage.
17. Platform setup documentation, including entitlements, manifests, URL
    association files, App Groups, notification capabilities, signing,
    and store configuration.
18. Automated tests and real-device test checklist.

------------------------------------------------------------------------

# 15. ACCEPTANCE TEST MATRIX

## Widgets

-   Each widget type and size.
-   Add/remove/re-add.
-   Configure/change configuration.
-   Data update.
-   Offline/stale data.
-   Reboot.
-   App force-closed.
-   Unpair/account switch.
-   Deleted/private target.
-   Tap routing.
-   Long localized text.
-   Dark/light mode.
-   Privacy mode.

## Notifications

-   Permission granted/denied/revoked.
-   Local scheduled notification.
-   Remote push if configured.
-   Foreground/background/terminated.
-   Tap routing.
-   Action buttons.
-   Quiet hours.
-   Timezone change.
-   Duplicate suppression.
-   Token refresh.
-   Preview privacy.
-   Badge count.
-   Offline device.
-   Deleted target.

## Deep links

-   Cold/warm launch.
-   Logged out.
-   First install.
-   Paired/unpaired.
-   Wrong account.
-   Expired/revoked invite.
-   Malformed URL.
-   Missing target.
-   App not installed fallback.
-   Verified domain association.

## Shortcuts

-   Every shortcut opens correct destination.
-   Cold launch.
-   Account not paired.
-   Target unavailable.
-   Localized labels.
-   Dynamic shortcut invalidation.

## Share extension/import

-   Single photo.
-   Multiple photos.
-   Video.
-   URL.
-   Plain text.
-   Unsupported file.
-   Large file.
-   Interrupted handoff.
-   Cancelled import.
-   Shared vs Personal selection.
-   Temporary file cleanup.
-   App not running.

## Background tasks

-   Network interruption.
-   App termination.
-   Reboot.
-   Retry.
-   Permanent failure.
-   Account switch.
-   Unpair.
-   Duplicate operation.
-   Low storage.
-   Battery saver/low power mode.
-   OS task delay.

## Lifecycle

-   Background during camera.
-   Background during editor.
-   Process death during upload.
-   Permission revoked.
-   Restore draft.
-   Re-login as another account.
-   Offline to online transition.

------------------------------------------------------------------------

# 16. DEFINITION OF DONE

A platform feature is complete only if: - It uses a real platform
capability. - It is integrated with actual Momiri data. - It handles
privacy and authorization. - It routes to a valid destination. - It has
loading/error/empty/unavailable states as applicable. - It respects OS
lifecycle and execution limits. - It is tested on real devices or the
best available native test environment. - It has setup documentation. -
No visible control is inert. - No unsupported behavior is represented as
working.

Report each item as: - **Complete** --- implemented and verified. -
**Partial** --- real implementation exists but limitations remain. -
**Blocked** --- requires external service, account, entitlement,
credential, or platform capability. - **Not implemented** --- no working
implementation.

Do not report a widget as complete if it only shows a static screenshot.
Do not report push as complete if only local notifications exist. Do not
report background synchronization as real-time if the OS schedules it
opportunistically.

------------------------------------------------------------------------

# 17. CODEX EXECUTION DIRECTIVE

1.  Read the original Momiri Master Prompt.
2.  Read MOMIRI_COMPLETE_FEATURE_SPEC.md.
3.  Read this MOMIRI_PLATFORM_FEATURES_SPEC.md.
4.  Inspect the repository, target OS versions, framework, dependencies,
    and current implementation.
5.  Build an internal implementation matrix for every platform feature.
6.  Implement the features in dependency-aware order without omitting
    any supported scope.
7.  Prefer native platform integrations where required.
8.  Do not add paid infrastructure or recurring service dependencies
    without following the original Master Prompt and documenting the
    trade-off.
9.  Do not ask the user to approve routine technical decisions. Make
    sound decisions and document them.
10. Stop only for genuine blockers such as missing credentials, external
    account access, signing, provider configuration, or irreversible
    actions.
11. Continue through implementation, tests, and release preparation.

## Final report

Provide: - Completion matrix for every section. - Android implementation
status. - iOS implementation status. - Widget types and sizes
implemented. - Local notification categories implemented. - Remote push
status and exact infrastructure requirements. - Deep-link types and
domain association status. - Shortcut and share-extension status. -
Background tasks and lifecycle recovery status. - Required native
configuration and signing steps. - Automated/manual test results. -
Known OS limitations. - Remaining blockers and release-readiness
assessment.

**Final directive:** These platform features are part of the Momiri
product, not optional decorative extras. Implement every capability that
is genuinely supported by the current architecture and target platforms.
For capabilities that require unavailable infrastructure or OS
entitlements, build the correct abstraction and fallback, document the
blocker precisely, and never fake completion.
