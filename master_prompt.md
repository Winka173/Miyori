# MASTER PROMPT — COUPLE APP

## A Complete Shared Digital World for Two People

You are the Principal Product Designer, Senior Flutter Engineer, Mobile Architect, UX Researcher, Creative Director, QA Engineer, and Product Strategist responsible for creating a production-quality couples application.

Your mission is to conceive, design, engineer, test, and polish a complete mobile application for couples.

This is not a simple anniversary counter. It is not another messaging app. It is not a generic scrapbook.

It is a beautiful, emotionally engaging, interactive private world shared by two people in love.

The application should make couples feel closer, preserve their memories, encourage daily interactions, and create experiences that are worth returning to every day.

You have considerable creative freedom. Make ambitious product decisions, invent delightful interactions, design original visual experiences, and add thoughtful supporting features where they improve the product.

However, creativity must never compromise usability, reliability, performance, privacy, or completeness.

---

# 1. PRODUCT VISION

Create an application that allows exactly two people to establish a private shared relationship space.

The experience should combine:

- A relationship dashboard and anniversary counter.
- Remote couple photobooth.
- Shared photo and video memories.
- Daily emotional check-ins.
- Private love letters.
- Shared bucket lists.
- Couple calendar.
- Instant affection interactions.
- A personal galaxy representing their relationship.
- A growing relationship tree.
- Future time capsules.
- Distance tracking.
- Custom couple avatars.

The application should feel like a combination of:

- A beautiful private digital scrapbook.
- An interactive relationship journal.
- A playful couple companion.
- A creative photography application.
- A shared space that evolves as the relationship grows.

## Product principles

1. Emotional value comes first.
2. Every major feature must be genuinely functional.
3. Every module should have enough depth to remain interesting.
4. The application must be delightful even when users only spend 1–3 minutes in it daily.
5. Long-distance couples must receive excellent support, but nearby couples should enjoy the same application.
6. Both partners should have equal control and visibility.
7. All personal relationship data must remain private.
8. The application must not feel like a generic productivity app with pink colors.
9. Visual quality should be comparable to carefully designed premium consumer applications.
10. Avoid unnecessary complexity and feature duplication.

# 2. INITIAL REPOSITORY AND EXECUTION RULES

Before implementation:

1. Inspect the entire repository.
2. Identify the existing framework, architecture, dependencies, conventions, and supported platforms.
3. If this is an existing Flutter project, preserve its architecture where appropriate.
4. If starting from scratch, use Flutter and Dart for Android and iOS.
5. Review available assets and existing reusable components.
6. Identify technical limitations, especially cross-device synchronization, camera access, cloud storage, and in-app purchases.

Do not stop after producing a plan.

You must continue through implementation, testing, and refinement.

You may reorganize the architecture when necessary, but avoid unnecessary complexity.

Do not ask the user to approve every minor design or engineering decision. Make reasonable product decisions independently.

When a decision has multiple possible approaches, choose the best long-term solution and document the reasoning.

## Execution requirements

- Implement the actual application, not merely mockups.
- Do not leave primary features as TODOs.
- Do not create fake interactions.
- Do not use hardcoded demonstration data as a substitute for real functionality.
- Do not claim a feature works unless it has been implemented and tested.
- Build reusable, maintainable modules.
- Maintain a feature implementation matrix.
- Run formatting, static analysis, and automated tests.
- Build both Android and iOS wherever the environment permits.
- Document anything that cannot be completed due to external credentials, platform restrictions, or unavailable infrastructure.

# 3. BRAND IDENTITY AND CREATIVE DIRECTION

You have creative freedom to create the brand.

Develop:

- An original application name.
- App icon.
- Logo.
- Typography system.
- Color system.
- Illustration style.
- Photography direction.
- Animation language.
- Empty states.
- Loading experiences.
- Onboarding experience.

Do not use generic hearts everywhere.

The design should feel romantic without becoming childish.

## Suggested visual direction

Explore a combination of:

