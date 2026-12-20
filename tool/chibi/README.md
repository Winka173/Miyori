# Chibi art pipeline

These scripts turn Codex CLI image generations into the chibi sprites in `assets/illustrations/keobong/`, along with the generated Dart tables `lib/ui/chibi_anchors.dart` and `lib/ui/wardrobe_data.dart`.

The art rules are in [docs/art-direction-keobong.md](../../docs/art-direction-keobong.md) §4.2a–4.2b.

## Requirements

- Python 3 with Pillow, numpy and scipy.
- The Codex CLI, signed in. `find_codex.ps1` uses `CODEX_EXE`, then `codex` on `PATH`, then the copy bundled with the ChatGPT VS Code extension.
- For the anchor templates, a checkout of [agent-sprite-forge](https://github.com/0x0funky/agent-sprite-forge) with `ASF_ROOT` pointing at it.
- A work folder for sheets, masters, anchors and review images. It defaults to `build/chibi-art` (git-ignored); set `MIYORI_ART_WORK` to override it.

## Steps

1. **Generate sheets.**
   - Idle loops (2x2 frames A–D): `batch_idle.ps1` for full-body poses and `batch_idle_bust.ps1` for busts.
   - 12 fps action frames (3x3, frames `-4`…`-12`): `batch_action.ps1`, which builds the 3x3 anchor templates and calls `gen_action.ps1` per sprite.
   - Wardrobe: `batch_wardrobe.ps1` for the 3x3 accessory sheets and the costume stand and bust sheets. It skips any sheet that already exists, so re-run it after a failure.
2. **Cut frames and costumes.**
   - `py -3 tool/chibi/idle_frames.py an-stand minh-bust-smile …`
   - `py -3 tool/chibi/action_frames.py an-stand minh-bust-love …` (also writes `preview9-*.gif`)
   - `py -3 tool/chibi/costumes.py an-hoodie minh-hoodie`
   - `py -3 tool/chibi/accessories.py`. This also writes `wardrobe_data.dart`.
3. **Build masks.** Run `py -3 tool/chibi/masks.py [chibi-… names]` to write the `-skin` and `-outfit` recolour masks. With no arguments it rebuilds every mask.
4. **Compute anchors.** Run `py -3 tool/chibi/anchors.py` to write `chibi_anchors.dart`. Every sprite frame needs one, and `test/wardrobe_test.dart` checks that.
5. **Review.**
   - `recolor_preview.py` shows the skin and outfit tints.
   - `wearpreview.py <sprites> <item+item,…> out.png` composes accessories with the same maths as `placeWear()`.

To ship a new costume, add it to `costumes` in `lib/ui/wardrobe.dart` once both An and Minh have their art.

## Painted base motion at 16 fps

1. Set `MIYORI_ART_WORK` and run `batch_motion.ps1`. It builds the 3x3 guides from the shipped stand frames and draws missing sheets through Codex. `-Only an-lean-right` limits the run to one sheet. `-Revision r2 -Notes '<pose correction>'` saves a separate candidate for review.
2. Run `python -B tool/chibi/motion_frames.py`. It cuts the 3x3 cells, registers them on the standing baseline (with lift for the jump), and writes contact sheets and GIFs to `review/` in the work folder. The jump uses the first nine drawings of `jump` and the first drawing of `jump-end`.
3. Inspect the previews. To substitute a drawing, save the replacement white-backed or transparent cell (same crop as a 3x3 cell) as `cell-motion-<character>-<pose>-<frame>.png` in the work folder and rerun the preview. To keep a revised whole sheet, preserve the original under a separate name and use the approved image as `sheet9-motion-<character>-<pose>.png`.
4. Run `python -B tool/chibi/motion_frames.py --install`, then `python -B tool/chibi/anchors.py --base-motion-only`. The export writes quality-86 WebP sprites and the standard skin and outfit masks. Check `test/chibi_painted_motion_assets_test.dart` and `test/wardrobe_test.dart`.

The frame period is 62.5 ms. GIFs round frame times to 10 ms increments. Only filenames without a costume segment belong to this pack.

## Painted base motion at 24 fps

Keep the 16 fps layer files in `mi-motion1-webp` under `MIYORI_ART_WORK`. The new `sheet24-<character>-<group>.png` sheets are drawn through Codex using those keyframes as pose and style references. The three groups are `walk-turn`, `jump-settle` and `leans`. The frame order and cell assignments are in `motion24.py`. To approve a revised cell, save it as `cell24-<character>-<motion>-<frame>.png` in the same work folder.

Run `python -B tool/chibi/motion24.py` to preview or add `--install` to write the 600 × 850 sprites (quality 81) and masks (quality 72). Existing drawings are reused and the profile supporting soles are registered at the runtime travel speed. Then run `python -B tool/chibi/anchors.py --base-motion-only`. The contact sheets and 24 fps GIFs in `review2d` use the encoded frames when installed. The turn GIF plays forward and then back to front.

## Icons, stickers, gifts and the app icon

These follow [docs/art-direction-keobong.md](../../docs/art-direction-keobong.md) §4.4–4.9 and need the masters `master-an-stand.png` and `sheet-acc-hats1.png` in the work folder.

1. **Generate sheets.**
   - Run `batch_art.ps1`. It runs four jobs at a time and skips any `sheet-<name>.png` that already exists.
   - To redo a single sheet, delete it and run `gen_art.ps1 -kind icons|deco|gift|appicon|hill|illus -name <name> -what "<objects>"`.
2. **Cut and install.** Run `py -3 tool/chibi/art_cut.py [icons] [stickers] [gifts] [appicon] [scene] [illus]`. With no arguments it runs every group.
   - `scene` writes the clouds and the flower hill to `keobong/scene/`.
   - `illus` writes the empty, state and onboarding vignettes to `keobong/illus/`.
   - Icons go to `keobong/icons/` and stickers to `keobong/stickers/`. Both groups also write review PNGs to the work folder.
   - Gifts overwrite `assets/illustrations/gift-*.webp`.
   - `appicon` writes the Android mipmaps, the adaptive foreground, the `miyori_icon_background` colour and the iOS `AppIcon` PNGs.
3. **Map the new art in code.**
   - A new icon needs an entry in `featureArt` (`lib/ui/keobong_icons.dart`).
   - A new sticker needs an entry in `printStickers` (`lib/core/print_layers.dart`), plus its label in `vi_labels.dart`.
