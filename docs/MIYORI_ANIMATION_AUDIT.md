# Miyori painted character audit, 21 December 2026

Baseline 1c45af5. Inventory covers chibi animation in lib, including parent transforms and effects that accompany a character. Distances are logical pixels or fractions of sprite width W. Travel times depend on layout and interruptions. See CHIBI_MOTION_CONTRACT.md for replacement timings.

| Source and trigger | Previous movement and timing | Decision and reason |
|---|---|---|
| keobong.dart LivelyChibi, visible awake character | X ±0.6%, Y ±1.2%, 2.8 s | SIMPLIFY to slow vertical breathing with feet fixed |
| LivelyChibi action sheets, stand/camera/smile, wave, cheer, heart/love, happy | 9 full drawings at 12 fps, wave twice, holds 0.7–5 s, includes airborne cheer | REMOVE uncontrolled body changes |
| LivelyChibi costume and mood idle | alternate 3 drawings every 170–1100 ms | REMOVE visible pose shifts |
| LivelyChibi blink | sleep bust for 140 ms every 4–6 s or baked into action | SIMPLIFY to registered smile/sleep and stand/stand-2 pairs |
| LivelyChibi idle roll every 7–14 s | hop 14% W in 520 ms, width to 75% and mirror in 360 ms, 4° sway in 1 s or laugh 1.4 s | REMOVE random tricks compete with expressions |
| LivelyChibi paired lean | 5.2° over 1.6 s every 7–10 s | REMOVE rigid pivot |
| LivelyChibi arrival, tap and wake | 350 ms delayed hop or immediate 14% W rise, 10% squash, happy 900 ms and 9° tilt | SIMPLIFY arrival and boop in place |
| ChibiDoze after 40 s | shut eyes, −4.3° in 260 ms, z every 6 s | SIMPLIFY keep rest and wake without rotation |
| _Puff on tap or idle | 3 symbols rise 45% W over 1.1 s | SIMPLIFY smaller emotion-specific particles |
| main.dart and chibi_stage.dart daily greet and meet | edge to bar, host drops down, 5 px hops in 420 ms each, waits 1.5–1.6 s then returns | REMOVE both screen crossings |
| ChibiStage barWalk, heartChase | bar lane traversal, 7 px hop in 420 ms or trip 620 ms, catch 650 ms | REMOVE walking and jumping |
| ChibiStage ledgeSit, peek, nap, scroll response | climbs a body height in ~350 ms, peeks ~2 s or sits 5–8 s, follows scroll with up to .3 rad sway, naps after 40 s idle | REMOVE perches and moving overlays |
| chibi_walk.dart ChibiStride, ChibiGait, ChibiFigure and chibi_poses.dart | 1.7 W/s, 5.5% W bob, 4° lean, 35° yaw in 220 ms, 7% settle squash in 180 ms | REMOVE common locomotion engine and selectors |
| roaming_chibi.dart behind tabs, Home visitor switch | crosses screen, 14–26 s visits, 3–7 s sits and 1.6 s waves | REMOVE visitor and obsolete control |
| keobong.dart FloatingNavBar selected tab | 520 ms slot travel, 18 px hops, 140 ms yaw | REMOVE tween, place mascot directly |
| couple_room.dart room and sofa | random x 140–1060 in 1200 px room and variable floor depth, sit 6–12 s, wave 1.6 s | SIMPLIFY fixed couple with tap |
| pet.dart room companion | after five idle beats, walk 28% W and back, six 105 ms drawings each way | REMOVE walk and flip, leave feeding and care alone |
| chibi_moments.dart PingArrival at fresh Love Ping | 4.2 s offscreen delivery, heart and kiss then reverse | REMOVE runner, retain notice |
| BalloonRefresh on Home pull | up to 154 px pull, 260 ms reset, 260 px flight with ±14 px sway and .08 rad rotation in 900 ms | SIMPLIFY keep refresh and balloons only |
| HighFive after both complete the daily activities, today_card.dart | 70 px approach, 16% W jump and 22 px rebound in 1.5 s | SIMPLIFY fixed happy pair |
| AnswerPair on answer | elastic scale from zero 350 ms, cheer hop and lean | SIMPLIFY smile to happy bust for both default and dressed characters |
| ListEnd in couple_journal.dart | 72 px wave with repeated 12 fps action | SIMPLIFY hold painted wave |
| stage_motion.dart PoseSwap on Home, couple_touch.dart and today_mood.dart | 32% squash, stretch and dust 520 ms | SIMPLIFY expression fade, boop, direct full pose swap to avoid double faces |
| HopIn on act/hug | three 16 px hops, up to 70 px across, 4° tilt in 1050 ms | REMOVE sideways motion |
| Grabbable on hold | ±140 px x, −120…30 y, ±.6 rad, 820 ms drop, 14% squash 260 ms | REMOVE doll drag |
| Duet on calm day and mood gap | ±.1 rad in 1.5 s every 8–12 s, gap 56 to −28% W over 700 ms | REMOVE lean and travel |
| duo_scene.dart on calm day or forgiveness | 4 drawings every 260 ms across all 12 scenes including dance and high five | SIMPLIFY keep first illustration |
| RainCloud for sulk | ±3 px in 2.4 s, 5 drops, storm flash | SIMPLIFY gentle drizzle without flash |
| MakeUpBurst on forgiveness or pairing | 10 hearts to 42% panel width and rainbow over 1.9 s | SIMPLIFY fewer hearts near couple |
| SulkCloud, Huff, MoodBubble on Home and Today | 3 px lift in 1.8 s, 3 puffs travel 26 px in 900 ms, static 22 px face | KEEP only decorations move |
| home.dart hero presence, sulk and welcome | 0–400 px elastic gap in 650 ms, ±10.8° over 600 ms, welcome hop | REMOVE rotation and position changes |
| design.dart feature tile, Empty and Scene | 46 px peek over 560 ms, empty hop and paired leans | REMOVE peek, use shared idle |
| design.dart booth, photobooth and cameo lens, motion.dart FlashPop | rays within .3 W for 650 ms every 4.2–6 s | SIMPLIFY keep the glint only over a drawn camera |
| avatar_art.dart preview, export and pose selection | instant preset rotations .07–.42 rad, dancing offset 4% H | REMOVE rigid angles and offset, keep mirrored placement and a painted dance |
| journal.dart mood, voice.dart playback, world_views.dart wardrobe | hop on show, voice waveform scales X −3% and Y +6% per audio update, shared idle | SIMPLIFY shared expression and idle |
| onboarding.dart hero/name/look/partner/finish | 22% slide 460 ms, hop and lean, mini look 0–100% in 260 ms, partner opacity .45–1 in 380 ms | SIMPLIFY fade and shared idle |
| wardrobe_editor.dart TryOn in onboarding and world_views | 260 ms twirl to 4% width or 12 px drop and 6% squash in 300 ms | REMOVE preview distortion, update wardrobe directly |
| paywall.dart paired busts | delayed hop and opposite leans | REMOVE tricks, keep independent heart decoration (22% double pulse over 700 ms) |
| cloud_space.dart open invitation | partner opacity .28–.50 twice per 1.1 s beat | SIMPLIFY constant .40 pending portrait, heart still beats |
| pairing_moment.dart connection | offscreen entrance, 22 px hops and 5% squeeze in 2.8 s scene | SIMPLIFY fade stationary hug |
| thumb_kiss.dart presence | elastic gap 40–260 to 0 and partner opacity .35–1 in 700 ms | SIMPLIFY fixed positions and fade |
| motion.dart celebration | 200 px rise, two 10 px hops and exit over 2.3 s | SIMPLIFY fade happy bust with six sparkles, cut airborne cheer and confetti |

The old selectors in chibi_poses.dart covered walk, back/front walk, turn, run, jog with heart, skip, tiptoe, trip, climb, hang, slide, jump/land and brake. They also drove carry, wave, peek, nap, sit variants, stretch/yawn, heart hands, kiss, catch, tab peeks and pair sheets. REMOVE the selectors with their stage, including its detached expression and prop layers. Still paintings remain available to ordinary poses. All 816 existing jump/lean/turn/walk files matched by the audit are also present on origin/miyori-2d-motion. Keep shared art and generated metadata.

Partner care has only one profile Hero endpoint. Wallpaper, wrapped story portraits and camera placements have no autonomous character loop. The navbar mascot is a static indicator on the selected tab. The audit covers character movement and character effects, including transforms applied by their parents. Page navigation, scrolling, user placement of stickers, independent pet care, weather, controls, text and background decorations are separate.