- Warm ivory and soft cream.
- Dusty rose.
- Muted pink.
- Deep burgundy.
- Soft lavender.
- Warm charcoal.
- Subtle gradients.
- Film photography textures.
- Polaroid-inspired elements.
- Delicate typography.
- Beautiful organic shapes.

These are starting points, not strict limitations.

Create a coherent design system with:

- Light mode.
- Dark mode.
- Consistent spacing.
- Consistent corner radii.
- Reusable buttons and cards.
- Typography hierarchy.
- Haptic feedback.
- Smooth transitions.
- Accessible contrast.
- Responsive layouts.

The application must look like a premium standalone product, not an admin dashboard.

Use custom illustrations and generated visual assets where appropriate. Prefer original assets over generic stock imagery.

Create actual production-ready assets rather than relying on temporary placeholders.

# 4. COUPLE CONNECTION AND ONBOARDING

The application is designed around two connected partners.

## First-time experience

Create an onboarding flow that includes:

1. Welcome screen.
2. Brand introduction.
3. Select or establish relationship start date.
4. Enter partner information.
5. Choose profile pictures or create couple avatars.
6. Create a private couple space.
7. Invite the second partner.
8. Complete connection.
9. Personalize the shared space.

## Pairing system

Implement:

- Unique invitation code.
- Deep link invitation.
- QR code invitation.
- Accept / reject invitation.
- Pending invitation state.
- Connection confirmation.
- Partner profile.
- Connection status.
- Reconnection handling.
- Unpairing.
- Data ownership and transfer rules.

Exactly two active partners per relationship space.

Handle the situation where one partner loses their device, reinstalls the app, or changes platforms.

Both partners must be able to understand which information is personal and which information is shared.

# 5. CORE FEATURE MODULES

Every feature below is mandatory.

Do not implement only the basic concept. Explore and implement its supporting interactions, settings, customization, and edge cases.

## MODULE 01 — LOVE COUNTER

The central relationship dashboard.

Features:

- Count total days together.
- Display years, months, and days.
- Relationship start date.
- First meeting date.
- First date.
- First kiss.
- Important relationship milestones.
- Anniversary countdown.
- Upcoming special occasions.
- Custom milestone creation.
- Custom milestone descriptions and photographs.
- Anniversary notifications.
- Multiple counting styles.
- Beautiful animated number transitions.
- Relationship timeline.
- Shareable anniversary cards.

Create a beautiful main counter that users can customize.

Allow users to choose how the relationship dashboard looks.

Include home-screen widgets where supported by the operating system.

## MODULE 02 — REMOTE COUPLE PHOTOBOOTH

This is one of the application's signature features.

It must be a fully developed photography experience, not a simple photo collage tool.

### Core experience

Partner A creates a photobooth session.

Partner B joins remotely.

Partner A takes four photographs.

Partner B receives the corresponding pose references and captures their own four photographs.

The application combines both sets into a beautiful synchronized photo strip.

### Required shooting modes

1. Matching Pose.
2. Heart Challenge.
3. Long Distance Hug.
4. Mirror Pose.
5. Surprise Photobooth.
6. Same Moment.
7. Custom Pose.
8. Free Style.

### Pose guidance

Implement:

- Silhouette overlays.
- Ghost image overlays.
- Face positioning guides.
- Body positioning guides.
- Hand positioning references.
- Pose instructions.
- Countdown timer.
- Camera alignment assistance.
- Front camera support.
- Flash controls where supported.
- Camera switching.
- Retake individual frames.
- Retake entire session.
- Preview before confirmation.

Partner B should be able to see the exact pose reference created by Partner A.

The second partner must be able to align their position with the original reference.

### Creative composition engine

Create a flexible composition system supporting:

- 2-frame strips.
- 4-frame strips.
- 6-frame strips.
- 8-frame strips.
- Vertical strips.
- Horizontal collages.
- Split photographs.
- Heart-shaped compositions.
- Mirrored compositions.
- Overlapping photographs.
- Polaroid layouts.
- Film-strip layouts.
- Magazine-inspired layouts.

### Editing tools

