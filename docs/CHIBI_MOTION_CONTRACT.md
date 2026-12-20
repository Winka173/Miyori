# Chibi motion contract

Written 2026-12-18 before the rework, from the owner's note: "a chibi that moves sideways walks like a
crab instead of turning, and there are no surprising moments (walking in from the edge, walking on a UI
element)". Skills run: `design-taste-frontend` (app-screens run: inventory, one question, signature,
§2.7 check) and `frontend-ui-engineering` (contract, states, accessibility, 320-1440).

## MI-MOTION-2 playback

Default An and Minh use a 24 fps painted profile walk, a turn with front-to-rear drawings, a jump, two weight shifts, a head tilt and a stop. A normal stride turns as far as profile and mirrors the drawings for left travel. The stop clip returns to front as part of its last drawing. In-place turns can show the rear and return through the same drawings. The frame clock follows elapsed ticker time. Wardrobe masks and anchors use the same canvas as standing art. The on-screen avatar warms its active clip through Flutter's image cache. The stage prepares the frames it needs for its next moment and releases its image handles afterwards. Reduce Motion retains the resting pose. Costumes use their existing art and bob fallback.

## 1. Inventory

- **The art.** Every chibi is a painted, front-facing 600x850 webp (An short hair, Minh long hair) with
  skin/outfit masks, idle frames 1-3 and 12 fps action frames 4-12 for stand, wave, cheer, heart,
  camera. There is no side view, no back view and no walk cycle. Mood poses (sulk, sorry...) are drawn
  turned a little to the left. Costumes have only a standing loop.
- **Who moves.** The two partners' chibis (`partnerAvatar`, `myAvatar`) and the nav-bar mascot (a bust).
  Mochi (the pet) never travels.
- **Jobs of the screens they move on.** Home answers "what is there for us today?"; the chibis are
  decoration and companionship, never a control (except where already tappable: Love Ping bubble,
  Couple Room).
- **Signature element.** The couple as two small people who live *on* the app: they walk behind the
  tab bar like behind a counter, sit on the cards' edges, deliver hearts.

## 2. Audit (before)

