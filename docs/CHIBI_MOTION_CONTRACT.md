# Painted chibi and moments: motion contract

2 January 2027, second version. The owner asked for far livelier motion inside the app after the 2 January clips. It replaces the contract of 21 December 2026 (a still painting with 0.6% breathing and a frame-by-frame tilt). See [the animation audit](MIYORI_ANIMATION_AUDIT.md) for what came before both.

**Job:** the two chibis and Mochi are somebody, not a picture of somebody; every action ends in a small scene of its own. **Primary action:** none is added. Motion never takes a touch, moves the layout or delays a save.

**Still true:** 2D paintings only. Nobody walks, hops, jumps, roams or leaves their slot. Feet, and the cut edge of a bust, never move. Two faces are never drawn at once.

## The puppet (`lib/ui/puppet.dart`)

`Puppet` takes one picture of its child (sprite, tints, pattern and accessories together) and draws it on a 16 x 20 mesh. Moving it repaints the mesh only; the child is painted again only when it changes. `PuppetRig` finds the face, chin and head width from the generated anchors, so every pose and costume works without new art. `PuppetRig.map` holds the whole deformation and is tested as plain maths.

| Channel | What it does |
|---|---|
| breath | head and shoulders rise 2.1% (bust 3.4%), the chest widens, feet still; 3.3 s, in quicker than out |
| turn, nod | the middle of the face moves further than its rim, so the head seems to turn |
| tilt | about the neck; hair beside the body follows and trails |
| lean | the body bends from the feet up, toward the partner |
| sway | hem and hair tips swing after the head |
| squash | about the bottom edge, volume kept |

`LivingArt` gives other paintings (Mochi, the two in one picture) the same breath. The love tree uses the same mesh for wind.

## What a chibi does (`lib/ui/lively_chibi.dart`)

| Trigger | Change |
|---|---|
| Awake | breath, a blink every 2.6 to 5.2 s (a quarter of them double), every 3 to 6.2 s a look aside, a tilt with a smile, a look up or a peep |
| A touch anywhere else | eyes and head turn to the finger for 1.1 s |
| Tap | squash, hearts and one of three answers in turn: waves, nuzzles the finger holding a heart, or turns away shyly. The default clothes have the painted wave and heart; costumes smile |
| Stroke | the head follows the finger, eyes shut, a heart every 110 px |
| `ChibiCouple`, every 7 to 11.5 s | heads together, or one looks over and the other feels it and looks back |
| One is touched or dressed | the other turns to see and smiles |
| New mood | a blink, then the new face with a small bounce |
| New hair, costume or accessory | painted clouds gather from the feet, hide the change at 46% of 980 ms, burst into stars; the chibi looks down at the clothes, then up |
| New skin, cloth colour or pattern | the new paint runs up the figure in 620 ms |
| 40 s untouched | the head sinks, eyes shut, "z"; the ticker stops |

## What each action ends in (`lib/ui/moments.dart`)

| Action | Scene | Length |
|---|---|---|
| Love Ping | the chibi of that ping acts it out in its own weather (squeezing hearts, kisses landing one by one, sunrise, moon and stars, thought clouds, a rosette), then folds into a paper plane and flies off | 2.7 s |
| Answer kept, letter written | the letter slips into an envelope, the flap folds, a wax seal is pressed on; two letters for two answers | 2.4 s |
| Answers opened together | two sealed envelopes with a chibi over each open at once, then the answers unfold one after the other | 1.2 s |
| Mood picked | the face flies from the row to your chibi, which then takes the mood | 0.76 s |
| Gift kept | the gift drops into its box, the lid lands | 2.3 s |
| Coupon made, used | a ticket tumbles in and is sealed; a ticket is torn in two | 2.2 s |
| Photo taken | the print slides out, develops and drops to the frames | 2.3 s |
| Goal, challenge, Plus | the two cheer on a cloud, a rosette swings in, streamers fall; centred, clear of the snackbar | 3 s |
| Moment added to the tree | the page brings the tree into view, a can waters it, it grows into its next painting and the two cheer | 3 s |

## Limits

- **Reduce Motion or Effects Off** (`KeoBong.still`): the requested painting at once, no scene, no ticker. The mood, the save and the reveal happen without waiting.
- **Effects: Light:** no breathing, no shared moments, no wind; blinks and answers to a touch stay; a scene becomes a few hearts.
- Loops run only with `KeoBong.loops`. Under `flutter test` a reaction plays and comes to rest, so `pumpAndSettle` ends. Hidden tabs (TickerMode) stop.
- Painted pieces only; a drawn shape appears solely while a picture is not decoded yet.
- **Rejected:** moving whole sprites with Transform, cross-fading two faces, frame-by-frame action sheets, the same heart burst for everything, effects that cover a notice.

## Checks

`test/chibi_simple_test.dart`, `test/print_names_test.dart`, `test/shipped_art_test.dart`. To look at frames set `SHOTS_DIR` and run `flutter test --no-pub` on `tool/chibi_film_test.dart`, `tool/tree_film_test.dart` or `tool/moments_film_test.dart` (`ONLY` narrows them). Tree and effect art is cut by `tool/chibi/tree_art.py`.