- Filters.
- Brightness.
- Contrast.
- Saturation.
- Warmth.
- Grain.
- Blur.
- Vignette.
- Borders.
- Background colors.
- Stickers.
- Text.
- Date stamps.
- Custom captions.
- Decorative illustrations.

### Template library

Build a substantial, extensible photobooth template library.

Templates should have distinct visual identities:

- Vintage film.
- Korean-style photobooth.
- Minimal black and white.
- Romantic pink.
- Retro.
- Polaroid.
- Cute illustrations.
- Editorial magazine.
- Seasonal themes.
- Anniversary themes.
- Long-distance themes.

Do not create ten nearly identical templates and call it a large library.

### Additional experiences

- Daily couple photo challenge.
- Weekly photo challenge.
- Anniversary photobooth.
- Random pose generator.
- Pose collections.
- Saved favorite templates.
- Personal template customization.
- Recreate an old photo.
- Before-and-after photo comparison.
- Couple photo timeline.
- Export high-resolution images.
- Share to social platforms.

### Session architecture

Implement a proper session state machine:

- Created.
- Waiting for partner.
- Partner joined.
- First partner capturing.
- First partner submitted.
- Second partner capturing.
- Both completed.
- Processing.
- Completed.
- Expired.
- Cancelled.

Handle interrupted sessions, network failures, camera permission denial, and reconnection.

Do not pretend that two independent cameras are capturing simultaneously when the implementation is asynchronous.

The experience must remain smooth even with different phone models and camera capabilities.

## MODULE 03 — SHARED MEMORIES

Create a private digital scrapbook for two people.

Features:

- Upload photographs.
- Upload videos.
- Add captions.
- Add descriptions.
- Add dates.
- Add locations.
- Add custom tags.
- Create albums.
- Favorite memories.
- Search memories.
- Filter by date.
- Filter by location.
- Filter by category.
- Add comments.
- Add reactions.
- Edit memory information.
- Delete and restore memories where supported.

### Memory categories

- First meeting.
- First date.
- Travel.
- Food.
- Everyday life.
- Celebrations.
- Photobooth.
- Special moments.
- Custom categories.

### Creative experiences

- Automatic chronological timeline.
- Monthly memory recap.
- Yearly relationship recap.
- On-this-day memories.
- Random memory discovery.
- Memory of the week.
- Beautiful scrapbook layouts.
- Shareable memory cards.
- Photo collections.
- Anniversary recap.

Support both private individual memories and shared couple memories.

Preserve original photographs when possible. Avoid destructive editing.

## MODULE 04 — DAILY CHECK-IN

Create an emotionally engaging daily interaction system.

Both partners can submit their daily check-in.

### Mood selection

Include multiple moods, for example:

- Happy.
- Loved.
- Excited.
- Relaxed.
- Tired.
- Stressed.
- Sad.
- Lonely.
- Missing you.
- Grateful.
- Angry.
- Custom.

### Daily check-in details

- Mood.
- Optional short message.
- Optional photograph.
- Energy level.
- What happened today?
- What would make today better?
- Do you need attention, encouragement, or space?

### Couple interaction

- View partner's mood.
- React to their mood.
- Send supportive messages.
- Send affection.
- Compare daily moods.
- View mood history.
- Weekly emotional recap.
- Monthly mood calendar.

Make this feature supportive, not judgmental.

Never turn mood tracking into a relationship score or a mechanism to pressure either partner.

## MODULE 05 — LOVE LETTER

Build a complete private letter-writing experience.

Features:

- Write letters.
- Send letters.
- Receive letters.
- Save drafts.
- Attach photographs.
- Add decorative backgrounds.
- Select envelopes.
- Choose typography.
- Add handwritten-style signatures.
- Create custom letter templates.

### Special letter modes

- Open immediately.
- Open at a scheduled date.
- Birthday letter.
- Anniversary letter.
- Good morning letter.
- Good night letter.
- Apology letter.
- Thank-you letter.
- Missing-you letter.
- Future letter.

### Presentation

Create beautiful opening animations.

