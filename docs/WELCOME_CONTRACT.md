# Welcome film contract

29 December 2026, third version: the owner liked the second one and asked for far more invention, new chibi art that the app can use too, and a last page without the extras. The setup after it (name, chibi, partner, connect) keeps its steps.

- **Job:** show in under a minute what two people can do here. Watching is all there is to do.
- **Signature:** every page turns out to be a picture inside the next one. The day of two people becomes a photo, the photo a strip, the strip a frame on their wall, the room a Polaroid in their tree, and the whole night the snow globe the two of them hold. One painted heart leads through it.
- **Story:**
  1. *Send your heart over.* His morning, her night, a wall of clouds between. He blows a kiss, the heart knocks, squeezes through and wakes her; her day comes with it. Mood faces, then the widgets on a phone.
  2. *One question a day.* The heart ties a string between two tin cans. Two sealed answers run along it and open together: the same drink, and there it is, one cup with two straws.
  3. *Plan the next date.* The question card folds into a paper plane and they are on it. The string flies behind with date ideas and the calendar; the heart hops onto the day.
  4. *A photo booth for two.* The plane flies into the lens. Flash: they fill the picture, twice more, and then the picture shrinks into its strip.
  5. *A room, a cat, so many outfits.* The camera steps back from the frame the strip hangs in. The heart dresses them five times, and the cat steals it.
  6. *Little surprises.* The cat jumps into a present with the heart. Rattle, lid off: cat, teddy, letter, coupon, doodle, voice, songs.
  7. *Watch your story grow.* That evening shrinks into a Polaroid. They read under a blanket, the tree grows out of the light of the album and their photos hang in it.
  8. *Our little world.* The glass closes round it all and two faces look in: they hold it in their hands.
- **Last page:** that one line and the button. Nothing about backup, restore, privacy, accounts or Plus. An invite code and a backup wait behind "Already have a space?" on the first setup step.
- **Into the setup:** the globe opens like a lens and the first step, laid out behind it, comes through. Back closes it again. While it opens the film is held as one still picture, so only the opening moves. From Settings the button only returns.
- **Never shown:** counts, Plus marks, locked outfits.
- **Actions:** pages turn by themselves 0.75 s after they end. Pause, Next, Skip, swipe and Back work everywhere; going back stays on that page. Language sits in the bar on every page.
- **Motion:** no page swaps. Each page starts from the frame the last one rested on. Chibis follow `CHIBI_MOTION_CONTRACT.md`: they stay in place, breathe, sway and swap paintings; painted clouds hide a change of clothes. The heart, the plane, things and the cat do the travelling.
- **Pictures:** painted art only. New paintings are cut by `tool/chibi/cut_story.py`.
- **States:** reduced motion or Effects Off shows each page's resting frame at once with no ticker and no page turning. A screen reader or text from 150% also stops the page turning. While pictures load the sky is already there. A picture that fails is left out.
- **Layout:** picture above, words below; side by side when the window is short or wide. The main button is always in view, words scroll at large text. Checked at 320, 390, 840 and 1280 px, and at 2x text.
- **On a PC (31/12):** the words' panel and the four setup steps are laid out as in a 1280 x 720 window and drawn up to 1.6 times as large in a larger one (`lib/ui/pc_window.dart`). Enter and Space press the button, Page Up and Down and the arrows turn pages, Esc goes to the last page, and one step back in the setup.
- **Rejected:** taps on the picture, choosing or typing anything, slides without a shared object, jumping or walking chibis, shape-drawn art, icon discs, the padlock, links on the last page.

## Where the new paintings live in the app

| Painting | In the film | In the app |
| --- | --- | --- |
| `chibi-an-morning`, `chibi-minh-sleepy` | page 1 | Love Ping "Good morning", "Good night" |
| `chibi-an-tincan`, `chibi-minh-tincan` | page 2 | Love Ping "Call me?", "Thinking of you"; Thumb kiss without a partner |
| `chibi-an-teddy`, `chibi-minh-letter` | page 6 | Love Ping "Hug", "Missing you"; empty wishlist, empty postbox |
| `duo/duo-plane`, `duo/duo-fort` | pages 3, 7 | scenes of the day on Home; empty Date Planner, empty albums |
| `duo/duo-globe` | page 8 | film only |
| `pet/pet-heart` | page 5 | Love Ping "On my way"; empty activity |
| `pet/pet-box` | page 6 | no coupons yet |
| `pet/pet-nap` | not used | empty Trash, no archived coupons |
