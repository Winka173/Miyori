# Painted chibi motion contract

21 December 2026 · See [the animation audit](MIYORI_ANIMATION_AUDIT.md) for the previous behaviour and decisions.

## Fixed composition

Use the painted webp, its skin and outfit masks and the wardrobe anchors from the same drawing. The layout owns the slot. Keep the body upright, with no animated translation, rotation, mirror, perspective or travelling overlay. A static reflection may face a partner. The rendered centre must stay within 2% of the unscaled height of the slot and rotation must stay within 1.5°. The current effects apply zero rotation. The head can change angle **inside** a painting.

Use `Chibi` for still art and `LivelyChibi` for idle and touch feedback. No whole-body action sheets. Selected tabs place their own indicator directly. The room has fixed positions. Love Ping keeps its notice. A pull shows a balloon progress indicator. A completed answer changes the face. A daily duo scene displays one painting.

## Timing and fallback

All durations below refer to the active effect. With system Reduce Motion or Effects Off (`KeoBong.still`), show the requested painting immediately at its normal size. No ambient or reaction frames, fades or moving particles. Static labels and mood indicators stay readable. A pairing still can be dismissed. The decorative celebration is skipped.

| Trigger | Duration and curve | Visible change |
|---|---|---|
| Awake idle, full effects | 3.6 s per cycle, raised cosine | X stays 1. Y goes 1 → 1.012 → 1 about bottom centre. No translation. |
| Awake standing or smiling bust | 120 ms step, random 4–7 s interval | Swap stand to stand-2, or bust-smile to bust-sleep, then back. The closed-eye drawings match the base art. Skip incompatible poses and active tilt. |
| Bust expression changes | 180 ms, ease-out cubic opacity on each layer, sine pop | Crossfade existing faces including smile, happy, love and sleep. Only the incoming face scales 1 → 1.04 → 1 around its centre. |
| Full pose changes | Immediate | Swap the complete painting in the same slot. A bow and a hug have different face positions and must never overlap. |
| An or Minh standing in default clothing, acts enabled | 16 fps for nine beats (562.5 ms), random 8–12 s interval | Drawings 1, 3, 4, 5, 5, 4, 7, 9, 1 ease into a held peak and return to neutral. No sprite rotation. Skip while blinking or reacting. Costumes, busts and special poses never tilt. |
| Tap or live boop | 250 ms, 90 ms ease-out then 160 ms ease-out-back | X to 1.03, Y to .97, soft return. Three staggered hearts last 700 ms. |
| Love, happy or sleep with acts enabled | 700 ms every 6 s plus the character delay | Three hearts, sparkles or z marks. Linear rise .26 width, sinusoidal drift .025 width, fade over final 30% of each particle. |
| No touch for 40 s, then next touch | Instant rest and wake | Closed eyes where available, breathing paused, periodic z marks. No nod or startle. |
| Mount or departure | 240 ms ease-out, reversed on exit | Opacity 0–1 and centred uniform scale .94–1. Ordinary navigation owns page removal. Onboarding step and mini preview fades last 240 ms. |
| Partner presence | 240 ms opacity only | Thumb kiss .35–1 and onboarding .45–1. Waiting invitation holds at .40. No gap tween. |
| Pairing once per space | 2.8 s, 224 ms in and 280 ms out | Linear scene opacity with .94–1 ease-out on each fixed actor, five hearts after 672 ms. Costumes use their standing art. |
| Celebration | 2.3 s, 230 ms ease-out at each end | Happy bust, centred .94–1 fade and six sparkles behind it. Ease-out cubic spread over 920 ms with a 68 px nominal radius. |

## Decorations

- A sulk cloud rises 3 logical pixels on a half sine over 1.8 s. The rain cloud moves ±3 pixels in 2.4 s with five linear falling drops and no lightning. A static cloud remains in reduced motion.
- Three cheek puffs travel up to 26 pixels and fade in 900 ms every 2.6–3.2 s. The mood bubble is always static.
- Forgiveness or pairing opens five hearts with ease-out spread up to 58 pixels per side and a sine lift of 14 pixels over 1.9 s. No burst in reduced motion.
- Only an actual painted camera gets a lens sparkle. Its 650 ms ease-out cubic expansion stays within .3 character widths and fades out. Repeat interval is 4.2–6 s. No glint in reduced motion.

## Checks

Ambient breathing and decorations use timer-started `AmbientPulse` cycles. Idle timers stop under disabled ticker mode. Normal widget tests leave ambient scheduling off. `LivelyChibi.debugPlayIdle` selects minimum intervals for deterministic captures. Precache matching sprite and mask files at display resolution.

Run the focused motion and wardrobe tests. In particular, `test/chibi_simple_test.dart` measures the rendered image against the layout slot through arrival, tap and breathing, checks the tilt and blink timing, and guards against retired widgets. For visual review set `SHOTS_DIR` and run `flutter test --no-pub tool/simple_motion_test.dart`. Optional `SHOTS_ONLY` takes comma-separated effect names. Check both backgrounds, both defaults, Minh’s wedding dress and An’s hoodie. Reject lifted feet, double faces on full poses, rigid tilts and particles that hide expressions.