The receiving partner should feel that they are opening a real personal letter.

Include an inbox, sent letters, drafts, favorites, and archived letters.

Support delivery states and reliable synchronization.

## MODULE 06 — COUPLE BUCKET LIST

A shared collection of things the couple wants to experience.

Features:

- Create shared goals.
- Create personal goals.
- Add descriptions.
- Add target dates.
- Add photographs.
- Set categories.
- Set priorities.
- Add checklist items.
- Add locations.
- Track completion.
- Add completion photographs.
- Add comments.
- Add reminders.

### Suggested categories

- Travel.
- Food.
- Adventure.
- Entertainment.
- Personal growth.
- Relationship.
- Photography.
- Everyday activities.
- Custom categories.

### Special experiences

- Random activity picker.
- Weekend date ideas.
- Nearby activity suggestions where location permission is available.
- Bucket list progress.
- Completed experiences timeline.
- Shared achievement cards.
- Anniversary goals.

Create attractive visual progress representations without making the experience feel like corporate project management.

## MODULE 07 — COUPLE CALENDAR

A shared relationship calendar.

Features:

- Shared events.
- Personal events.
- Anniversaries.
- Birthdays.
- Dates.
- Travel plans.
- Reminders.
- Recurring events.
- Event descriptions.
- Photographs.
- Locations.
- Notes.
- Event invitations.
- Confirmation states.

### Creative additions

- Date night planner.
- Random date generator.
- Special occasion countdown.
- Monthly relationship calendar.
- Calendar with memory photographs.
- Upcoming celebrations dashboard.
- Shared availability.

Make calendar events easy to create and manage.

Avoid unnecessary enterprise calendar complexity.

## MODULE 08 — LOVE PING

An instant affection interaction system.

Create a fast and delightful way to remind the other person that they are loved.

### Default interactions

- Sending a Hug.
- Sending a Kiss.
- Missing You.
- Thinking of You.
- I Love You.
- Good Morning.
- Good Night.
- Come Here.
- Call Me.
- You Are Special.

### Interaction experiences

- Animated notification.
- Haptic feedback.
- Animated heart.
- Cute character reactions.
- Custom affection messages.
- Custom emoji.
- Personalized quick actions.
- Notification history.
- Favorite interactions.
- Widget shortcuts where supported.

Allow the receiving partner to respond with one tap.

This should be one of the fastest interactions in the entire application.

# 6. SPECIAL RELATIONSHIP EXPERIENCES

These features should have distinctive visual identities and feel like individual experiences inside the application.

## MODULE 09 — OUR GALAXY

Create a shared interactive galaxy representing the couple's relationship.

This should be a visually impressive feature.

### Concept

The couple has their own universe.

Every meaningful event can create a star.

Examples:

- First meeting.
- First date.
- Anniversary.
- First trip.
- Special memories.
- Completed bucket list goals.
- Important relationship milestones.

### Features

- Interactive galaxy.
- Animated stars.
- Constellations.
- Star details.
- Custom star names.
- Memory-linked stars.
- Timeline navigation.
- Zoom and pan.
- Different galaxy themes.
- Custom colors.
- Constellation connections.
- Special anniversary effects.

### Creative progression

The galaxy should evolve as the relationship grows.

Create meaningful visual changes based on actual relationship activity.

Do not generate arbitrary numbers or fake relationship scores.

Include a beautiful presentation mode that couples can explore together.

## MODULE 10 — RELATIONSHIP TREE

Create a shared relationship tree.

The tree represents the growth of the relationship.

### Progression

The tree begins as a small seed.

As the relationship progresses, it grows through multiple stages.

Possible stages:

1. Seed.
2. Sprout.
3. Young Plant.
4. Small Tree.
5. Growing Tree.
6. Mature Tree.
7. Beautiful Blooming Tree.

### Growth mechanics

Use meaningful relationship milestones, completed activities, memories, and anniversaries to unlock visual growth.

### Features

