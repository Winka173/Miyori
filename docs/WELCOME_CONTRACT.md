# Welcome film contract

29 December 2026. Rebuilds the first screen of `lib/ui/onboarding.dart`. The setup after it (name, chibi, partner, connect) is unchanged.

- **Job:** show in under 35 seconds why two people would want this app. Watching is all there is to do.
- **Signature:** one painted heart goes through all five pages. An blows it to Minh, it becomes the heart in the daily question's bubble, presses the booth's shutter and seals the photo strip, opens the room and swirls outfits round the couple, then clicks into place as the lock of their snow globe: "Our little world."
- **Pages:** Love Ping, Daily question, Photobooth, Room with cat and wardrobe, the globe (the door). Only features in the code. Outfits shown are free ones.
- **Actions:** Next on four pages, Skip everywhere, one main button on the door (`Create our space`; from Settings, `Back to Miyori`). The door also keeps the ways in the app needs: invite code, encrypted backup, privacy. Language sits in the bar on every page. Swipe and Back turn pages.
- **Motion:** each page plays once from the frame the last one rested on, then rests with quiet life (breath, blink, petals, butterflies). Chibis follow `CHIBI_MOTION_CONTRACT.md`: they stay in place and swap paintings. The heart, the camera, letters, photos and weather do the travelling. Everything is painted art; paper cards and light are the only drawn surfaces.
- **States:** reduced motion or Effects Off shows each page's resting frame at once with no ticker. While pictures load the sky is already there. A picture that fails is left out.
- **Layout:** picture above, words below; side by side when the window is short or wide. The main button is always in view, words scroll at large text. Checked at 320, 390, 840 and 1280 px, and at 2x text.
- **Rejected:** taps on the picture, choosing or typing anything, slides without a shared object, jumping or walking chibis, shape-drawn art, locked outfits.
