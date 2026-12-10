# Kẹo bông art pack: prompts for Codex

This pack lists every illustration the Kẹo bông (E3) visual direction needs and gives a ready-to-paste image prompt for each. The mockups on the design canvas use hand-built SVG as placeholders. Generated art replaces them in the app.

Read sections 1–3 before generating anything. Prompts are in English because image models follow English best.

## 1. How to run it

1. **Generate the character sheet (§4.1) first.** Pick the best result and attach it as the reference image to every later prompt that has a character in it. This keeps An and Minh consistent.
2. Paste the **style block (§2)** in front of every prompt, then the asset's own prompt.
3. Generate 3–4 variants per asset and keep one.
4. Export as `.webp`, quality 85, at the size listed. Assets marked "transparent" need an alpha channel. If the tool cannot produce alpha, use a flat `#FF00FF` background and key it out afterwards.
5. Save to `assets/illustrations/keobong/` with the exact file name given.

## 2. Style block (prepend to every prompt)

> Original kawaii chibi illustration for a cozy couples app. Soft cel-shaded digital art with clean warm-brown outlines (#5E3340, medium weight, slightly rounded), flat pastel fills with one darker shade tone on the lower-right side of every shape and a small white highlight on the upper-left. Big heads, tiny bodies (head about 55% of total height), round faces, glossy dark eyes with two white catchlights, pink blush ovals with a tiny white sparkle. Palette: strawberry pink #DE4A74, powder pink #F7B7C3, cream skin #FFE4D6, sky blue #A9D3F5, mint #D8EFD2, butter #FFE08A, lavender #C9B6F2, warm white #FFF6F3. Gentle, sweet, tidy, high-quality mobile game sticker look. Subtle paper grain. No text, no letters, no logos, no watermark, no border, no UI.

**Do not use:** photorealism, 3D renders, heavy gradients, black outlines, neon, gritty textures, recognisable characters or styles from existing games or apps, and copies of the reference screenshot.

## 3. The two characters

| | An | Minh |
| --- | --- | --- |
| Hair | Short messy chestnut-brown (#8A5236) with a side fringe | Long straight dark-brown (#7A4530) to the waist, small pink heart clip on the right |
| Outfit | Sky-blue tee (#A9D3F5) with a white V collar, denim-blue shorts, dark-brown sneakers | Powder-pink A-line dress (#F7B7C3) with a white dotted hem, strawberry-pink shoes |
| Personality | Cheerful and a little goofy | Warm and expressive |

In the real app these two are the couple's default avatars. A later version can let each partner customise hair, skin tone and outfit, so keep the shapes simple enough to recolour.

## 4. Assets

### 4.1 Character reference sheet (generate first)

`keobong-character-sheet.webp` · 2048×1536 · flat warm-white background

> Character model sheet of two original chibi characters, An (boy) and Minh (girl), as described: [paste the §3 table as prose]. Show each character front view, three-quarter view and back view standing full body, plus a row of six face expressions each: smile, big happy grin, heart eyes, wink, sleeping, crying. Even spacing, consistent proportions, the same outline weight everywhere.

### 4.2 Chibi poses (transparent, 1024×1024 each, character centred with 8% padding)

| File | Prompt (add after the style block and reference image) |
| --- | --- |
| `chibi-an-peek.webp` | An's head and shoulders peeking up from below the frame, both hands resting on the bottom edge, gentle smile. |
| `chibi-minh-peek.webp` | Minh peeking up from below the frame, both hands on the bottom edge, big happy grin with eyes closed. |
| `chibi-an-wave.webp` | An full body, waving with the right hand raised high, open happy mouth. |
| `chibi-minh-wave.webp` | Minh full body, waving with heart eyes, two small motion lines next to the hand. |
| `chibi-an-cheer.webp` | An full body jumping with both arms up, two small yellow four-point sparkles. |
| `chibi-minh-heart.webp` | Minh full body holding a big glossy red heart against her chest, heart eyes. |
| `chibi-an-camera.webp` | An full body holding a pink instant camera at chest height, cheerful. |
| `chibi-couple-hug.webp` | An and Minh full body hugging side by side, cheeks touching, one small heart floating above them. |
| `chibi-an-sleep.webp` | An curled up asleep on a round cloud, small lavender "z" shapes drawn as simple zigzag lines (no letters). |
| `chibi-minh-cry.webp` | Minh sitting, crying cartoon tears, holding a tiny broken-heart plush (used for error screens). |
| `chibi-couple-celebrate.webp` | Both characters full body cheering with confetti and sparkles (used for milestone and success screens). |

### 4.2a What shipped (December 2026)

The chibi sprites were drawn by the local Codex CLI from one character sheet and live in `assets/illustrations/keobong/`:

- `chibi-{an,minh}-{stand,wave,cheer,camera,heart}.webp`: 600×850, feet on y = 832.
- `chibi-{an,minh}-bust-{smile,happy,love,wink,sleep,cry}.webp`: 512×512, bottom-aligned, one scale per character.
- Each sprite has `-skin.webp` and `-outfit.webp` masks. RGB is luminance relative to the painted colour and alpha is region membership. `Chibi` multiplies them with the chosen skin or outfit colour (`BlendMode.modulate`). The paint itself is skin 2 with the default outfit (outfit 3 for short hair, 4 for long hair), so those choices need no tint pass.
- Short hair maps to An's art and long hair to Minh's. `Chibi.svg` remains the fallback when an asset fails to load.

The pipeline was: white-background generation, flood-fill cut-out with soft edges, a normalising export, then HSV region masks (skin hue 12–38°, An's outfit hue 195–225°, Minh's pink dress below the chin line). Hair highlights that matched the skin range were dropped by a ring test.

**Idle loops (shipped).** Each full-body pose and the smile, happy and love busts have hand-drawn idle frames:

- **Files:** frame A is the base file; frames B–D are `-1`, `-2` and `-3`, each with its own masks.
- **How they were drawn:** Codex drew each set as one 2×2 "anchor sheet". The template comes from agent-sprite-forge `make_anchor_layout.py`, which repeats the master into every cell, so scale and root stay fixed.
- **Registration:** all frames share frame A's scale. Grounded poses are placed by their feet; the cheer jump keeps the sheet's own placement so it still leaves the ground.
- **Frame meanings:**

  | Pose or bust | B | C | D |
  |---|---|---|---|
  | stand, camera | breath | blink | head tilt / camera up |
  | wave | hand out | blink (Minh: hair sway) | hand in |
  | cheer | jump top | landing squash | arms sway |
  | heart, love | beat | settle | tilt |
  | happy bust | breath | little laugh | tilt |

- **Playback:** `LivelyChibi` plays them with a timer sequencer, and a rare beat (blink or tilt) sometimes follows a cycle. Playback stops under Reduce Motion, on hidden tabs and under `flutter test` (`KeoBong.loops`).
- **Pipeline:** the scripts are in `tool/chibi/` (see its README).

**12 fps action frames (shipped).** The 2×2 idle loops looked choppy, so every base pose and the smile, happy and love busts also have nine hand-drawn action frames, `-4`…`-12`, played at 12 fps (83 ms a drawing):

- **How they were drawn:** one 3×3 Codex sheet per sprite (`gen_action.ps1`, `batch_action.ps1`), from a 3×3 anchor template. All nine cells ship, including the first, so the loop never pops back to a differently drawn master.
- **Registration:** `action_frames.py` matches the shipped base scale (height for full body, width for busts), places full-body frames by their feet with the jump lift kept relative to the first cell, and bottom-aligns busts. It also writes a `preview9-*.gif` for review.
- **What they act:** stand, camera and smile breathe, blink and tilt; wave swings like a metronome; cheer crouches, jumps and lands; heart and love do a double beat; happy laughs. Minh's frames add a hair follow-through.
- **Playback:** `LivelyChibi` holds the first drawing for a few seconds (`_Action.holdMin`…`holdMax`, per pose), plays the nine drawings once or twice, then holds again. Breathing is no longer drawn: a continuous `AnimationController` squashes the sprite by ±1.2 % at the display refresh rate. Both stop under Reduce Motion and `flutter test`. Costumes keep their 4-frame idle loop.

### 4.2b Wardrobe (December 2026)

Avatar map keys:

| Key | Value |
|---|---|
| `clothes` | Index into 24 outfit colours. The first five are the original ones. |
| `pattern` | One of 14 code-drawn patterns. |
| `patternInk` | Index into 8 pattern colours. |
| `costume` | A costume id. |
| `wearHead`, `wearFace`, `wearNeck` | Accessory ids. Not `face`: the vector portrait already uses that key. |

- **Patterns:** tiles drawn with `PictureRecorder` fill the `-outfit` mask through a modulating `ShaderMask`, so the painted folds and shading show through.
- **Accessories:** 112 items in `assets/illustrations/keobong/wardrobe/acc-<id>.webp`, drawn by Codex as 3×3 sheets in the sticker style. `accessories.py` clears enclosed white such as glasses lenses, and spreads two-piece cheek items (`SPREAD`) so they land on both cheeks.
  - Draw every head item strictly from the front as worn. Bands must show only the front arc across the forehead. A ring seen from above sits on the head like a crown; this happened to the first sweatband, headlamp and visor, which were redrawn in `acc-bands`.
  - An overlay cannot go behind the head, so anything that drapes down the back is dropped. The bridal veil was drawn but not shipped because it hid the face.
- **Placement:** `placeWear()` puts each item on per-frame anchors from `lib/ui/chibi_anchors.dart` (`anchors.py`):
  - **Anchor points:** face box, hair top, collar, and head tilt against frame A.
  - **Full body:** heads are found by matching the standing head template, because hands touch the face in some poses.
  - **Collar:** taken from the top of the outfit mask beside the neck.
  - **What moves:** head and face items rotate with the head; neck items stay with the body.
  - **Busts:** clipped at the bottom edge so scarves do not hang over cards.
- **Costumes:** re-drawn standing idle frames plus four busts (smile, sleep/blink, happy, love) per character. A costume replaces the outfit colour and pattern, and in full body it replaces the pose too. Other moods fall back to smile.
- **Status:** 72 costumes ship for both characters, in six `CostumeGroup`s. The editor shows one group at a time and opens on Everyday, because casual clothes are what couples wear most days:
  - **Everyday:** basic tee, couple tee (two halves of one heart), hoodie, denim, Breton stripes, flannel, polo, sweatshirt, summer day, streetwear, bomber, leather jacket, cozy knit, autumn layers, campus, overalls, date night, winter coat, western, sailor.
  - **Outings:** beach, surf, resort, swim day, swimsuit, retro swim, pool float, hiking, mountain trek, camping, picnic, travel day, festival, cycling, gardening, safari, rain, ski.
  - **Traditional dress:** áo dài, yukata, hanbok, qipao and tang suit, kurta and sari, dirndl and lederhosen, kilt, guayabera and folklórico, aloha, dashiki and ankara, chut thai, batik and kebaya, barong and Filipiniana, vyshyvanka.
  - **Sleep and home:** pajamas, animal onesie, bathrobe, loungewear, home cooking.
  - **Occasions:** office, party, wedding, Christmas, Halloween, stage, prince and princess.
  - **Sports and jobs:** tracksuit, yoga, football, tennis, gym, chef, doctor, astronaut.
  - Some are Premium; the catalog in `wardrobe.dart` marks which.
  - Swimwear for Minh is drawn as covered designs (a ruffled top with a swim skirt, a one-piece with a skirt). The image tool's safety filter blocked a full-body bikini and a two-piece.
  - Keep outfit colours well away from skin tones. A cream sweater was dyed by the skin mask and was redrawn in mustard. State colours explicitly in the prompt, because the stand and bust sheets drift apart otherwise.
  - **Asset size:** each costume adds roughly 0.9 MB (16 sprites plus masks). To add one, give its An and Minh descriptions in `$costumes` in `tool/chibi/batch_wardrobe.ps1`, then run the steps in `tool/chibi/README.md`.
- **Variety:** 24 colours × 15 patterns × 8 pattern colours, plus 59 head, 28 face and 28 neck choices (counting "none").

### 4.3 Scenes and backgrounds

| File | Size | Prompt |
| --- | --- | --- |
| `bg-sky-clouds.webp` | 1170×900 | Soft pastel morning sky, pink at top-left fading to peach on the right, three big puffy white clouds with light-pink shading on their undersides, a few tiny white and yellow four-point sparkles. Keep the middle 60% calm and light, because UI cards sit on top. No characters. |
| `bg-hill-flowers.webp` | 1170×510, transparent top | Three layers of rolling mint-green hills along the bottom with small white daisies, pink five-petal flowers, one lavender flower and grass tufts. The top 40% is transparent. Gentle highlight line on the back hill. |
| `bg-ping-halo.webp` | 1170×1170, transparent | A soft white-to-pink circular glow with a thin dotted pink ring, floating glossy hearts of three sizes around it and a small round cloud pedestal at the bottom centre. The centre stays empty for a character. |
| `bg-haita-stage.webp` | 1170×600 | Two puffy clouds at the sides, an oval pink stage platform at the bottom centre with a white highlight, three hearts floating above. The centre stays empty for two characters. |

### 4.4 Feature icons ("3D lite", transparent, 512×512, object centred with a soft brown ground shadow)

Add this to each icon prompt: *"Single object icon, chunky rounded shape, warm-brown outline, one darker shade tone on the lower-right, a white highlight stroke on the upper-left, a soft ground shadow ellipse."*

| File | Object |
| --- | --- |
| `icon-camera.webp` | Pink instant camera with a white round lens and a tiny yellow sparkle |
| `icon-journal.webp` | Cream notebook page with brown lines and a yellow pencil leaning on it |
| `icon-love-ping.webp` | Glossy strawberry-red heart |
| `icon-calendar.webp` | White calendar with a pink header, two rings and a small red heart |
| `icon-wish.webp` | Pink pennant flag on a wooden pole with a yellow star |
| `icon-coupon.webp` | Butter-yellow ticket with a dashed tear line and a red heart |
| `icon-wishlist.webp` | Pink shopping bag with a white heart |
| `icon-notes.webp` | Mint checklist board with two green ticks |
| `icon-playlist.webp` | Brown vinyl record with a lavender label |
| `icon-expense.webp` | Peach wallet with a cream clasp |
| `icon-passport.webp` | Sky-blue passport with a white globe |
| `icon-fortune.webp` | Golden fortune cookie with a white paper slip |
| `icon-challenge.webp` | Lavender gem |
| `icon-gift.webp` | Pink gift box with a yellow bow |
| `icon-date-jar.webp` | Glass jar with a wooden lid holding folded pink, mint and blue paper slips |
| `icon-sky.webp` | Lavender four-point star with tiny sparkles |
| `icon-tree.webp` | Small sapling with two leaves and one pink bud |
| `icon-letter.webp` | White envelope with a red heart seal |
| `icon-hug.webp`, `icon-kiss.webp`, `icon-goodnight.webp`, `icon-morning.webp`, `icon-miss-you.webp` | Love Ping stickers: two hugging chibi heads, pink lips with a heart, lavender crescent moon, smiling yellow sun, mint speech bubble with three dots |

### 4.5 Empty, error and onboarding

| File | Size | Prompt |
| --- | --- | --- |
| `empty-journal.webp` | 900×700, transparent | Minh sitting cross-legged writing in a big open notebook, An peeking over her shoulder, a few pencil shavings and hearts. |
| `empty-no-partner.webp` | 900×700, transparent | An alone on a small hill holding a paper-cup telephone whose string runs off-frame, hopeful expression. |
| `state-offline.webp` | 900×700, transparent | Both characters inside a cosy blanket fort with a warm lantern, a small sleepy grey cloud drifting outside. Quiet and safe, with no symbols or text. |
| `state-error.webp` | 900×700, transparent | Use the crying Minh pose with An patting her head comfortingly. |
| `onboarding-1-meet.webp` | 1170×1170 | The two characters meeting under a pink umbrella in light rain, hearts in the raindrops. |
| `onboarding-2-together.webp` | 1170×1170 | The couple sitting on a cloud sharing a big scrapbook full of polaroids (blank photos, no text). |
| `onboarding-3-private.webp` | 1170×1170 | The couple inside a round glass snow-globe house with a small padlock-shaped heart on the door, safe and cosy. |

### 4.6 Photobooth frames (portrait strip 600×1800, transparent photo windows)

| File | Prompt |
| --- | --- |
| `frame-rose.webp` | Vertical photo-strip frame with four rounded transparent windows, powder-pink border with small hearts and a stitched dashed edge. |
| `frame-mint.webp` | The same layout with a mint border, daisies and leaves. |
| `frame-butter.webp` | The same layout with a butter-yellow border, stars and sparkles. |
| `frame-sky.webp` | The same layout with a sky-blue border, clouds and a small rainbow. |
| `frame-lavender.webp` | The same layout with a lavender border, crescent moons and tiny stars. |

### 4.7 Virtual gifts (restyle the existing four; 1024×1024, transparent)

Replace `gift-bouquet`, `gift-heart`, `gift-teddy` and `gift-postcard` with Kẹo bông versions: same objects, drawn with the style block and the icon add-on from §4.4 at a larger, more detailed scale. Keep the old file names so the existing code keeps working.

### 4.8 App icon

`app-icon.webp` · 1024×1024 · no transparency

> App icon: the two chibi heads of An and Minh cheek to cheek inside a glossy strawberry-pink rounded square, one small white heart above them, soft inner highlight at the top. Readable at 48 px. No text.

### 4.9 What shipped for §4.3–4.8 (December 2026)

The scripts are `tool/chibi/gen_art.ps1` (one Codex sheet), `batch_art.ps1` (all jobs, four in parallel, skips sheets that exist) and `art_cut.py` (cut, resize and install). The steps are in `tool/chibi/README.md`.

- **Feature icons (§4.4):** 36 painted icons in `assets/illustrations/keobong/icons/icon-<id>.webp`, 256 px, cut from four 3x3 sheets.
  - `featureArt` in `lib/ui/keobong_icons.dart` maps Material icons (rounded and outlined) to them.
  - `CandyIcon` draws the painted icon, or falls back to the Material icon when the icon is not mapped.
  - `FeatureGrid` uses it at 52 px, `Empty` at 44 px, and the Home list rows at 36 px.
  - The ids differ from the table above (for example `ping` and not `love-ping`). The `ICONS` table in `art_cut.py` is the source of truth.
- **Print stickers:** 27 painted stickers in `assets/illustrations/keobong/stickers/sticker-<id>.webp`, 384 px.
  - They are listed in `printStickers` in `lib/core/print_layers.dart`. A `PrintLayer` stores the sticker id in `art` and its glyph as text, so older builds still show the glyph.
  - Unknown ids are dropped when a layer is read.
  - Photobooth strips and keepsakes paint them through `loadPrintStickers`.
- **Photo-strip frames (§4.6):** in place of fixed strip art, six frame templates in `lib/core/composition.dart` (Candy Rose, Candy Sky, Candy Mint, Candy Butter, Candy Lavender, Seaside).
  - Each one lists sticker ids in `PrintTemplate.deco`. `paintFrameDeco` places them on alternating photo corners and beside the title, always on the paper.
  - Because the stickers follow the photos, the frames fit any frame count and layout.
  - They are appended after the six shared booth templates, so the cloud template indexes (0–5) are unchanged.
- **Virtual gifts (§4.7):** the four gifts were redrawn and composited onto pastel radial backdrops (1024 px, opaque). The file names are unchanged.
- **App icon (§4.8):** `keobong/app-icon.webp`.
  - Android has legacy `mipmap-*/ic_launcher.png` and an adaptive `ic_launcher_foreground.png` on the sampled pink `miyori_icon_background`. The monochrome layer is kept.
  - The iOS `AppIcon` set is regenerated from the same art.
- **Android widgets:** restyled in Kẹo bông without new art.
  - `widget_surface.xml` is a white-to-blush gradient with a pink border and a thicker bottom edge.
  - The text colours come from `values/miyori_widget.xml`, with a dark set in `values-night/`.
- **Scenes (§4.3):** painted pieces in `keobong/scene/` are layered over the code-drawn sky gradients, so the Theme Studio palettes still apply.
  - `SkyDecor` draws the painted clouds `cloud-1`, `-2`, `-5` and `-9` in light mode.
  - `FlowerHill` draws `hill.webp`.
  - Dark mode keeps the faint vector versions.
  - The Love Ping halo and the Hai ta stage were not drawn: those screens already use code-drawn sky scenes with live chibis.
- **Empty, state and onboarding art (§4.5):** seven vignettes of An and Minh in `keobong/illus/`, cut out with no background so they sit on any card. They are drawn as transparent vignettes, not the 1170 px opaque scenes in the table above.
  - **`Empty(art: …)`:**
    - `journal` for Journal, check-ins and the scrapbook;
    - `nopartner` for pages that need a paired partner;
    - `offline` for transfer and imported updates;
    - `error` for "This item is unavailable".
  - **Onboarding:** the welcome step shows `meet`, `together` and `private` as three story cards.

## 5. Checking each result

Before keeping an image, check that:

- the outline colour and weight match the reference sheet, and neither character has drifted (hair, outfit, proportions);
- the image has no text or letter-like shapes, no watermark and no stray border;
- transparent assets have clean edges with no fringe;
- the image still reads at its smallest in-app size (icons at 40 px, chibis at 44 px);
- every character in a single scene comes from the same generation style.

When the art is in, update the asset table in [art-direction.md](art-direction.md) and register the new folder in `pubspec.yaml`.