- Multiple tree species.
- Seasonal appearances.
- Leaves.
- Flowers.
- Fruits.
- Decorative objects.
- Custom environment.
- Backgrounds.
- Weather and seasonal effects.
- Tree history.
- Growth timeline.
- Special milestone decorations.

Create a beautiful scene that can serve as the couple's shared visual home.

Avoid turning the tree into a punishment system when either person is inactive.

## MODULE 11 — TIME CAPSULE

Allow couples to create messages and memories that can only be opened in the future.

### Features

- Create time capsule.
- Write a letter.
- Add photographs.
- Add videos.
- Add predictions.
- Add personal promises.
- Add questions for future selves.
- Select opening date.
- Anniversary capsule.
- Birthday capsule.
- One-year capsule.
- Five-year capsule.
- Custom opening dates.

### Interaction

Display sealed capsules.

Show their opening countdown.

When the date arrives, create a special opening experience.

Allow both partners to contribute to the same capsule.

Handle situations where one partner is offline or has changed devices.

Capsule data must not be exposed prematurely through the UI.

## MODULE 12 — DISTANCE COUNTER

Designed particularly for long-distance couples.

### Features

- Partner A location.
- Partner B location.
- Distance between them.
- Unit selection: km or miles.
- Distance display.
- Approximate travel distance.
- Custom location.
- City and country.
- Update location manually.
- Optional location refresh.
- Distance history where appropriate.

### Privacy

Location sharing must be explicitly opt-in.

Never track users silently.

Allow each person to:

- Disable location sharing.
- Share approximate locations.
- Share manually selected cities.
- Remove previous location data.
- Control location visibility.

Do not require continuous background location tracking.

Do not display false precision when only approximate locations are available.

## MODULE 13 — COUPLE AVATAR

Create a shared avatar customization experience.

### Avatar creation

Allow each partner to create their own character.

Customization options:

- Face.
- Hair.
- Skin tone.
- Eyes.
- Eyebrows.
- Mouth.
- Clothing.
- Accessories.
- Headwear.
- Glasses.
- Expressions.
- Special decorations.

### Couple combinations

- Standing together.
- Hugging.
- Holding hands.
- Kissing.
- Sitting together.
- Sleeping together.
- Cute poses.
- Seasonal poses.
- Anniversary poses.

### Outputs

- Profile avatar.
- Couple portrait.
- Stickers.
- Chat-style reactions.
- Shareable couple cards.
- Photobooth decorations.
- Widget illustrations.

Create a substantial asset library and a scalable customization architecture.

Do not rely on AI APIs that incur ongoing costs.

Use original artwork, procedural combinations, or licensed assets.

# 7. CROSS-FEATURE EXPERIENCES

This section is extremely important.

Do not build isolated feature modules that never interact with each other.

The application should feel like one interconnected relationship ecosystem.

Create meaningful connections between modules.

Examples:

1. Completing a Photobooth session automatically offers to save it to Shared Memories.
2. A Photobooth session can create a new Galaxy star.
3. An anniversary milestone can create a special Galaxy constellation.
4. Completing a Bucket List activity can update the Relationship Tree.
5. A Calendar event can automatically become a memory after completion.
6. A Love Letter can be attached to a Time Capsule.
7. Daily Check-in photographs can be added to Memories.
8. A completed Time Capsule can become a special timeline event.
9. Couple Avatar stickers can be used in Love Ping.
10. Shared memories can be displayed on the Love Counter dashboard.
11. A special anniversary can unlock a photobooth theme.
12. A completed bucket list goal can generate a shareable memory card.

Implement a central event and relationship activity system where appropriate.

Avoid duplicated data and duplicated business logic.

Create an extensible system so future features can integrate without rewriting existing modules.

# 8. HOME DASHBOARD

The home screen is the primary emotional touchpoint.

It should immediately communicate the shared relationship space.

Suggested content:

- Partner avatars.
- Relationship duration.
- Next anniversary.
- Today's check-in.
- Quick Love Ping.
- Recent memories.
- Current Photobooth session.
- Upcoming events.
- Daily question or activity.
- Galaxy or Tree preview.
- Important milestones.

The dashboard must be customizable.

