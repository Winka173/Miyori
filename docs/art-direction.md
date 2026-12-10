# ImageGen artwork

> The Kẹo bông direction (V2 §10, December 2026) replaces the Momo and Miri scenes below with the couple's chibi avatars. Generate new art from [art-direction-keobong.md](art-direction-keobong.md). The files listed here remain bundled until replacements land.

The built-in ImageGen tool generated these illustrations. The app bundles optimized WebP copies.

| Scene | Asset |
| --- | --- |
| Garden | `assets/illustrations/garden.webp` |
| Our Galaxy | `assets/illustrations/galaxy.webp` |
| Photobooth | `assets/illustrations/booth.webp` |
| Home | `assets/illustrations/cameo.webp` |
| V2 Home and onboarding | `assets/illustrations/sweetheart.webp` |
| Virtual Gifts | `assets/illustrations/gift-bouquet.webp`, `gift-heart.webp`, `gift-teddy.webp`, `gift-postcard.webp` |

Sweetheart Pop uses the new ImageGen painting for Home and onboarding. Peach-pink bunny Momo and cream bear Miri hold a folded note on a scrapbook among cherry blossoms and orange poppies. The left side uses a dark raspberry field for overlay text. `sweetheart.webp` is the optimized 1536 × 1024 source bundled in the app.

## Android interface review

UI/UX Pro Max and Frontend Design informed the December 8 revision. The Home illustration uses a 3:2 petal-and-lantern composition with clear negative space for the counter. Its heavier overlay at large text sizes protects the title and counter while the hero expands with its content. The daily check-in and question use different color roles. Both retain labeled tap targets within the existing four-tab navigation.

Appearance offers Rose Letter, Violet Dusk and Peach Bloom in light and dark mode. Rose Letter pairs raspberry `#9C2754` with pale petal `#FBE6ED`. Violet Dusk pairs `#604399` with `#ECE2FF`. Peach Bloom pairs `#9A402E` with `#FFDDCC`. Fraunces carries titles and the counter. Plus Jakarta Sans handles controls, dates and longer text. The three palettes each have a keyboard-accessible selection with an explicit name, check indicator and an accessibility selection state. Automated coverage checks the background and foreground pairs for the app surface, primary action, primary card and tertiary card in both modes.

## Exact generation prompts

### Virtual Gifts

The built-in ImageGen tool used the following prompt with one subject per card. All four originals were encoded as WebP without changing the composition.

> Use case illustration-story. A square premium in-app collectible virtual gift illustration for Miyori. [Subject] Soft directional light and tactile painted gouache, macro fine paper-and-felt texture, kawaii contemporary stationery style. Distinct full centered object with room around all sides, square crop, simple paper backdrop, vivid candy colors as accents. No text, no arbitrary background objects, no logo, no border and no text or letters on the gift.

| Asset | Subject |
| --- | --- |
| `gift-bouquet.webp` | One bunch of pink tulips and peach ranunculus with bright lavender asters and a vermilion ribbon, warm sunny peach paper background. |
| `gift-heart.webp` | One tactile raspberry-red felt heart with pale hand stitching and a delicate folded lavender ribbon, pale strawberry milk pink paper background. |
| `gift-teddy.webp` | One seated miniature honey-beige teddy bear with a mint satin bow and little apricot felt paws, violet paper background. The bear has a sweet tiny smile. |
| `gift-postcard.webp` | One sealed vanilla envelope with a tiny apricot pressed flower and violet wax seal, wide card laid at a slight angle, cool periwinkle paper background. |

### Garden

> Use case: illustration-story. Asset: landscape 4:3 hero backdrop in the Miyori couples mobile app. Create a romantic miniature night garden rendered as a premium hand-painted storybook illustration with gorgeous tactile gouache, velvety gradients and fine paper grain. Upper left and left half are softly shaded, UNCLUTTERED deep blackberry and wine-colored twilight sky reserved for cream overlay type. On the bottom right half, two cuddling lantern sprites with rabbit-like ears, rounded bean bodies and tiny expressive faces, one soft rose pink and one peach cream, under a flowering cherry branch and a small warm moon at the upper right. A subtle golden petal trail gently leads to them. Lower edge layers of wine plum and rose garden shadows. Palette deep black cherry #29132B, aubergine, dusty rose, petal pink, warm apricot and ivory. Intimate and warm, richly art-directed, recognizable mascot silhouettes. Text and letters absent, no watermark, no border, no hearts in the sky. Make the moon and characters large enough for mobile at 350px wide, with 10% breathing room on the right. Keep left 45% dark and simple throughout, even near the lower left.

### Our Galaxy

> Use case: illustration-story. Asset: near-square, portrait-friendly background texture for Miyori's interactive Our Galaxy scene. Deep black cherry twilight outer space, an atmospheric flowing nebula with hand-painted dusty mauve, muted violet and petal rose wisps, a pale golden glow near the bottom right behind dark translucent clouds, subtle fine-grain paper texture like a printed picture book. Quietly romantic and wondrous. Low-contrast texture in the central 75% so app-rendered clickable stars and links stand out. A few tiny naturally scattered dim pinpricks of light, no bright individual large stars, no planet, no mascot, no lettering, no watermark, no border. Rich dark palette, rose-purple chromatic haze and a handcrafted surface, mobile scene backdrop.

### Photobooth

> Use case: illustration-story. Asset: wide 3:2 banner illustration for Miyori's romantic couples photobooth. Studio set in a warm cherry-plum shadow with vintage rose velvet curtains, handwritten love for analog photography conveyed through objects only: a small blush compact film camera angled on the right beside a paper photo strip of two soft rounded rabbit-eared lantern sprites (one rose, one vanilla-peach) next to a few petal fragments. Gentle golden studio light from the right, painterly gouache and paper grain, warm intimate editorial art. Characterful shapes and tactile satin, gouache, and paper surfaces. Leave left 52% visibly darker maroon and simple for overlaid app text. No words, numbers, lettering, watermark or border.

### Home

> Create an original landscape 3:2 mobile app hero illustration for the Miyori app, full bleed without any text or UI. The overall impression is richly colorful youthful romance, modern East Asian gouache storybook with delicate screenprint grain. In the RIGHT half of the image, two distinctive round lantern sprites with upright soft rabbit ears, one deep raspberry pink and one warm vanilla peach with tiny round faces, sit leaning together on a paper moon floating among rose camellias, jacaranda petals, orange fireflies and one small apricot crescent. Character silhouettes should be clear and legible at mobile width. Layer a vibrant raspberry/apricot/lilac garden and sky behind them. Reserve the entire left 47% as a smooth continuous dark black-cherry and dark raspberry atmosphere (#341027 at left), quiet with a few dim painted petals for cream overlay text. Keep the main characters vertically in center-right (at around 58% height) and leave 12% padding on right and bottom so wide responsive crops preserve them. Color buildup goes from calm deep wine on left to bright amaranth, saturated coral and lilac twilight on right. Cinematic composition, tangible handmade brushwork, lush and inviting, avoid hearts, pink monochrome, any UI, labels, letters, watermark, frame, border or mockup.

