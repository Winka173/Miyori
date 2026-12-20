# Chibi 3D sprite motion: integration notes

Status: infrastructure only. Nothing in the shipping app uses it yet.

## What exists
- `lib/ui/sprite_clip.dart`: `SpriteClipManifest` (pure Dart), `SpriteClipInfo.frameAt` (12/16 fps timing, loop or one-shot), `SpriteGeometry` (tight-box offsets on the 600x850 canvas, mirrored left-facing flip about the canvas centre, feet baseline `ground_y` fixed), `SpriteFrameCache` (keeps the clip in use plus the next, disposes the rest), `SpriteClipController.play(motion, view, loop, onDone)`, `SpriteClipPlayer` (one Ticker; TickerMode off stops it; `KeoBong.still` shows frame 0). Assets load through the `SpriteBundle` abstraction (tests and the shots tool use file or fake bundles).
- `ChibiMotion` maps idle, idleTilt, walk, turn, jump, wave, cheer, sit, sad, angry (`angry-stomp`), sway, heart to pack clip names.
- `tool/an3d_import.py` copies the pack from `F:\HandyDev\miyori-art\d3\compact` to `assets/illustrations/an3d/` (`--no-masks` skips masks) and prints the pubspec entries. Not added to pubspec yet.
- `tool/sprite_clip_shots_test.dart` renders walk-side, mirrored walk, turn, jump to `review-shots/an3d/` (run by hand).

## Mapping to the app
- `LivelyChibi`: idle / idleTilt loops, `play` for wave, cheer, heart, sway, sad, angry as one-shots returning to idle via `onDone`.
- `ChibiStride` / `RoamingChibi`: walk in `side-right`, `mirrored: true` for left; turn (`three-quarter-right`) at direction changes; jump on tap.
- Nav mascot: idle plus a one-shot reaction per tab change.
- Couple Room: two players side by side (An and Minh), sit for the sofa.

## Missing
- Minh and the costumes do not exist in this format. Layering costumes over the body needs per-costume packs or masks.
- Skin and outfit recolour: masks (`-skin`, `-outfit`, half scale, alpha = coverage, gray = shade) are ignored; the painter has a TODO. The old recolour path (`ColorFilter.mode(..., modulate)` in `avatar_art.dart`) tints whole layers and does not fit these masks.
- Size: the An pack is about 42 MB with masks (about 20 MB beauty frames only); the app already carries 173 MB of sprites. Decoded memory for the longest clip (128 frames) is roughly 25 MB, hence the two-clip cache cap.

## Staged plan
1. Run the importer with `--no-masks`, add pubspec entries, wire An into one stage (LivelyChibi) behind the existing placement code; compare against the 2D art.
2. Walk, turn, jump for RoamingChibi and ChibiStride; reaction one-shots.
3. Minh pack, then costumes (decide layered vs full-body packs), then mask recolour with a shader or `saveLayer` blend.
4. Trim size (quality, fewer views or frames) before shipping; remove superseded 2D motion sprites.