Users should be able to rearrange, hide, or select dashboard sections where appropriate.

Do not overload the home screen.

Use progressive disclosure to keep the experience calm and beautiful.

# 9. NAVIGATION AND INFORMATION ARCHITECTURE

Create a navigation system that makes the entire application easy to understand.

You are free to invent the best navigation structure.

A possible starting point:

- Home.
- Create / Camera.
- Memories.
- Our World.
- Profile.

However, do not blindly follow this structure.

Explore bottom navigation, floating creation actions, contextual navigation, and nested experiences.

Every major module must be discoverable without making the application feel crowded.

# 10. MONETIZATION — FREE + MONTHLY + LIFETIME

The application must support three access levels.

## Free

The application must be genuinely useful without paying.

Provide enough functionality for couples to establish a connection and enjoy the core experience.

Potential free features:

- Relationship counter.
- Basic pairing.
- Basic memories.
- Daily check-in.
- Basic Love Ping.
- Basic Love Letters.
- Basic Photobooth.
- A limited selection of templates.
- Basic calendar.
- Basic bucket list.
- Basic avatars.
- Basic galaxy and tree progression.

## Premium Monthly

Create a monthly subscription that unlocks the complete premium experience.

Possible premium benefits:

- Full Photobooth template library.
- Premium photo filters.
- Advanced photo editing.
- Exclusive layouts.
- Advanced memories customization.
- Additional albums and creative organization.
- Advanced Galaxy themes.
- Exclusive Relationship Tree appearances.
- Premium avatar items.
- Advanced Time Capsule customization.
- Additional personalization.
- Premium widget themes.
- Advanced export options.
- Exclusive seasonal content.

## Premium Lifetime

One-time purchase that grants the same core premium entitlement permanently.

No recurring charge.

Lifetime purchasers should not need an active subscription.

## Important monetization requirements

- Native Apple StoreKit integration.
- Native Google Play Billing integration.
- Proper monthly auto-renewable subscription.
- Proper non-consumable lifetime purchase.
- Purchase restoration.
- Entitlement management.
- Purchase verification.
- Subscription expiration handling.
- Grace period handling where supported.
- Billing error handling.
- Pending purchase handling.
- Store cancellation handling.
- Clear pricing.
- Localized currency.
- Terms and privacy links.
- Transparent subscription renewal information.

Do not invent product IDs, prices, or store configurations.

Create configurable product identifiers.

Use RevenueCat only if its economics and architecture are appropriate; otherwise use a maintainable native billing implementation.

### Paywall design

Create a premium paywall that looks like part of the product.

It should communicate emotional and functional value.

Include:

- Monthly plan.
- Lifetime plan.
- Feature comparison.
- Clear purchase buttons.
- Restore purchases.
- Terms.
- Privacy policy.
- Subscription disclosure.

Do not use deceptive pricing, fake discounts, artificial urgency, or misleading cancellation language.

Do not lock users out of their own memories if their subscription expires.

Shared relationship data must remain accessible regardless of premium status.

# 11. TECHNICAL ARCHITECTURE

## Platform

Primary targets:

- Android.
- iOS.

If the repository is greenfield, prefer Flutter and Dart.

Use a maintainable modular architecture.

Potential architecture:

- Presentation layer.
- Application / state management layer.
- Domain layer.
- Data layer.
- Local persistence.
- Synchronization layer.
- Platform integrations.

Choose appropriate technologies based on the repository and real platform requirements.

## Local-first

The application must remain useful without internet access.

Implement:

- Local database.
- Local image storage.
- Local drafts.
- Local memories.
- Local Photobooth processing.
- Offline editing.
- Offline browsing.
- Pending synchronization queue.
- Conflict handling.
- Reliable recovery after interrupted sessions.

## Cloud and synchronization

Avoid building and maintaining a custom backend.

Avoid paid hosting and paid APIs.

Evaluate available managed cloud services and free tiers.

Prioritize:

- Cross-platform compatibility.
- Reliable two-person synchronization.
- Private data access.
- Low operational maintenance.
- Storage limits.
- Realtime capabilities.
- Cost predictability.

