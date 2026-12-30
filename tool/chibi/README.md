# Chibi art pipeline

These scripts turn Codex CLI image generations into the chibi sprites in `assets/illustrations/keobong/`, along with the generated Dart tables `lib/ui/chibi_anchors.dart` and `lib/ui/wardrobe_data.dart`.

Only frames the app draws belong there: the others live in `art/keobong/unshipped/` (30/12/2026), so move new unused frames there too.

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