| Where | What it does | What is wrong |
| --- | --- | --- |
| `roaming_chibi.dart` RoamingChibi | partner walks along the bottom, sits, waves, leaves | front-facing sprite slides sideways (crab walk); the facing flip is instant and invisible on a symmetric front view; bob is `abs(sin)` with no step contact or squash; constant speed, no start/stop easing; `setState` on the whole stage every frame |
| `couple_room.dart` walkers | two chibis wander the room in 2D, sit on the sofa | same crab slide; instant flip mid-stride; reversing direction slides back without a turn; per-frame `setState` of the room |
| `chibi_moments.dart` PingArrival | partner runs in from the right with a heart, runs out | slides in on `easeOutBack` (overshoots sideways, a sliding skid), faces the camera the whole way, exits sliding backwards |
| `chibi_moments.dart` HighFive | both chibis rush together, clap, bounce apart | both slide sideways facing the camera; the bounce apart is an elastic slide (moonwalk) |
| `stage_motion.dart` HopIn (Today's mood) | an act hops in sideways three times | hops travel sideways with the body square to the camera; no turn toward travel |
| `keobong.dart` FloatingNavBar mascot | bust hops along the bar to the picked tab | hops sideways without looking where it goes |
| `chibi_moments.dart` BalloonRefresh | hangs from balloons on pull | vertical only: fine, kept |
| `keobong.dart` LivelyChibi | breath, blink, 12 fps acts, look-away (scaleX through 0) | fine in place; kept. Its look-away is a mirror, not a travel |

Missing entirely: entrances from the screen edge, walking on real UI, perching, reacting to scroll,
partners meeting, anything that happens on a new day.

## 3. Locomotion rules (one implementation: `lib/ui/chibi_walk.dart`)

- `ChibiStride` is the pure state machine (no widgets): `idle → turning → walking → settling → idle`.
  A walk to a point on the other side first **turns** (x frozen, 220 ms, a small dip for
  anticipation), then **walks**, then **settles** (stop squash 180 ms) and turns back to the camera.
  Position only ever changes in the direction the chibi faces. A reversal mid-walk stops, turns
  around, then walks: never a backwards slide.
- Facing is a **yaw** from -1 (three-quarters left) through 0 (camera) to 1 (three-quarters right),
  drawn as a perspective `rotateY` (35°) anchored at the feet. A turn passes through the camera view,
  the way a person turns around.
- A step is a contact-to-contact cycle: the body rises between contacts (sin), squashes 4% at each
  contact, leans 4° into the direction, and the legs (the sprite below the hip line, split at the
  centre) swing in opposite phase about the hip. Costumes swing nothing below the hem; they bob.
- Speed and cadence scale with the chibi's size, so a 40 px visitor and a 300 px room walker step
  alike. Starts ease in over the first step.
- One `Ticker` per stage, running only while something moves; a `ChangeNotifier` drives an
  `AnimatedBuilder` under a `RepaintBoundary`. No `setState` storms.

## 4. New moments (`lib/ui/chibi_stage.dart`, one overlay above the shell)

| Moment | Trigger | Cooldown |
| --- | --- | --- |
| Walk-in greeting | first time the shell shows on a new day (stored day key) | once a day |
| Meet in the middle and hug | the greeting when two avatars exist: your chibi (the nav-bar mascot) hops down behind the bar and walks out, the partner walks in from the far edge (on screens over 700 px it pops up from behind the bar on the way), they hug with a heart, part, and the mascot returns to its tab | with the greeting |
| Walk along the tab bar | ambient, behind the bar's top edge (only the head shows, like behind a counter) | global 75 s + own 4 min |
| Climb onto a card and sit | ambient, a Home card whose top edge has clear room: climbs up from behind the card, walks along the edge, sits cross-legged rocking, walks back and drops behind | global + 4 min |
| Peek over a card | ambient, a card edge with room for a head only | global + 3 min |
| Corner nap | the app is untouched for 40 s (`ChibiDoze`) on a card corner with room; wakes with a start on the next touch | 10 min |
| Chase a floating heart | ambient on the bar lane: a heart drifts by, the chibi follows and jumps for it | 6 min |
| Hold on while scrolling | a perched chibi whose card scrolls fast throws its arms up and sways with the lag, then settles | per scroll |
| Love Ping delivery (reworked) | a fresh ping from the partner: they turn, walk in from the edge carrying the heart, present it, turn and walk out | per ping |

Fixed (not new): RoamingChibi, Couple Room, HighFive, HopIn and the nav mascot all turn toward travel.

Decided while building (from the review frames): the "swinging legs" sit was dropped. The painted
art is a front view, and a standing sprite lowered over an edge read as a chibi standing lower, not
sitting; the drawn cross-legged `sit` pose reads at once, rocks a little and uses its eyes-shut frame
for the nap. Walk speed is 1.7 chibi widths per second (1.25 felt like wading at 360 px), and the stop
spot is capped at 220 px from the edge (300 px for the heart) so a desktop visit stays short. Visitors
enter from the side whose way is clear, so they are seen from the first step and never drawn over the
raised tab.

Rejected: "wave goodbye when the app goes to background" (no frames are drawn once hidden, so nobody
would see it); climbing onto the Save button (forms are no-motion zones); hops across tiles that would
fly over text.

## 5. States and constraints

- **Reduced motion** (`KeoBong.still`, also Effects: Off): no travel, no new moments; a moment that is
  running is removed. The Love Ping keeps its old rule (no runner under Reduce Motion; the notice
  still arrives). Tests (`KeoBong.loops` false) never schedule moments; they call `play` explicitly.
- **Never covers text or controls.** Before a moment starts, and every 400 ms while it lasts, the stage
  hit-tests a grid over the space the chibi will use. Text (`RenderParagraph`, `RenderEditable`),
  images and any small tappable (a tap handler or a click cursor on a box under four chibi areas) block
  it. A blocked moment does not start; a running one walks off or ducks behind its edge.
- **Never while typing**: a focused text field or an open keyboard cancels and blocks moments.
- **Never blocks taps**: the stage is `IgnorePointer` + `ExcludeSemantics`. The Love Ping keeps its
  one tappable bubble (tap = leave now) and its live-region label.
- **Anchors**: perches register through `ChibiPerch` (a widget around a real element). The stage reads
  their rects every frame from the render tree, so a perched chibi follows scroll, rotation, the
  keyboard and font 200%; a perch that leaves the screen, goes to a hidden tab or a covered route ends
  the moment (the chibi ducks out).
- **Battery**: the ticker stops between moments, when the app is paused, under hidden tabs
  (`TickerMode`) and when a route covers the shell. Scheduling between moments is a single `Timer`.
- **Widths**: chibi size is 40 px at 320-600, 46 px wider; lanes come from the real layout, so 320 and
  1440 differ only in where the perches are. Text scale does not size the chibi (it is art), but the
  clearance probe sees larger text and gives way.
- **Strings**: no new user-facing text.

## 6. Patterns to reject

Sliding sprites; instant flips; `easeOutBack` on horizontal travel (reads as a skid); random clutter
or more than one moment at a time; motion over text or a button; anything that repeats more than every
75 s; loops that keep a ticker alive while nothing moves; moments in forms or while typing.

## 7. Check after building

Render frames of each moment at 360 and 1440 (`test/chibi_motion_shots_test.dart`, written to
`review-shots/chibi-motion/`), look at them, and answer: does the turn read before the walk? do the
legs alternate? does the chibi sit on the edge rather than float? does anything cover text?

## 8. After (review of the frames, 2026-12-18)

Frames: `review-shots/chibi-motion/` (`01-turn`, `02-walk-right`, `03-walk-left-minh`, `04-ping`,
`05-high-five-left`, `<moment>-360-N`, `<moment>-1440-N`, strips `bar-*` and `ledge-*`).

1. The turn reads: at full yaw the near side is larger and the body leans into the walk; a reversal
   passes through the camera view. Painted eyes still look at the camera (front-view art), which
   keeps it cute rather than wrong.
2. Legs alternate with a dip at each contact; a one-pixel hem seam can show at the widest swing on a
   96 px figure, invisible at the 40-54 px the stage uses.
3. Behind the bar only the head and shoulders show, so the hug and the wave read through the heads
   touching and the heart, not the arms. Accepted: the bar's band is the only lane that never covers
   page text.
4. Nothing covers text or controls in any frame at 360 or 1440; the perch under a section title with
   a button is refused by the probe (tested), the clear card is used.
5. Unverified: real-device feel (frame pacing on a mid-range Android, how often the clear-room probe
   finds a Home card with real content) and the timing of the moments on a live Home.