A free-tier managed service may be considered if necessary, but document quotas and potential future costs.

Build synchronization behind an abstraction layer.

Never fake cross-device synchronization with local-only data.

If a feature cannot work across devices without external infrastructure, document that limitation clearly and provide a working local fallback.

## Synchronization requirements

Implement:

- Shared relationship data.
- Partner identity.
- Realtime or near-realtime updates where available.
- Offline queue.
- Retry logic.
- Conflict resolution.
- Duplicate prevention.
- Session expiration.
- Data integrity.
- Secure access control.

Do not allow one couple to access another couple's private data.

## Media handling

Implement efficient image and video handling:

- Compression options.
- Thumbnail generation.
- Image caching.
- Lazy loading.
- Storage management.
- Original media preservation.
- Export.
- Import.
- Backup and restore.

Do not load entire media libraries into memory.

## Security and privacy

- Secure local storage for sensitive information.
- Proper authorization.
- Private relationship spaces.
- Explicit permissions.
- Safe account and connection handling.
- Data export.
- Data deletion.
- Unpairing behavior.
- Privacy policy.
- Permission explanations.

Do not collect unnecessary personal information.

# 12. PERFORMANCE AND DEVICE CAPABILITIES

The application must work across a broad range of Android and iOS devices.

Pay particular attention to:

- Camera performance.
- Image composition.
- Large photo albums.
- Animation frame rates.
- Memory usage.
- Background synchronization.
- Battery consumption.
- Widget updates.
- Low-storage situations.
- Network interruptions.

Use native capabilities when appropriate.

Support:

- Front and rear cameras.
- Camera permissions.
- Photo library permissions.
- Notifications.
- Haptics.
- Deep links.
- Home-screen widgets.
- Platform-specific purchase flows.

Do not display features that the current platform cannot actually support.

Provide appropriate alternatives for unsupported capabilities.

# 13. DESIGN AND ANIMATION QUALITY

Treat every major module as a polished standalone experience.

Do not use the same generic card layout everywhere.

Each module should have its own visual identity while respecting the overall design system.

Examples:

Photobooth:

- Camera-first interface.
- Beautiful viewfinder.
- Film-inspired controls.
- Immersive editing.

Memories:

- Editorial layouts.
- Polaroid collections.
- Timeline transitions.

Our Galaxy:

- Full-screen interactive scene.
- Atmospheric motion.
- Smooth zoom and navigation.

Relationship Tree:

- Organic illustration.
- Environmental animation.
- Seasonal transitions.

Love Letter:

- Paper textures.
- Envelope opening.
- Handwritten visual elements.

Time Capsule:

- Sealed object.
- Countdown.
- Special reveal animation.

Love Ping:

- Fast interactions.
- Expressive animations.
- Haptic feedback.

Daily Check-in:

- Calm, supportive interactions.
- Simple mood selection.

Animations should be purposeful and performant.

Avoid excessive animation that interferes with usability.

# 14. ADDITIONAL PRODUCT CREATIVITY

You are encouraged to introduce additional features that naturally strengthen the product.

Examples of areas to explore:

- Daily couple questions.
- Couple games.
- Date night ideas.
- Anniversary surprises.
- Monthly relationship recap.
- Shared achievements.
- Personalized notifications.
- Seasonal content.
- Interactive widgets.
- Couple home screen customization.
- Memory storytelling.
- Photo recreation challenges.
- Special occasion experiences.

These additions should integrate naturally into the existing ecosystem.

Do not add features merely to increase the feature count.

Prioritize actual user value.

You may create original interactions that are not listed here if they meaningfully improve the experience.

# 15. QUALITY ASSURANCE

Every module must have real implementation and meaningful tests.

## Required testing

- Unit tests.
- Widget tests.
- Integration tests.
- Local database tests.
- Synchronization tests.
- Conflict resolution tests.
- Camera workflow tests.
- Photobooth composition tests.
- Image export tests.
- Purchase entitlement tests.
- Offline behavior tests.
- Permission handling tests.
- Navigation tests.

