# Art needs

Drawings the motion work would use but that do not exist yet. Draw them in the Kẹo bông sticker style ([art-direction-keobong.md](art-direction-keobong.md)) and cut them with `tool/chibi/`. The code works without them today.

| # | Item | Size and format | Where it goes | Today without it |
|---|---|---|---|---|
| 1 | **Yawn drawing** for An and Minh, standing and bust (base outfit; costumes optional). One frame: eyes squeezed, mouth open, one hand at the mouth. | 600×850 standing, 600×600 bust, webp with `-skin` and `-outfit` masks like the other frames | `ChibiDoze` in `lib/ui/keobong.dart`: shown for about 600 ms before a chibi falls asleep | The chibi tilts a little and closes its eyes (blink frame C, or the sleep bust) |
| 2 | **Sleeping standing pose** for An and Minh: eyes closed, head dropped slightly, arms loose. Three idle frames (slow breathing). | 600×850, webp + masks, frames `-1`…`-3` | `ChibiDoze`: the standing chibi while dozing | Holds the blink drawing (frame C) of the stand, wave and camera poses; other poses hold frame A |
| 3 | **Date Jar** (motion review M4, not built yet): a candy jar with folded paper slips, and one paper slip folded and unfolded. | Jar 512×512, slip 256×160 folded + 256×256 open, transparent webp | `lib/ui/date_planner.dart` draw animation | The draw goes straight to the idea's page (a code-drawn jar is also possible) |
| 4 | **Seasonal sprites** (motion review M8, not built yet): a paper lantern, a cherry petal, a snowflake. | 96×96 each, transparent webp | `KeoBongBackdrop` seasonal drift | Not built |