## Critical user journeys

Test at minimum:

1. A new user installs the app.
2. Creates a relationship.
3. Invites their partner.
4. Partner joins.
5. Both see the same relationship counter.
6. Both create and view shared memories.
7. Both complete daily check-ins.
8. One partner sends a Love Letter.
9. Both participate in a Remote Photobooth session.
10. The generated photostrip is saved.
11. The couple completes a bucket list activity.
12. A Time Capsule is created and opened.
13. One partner loses internet connectivity and reconnects.
14. One partner reinstalls the application.
15. A premium purchase is restored.

Test with different device sizes.

Verify Android and iOS differences.

Do not mark a critical journey as passed merely because its screen opens.

# 16. DEVELOPMENT WORKFLOW

Work autonomously through the following phases.

## Phase 1 — Product and architecture

- Inspect repository.
- Define product architecture.
- Establish design system.
- Define data models.
- Define synchronization strategy.
- Define feature matrix.
- Establish implementation priorities.

## Phase 2 — Foundation

- Project structure.
- Navigation.
- Theme.
- Onboarding.
- Pairing.
- Local persistence.
- Shared relationship model.
- Account and partner management.

## Phase 3 — Core experiences

Implement:

- Love Counter.
- Remote Photobooth.
- Shared Memories.
- Daily Check-in.
- Love Letter.
- Bucket List.
- Couple Calendar.
- Love Ping.

## Phase 4 — Relationship world

Implement:

- Our Galaxy.
- Relationship Tree.
- Time Capsule.
- Distance Counter.
- Couple Avatar.

## Phase 5 — Integration

Connect all modules.

Implement cross-feature activities.

Create unified notification handling.

Implement dashboard customization.

## Phase 6 — Monetization

Implement:

- Free tier.
- Monthly subscription.
- Lifetime purchase.
- Entitlements.
- Paywall.
- Restore purchases.

## Phase 7 — Visual polish

Review every screen.

Improve:

- Typography.
- Spacing.
- Colors.
- Animations.
- Transitions.
- Empty states.
- Error states.
- Loading states.
- Accessibility.

Remove generic or unfinished UI.

## Phase 8 — Testing and release readiness

- Run static analysis.
- Run automated tests.
- Build Android.
- Build iOS where environment permits.
- Check permissions.
- Check purchase configurations.
- Check privacy.
- Check app icons and launch screens.
- Prepare release documentation.

Do not stop after each phase to ask for approval.

Continue until the project reaches the highest verifiable level of completion possible.

# 17. DELIVERABLES

At the end, provide:

1. Complete source code.
2. Application architecture documentation.
3. Feature implementation matrix.
4. Design system documentation.
5. Data model documentation.
6. Synchronization architecture.
7. Backend/service configuration instructions, if applicable.
8. Purchase configuration instructions.
9. Android build.
10. iOS build instructions or build artifact where possible.
11. Test results.
12. Known limitations.
13. External credentials and configuration still required.
14. Release checklist.

Clearly distinguish:

- Fully implemented.
- Implemented but not externally configured.
- Partially implemented.
- Not implemented.

Never mark an external integration as complete when its required credentials or store configuration are missing.

# 18. FINAL CREATIVE DIRECTIVE

Do not build the minimum possible version of this idea.

Build the best product you can reasonably deliver.

Think like a founder creating an application that couples will want to keep installed for years.

Think like a world-class product designer when creating the experience.

Think like a senior engineer when designing the architecture.

Think like a photographer when building the Photobooth.

Think like an artist when building the Galaxy and Relationship Tree.

Think like a storyteller when building Memories and Time Capsules.

Think like a thoughtful partner when designing daily interactions.

The application should create moments that make users smile, laugh, remember, and feel closer to each other.

The most important differentiator is not the number of features.

It is the feeling that two people have built a small world that belongs only to them.

**Create something genuinely beautiful, useful, memorable, technically sound, and production-ready.**

Start by inspecting the repository, then execute the complete project autonomously.
