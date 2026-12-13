# Miyori release state

Follows [RELEASE_PLAYBOOK_FOR_AGENTS.md](RELEASE_PLAYBOOK_FOR_AGENTS.md). Keep this short.

## Decisions (owner, 2026-12-11)
- Store name: **Miyori**. Package / bundle id: **com.apps.winka.miyori**. App Group: `group.com.apps.winka.miyori`.
- Couple plans only (no solo tier): one partner buys, both use them while paired (server couple grant).

  | Product id (same on both stores) | Type | USD | VND |
  |---|---|---|---|
  | `miyori_plus_monthly` | subscription, 1 month | 9.99 | 129.000 |
  | `miyori_plus_6months` | subscription, 6 months | 44.99 | 579.000 |
  | `miyori_plus_yearly` | subscription, 1 year | 69.99 | 899.000 |
  | `miyori_plus_lifetime` | one-time (Play) / non-consumable (Apple) | 149.99 | 1.899.000 |

  - Apple: the three subscriptions share one group, "Miyori Plus".
  - Play: three subscription products, each with one auto-renewing base plan.
  - Switching between periods inside the app is not built yet; users switch from the store's subscription page.
- Cloud storage per couple: Free 100 MB; every Plus plan, Lifetime included, 5 GB (migration 0033).
- Apple Family Sharing: leave OFF. It can't be turned off once on, and the couple grant already covers the partner.
- Play server allow-list: `MIYORI_PLAY_PRODUCTS=monthly:miyori_plus_monthly,monthly:miyori_plus_6months,monthly:miyori_plus_yearly,lifetime:miyori_plus_lifetime`; the same for `MIYORI_APPLE_PRODUCTS`.

## Done
- §1.1 Package id renamed in Android (namespace, applicationId, Kotlin dir, widget action) and iOS (bundle ids, App Group). Debug APK rebuilt OK.
- §1.2 Upload key: `~/.secrets/miyori-upload.jks`, alias `upload`. Passwords are in `~/.secrets/miyori-upload.properties`, copied to the git-ignored `android/key.properties`.
- §1.3 Release AAB signed (guest-mode defines, obfuscated). §1.4 manifests fixed: microphone kept for voice notes, geolocator background service removed. §1.5 iOS PrivacyInfo.xcprivacy and Info.plist keys. §1.7 release APK smoke test on emulator-5556 OK.
- §1.6 Store texts, icon (512), feature graphic (1024×500) and phone screenshots (en-US ×6, vi ×3, 1080×1920) in `android/fastlane`; uploaded with `play.py listing --images`.
- Paywall redesigned for couples.
- §3 Website: branch `miyori-pages` in winka-studio, commit d5f2aef, pushed but NOT merged.
  - It still has [CONFIRM] items: Supabase region, email provider, log retention, backup retention, minimum age, shutdown notice, and the email-deletion response time.
- §5 Play Console: app Miyori created (com.apps.winka.miyori). versionCode 1 is a draft on `alpha`. Products created and active: miyori_plus_monthly, miyori_plus_6months, miyori_plus_yearly, miyori_plus_lifetime. Listing texts, contact email and website set.

## Next
- Owner: Publishing overview → "Gửi 16 nội dung thay đổi để được xem xét" → confirm. (Claude was blocked from this final click.)
- After approval: record the opt-in link (https://play.google.com/apps/testing/com.apps.winka.miyori) and run 12 testers × 14 days.
- §2 Supabase: project `Miyori`, ref `joayairmaoytocagvted`, Singapore, Free plan (owner accepts pausing risk during testing; move to Pro before production).
  - Done: migrations 0001–0034 applied, 6 Edge Functions deployed, cron secrets + package + products set as Edge secrets (`~/.secrets/miyori-edge.env`), 10 Vault entries, 11 cron jobs, Auth site URL / redirect / OTP 6 digits 300 s / TOTP.
  - DB password `~/.secrets/miyori-supabase-db.txt`; CLI token `~/.secrets/supabase-access-token.txt` (expires after 7 days). `miyori.v3.local.json` holds the public URL and publishable key.
  - Blocker: sign-in needs the 6-digit code template, which the Free plan only allows with custom SMTP.
  - Still missing: `MIYORI_PLAY_SERVICE_ACCOUNT` (dedicated, financial-data only), RTDN (`MIYORI_RTDN_*`), FCM (`MIYORI_FCM_*`), demo review account.

- Google sign-in (2026-12-11): Cloud project `miyori` (quota raised). Consent screen Miyori, External, **In production**, support/contact apps.winka.studio@gmail.com, home https://winka.top/, privacy/terms on winka.top, authorized domains winka.top + joayairmaoytocagvted.supabase.co, no logo (avoids brand verification). Web OAuth client "Miyori Supabase Auth" with redirect https://joayairmaoytocagvted.supabase.co/auth/v1/callback; id/secret in `~/.secrets/miyori-google-oauth.env`. Supabase Google provider enabled; /auth/v1/authorize redirects to Google with this client. Not yet tested end to end on a device.
- Website live: winka.top/{en,vi}/apps/miyori/{privacy,terms,data-deletion}/ return 200.

- Play app id 4972259427847607995 (2026-12-11). App content all done: privacy URL, no ads, no Ad ID, not government, trader = yes, finance/health none, IARC questionnaire (category "other", UGC between invited partners, digital purchases, no precise location; result 12+/ESRB Teen), testing credentials = none needed (guest mode covers the app; owner decision), target audience 18+, Data safety (collected, not shared, encrypted in transit, OAuth accounts, deletion URL data-deletion page; all types optional, purposes app functionality ± account management). Mood check-in treated as not a health feature.
- Store settings: category Lifestyle (Lối sống); contact apps.winka.studio@gmail.com + https://winka.top/.
- versionCode 2 (1.0.0, cloud defines from `miyori.v3.local.json`, sign-in google only, FCM empty) uploaded to alpha and saved as the closed-testing release; testers: Google Groups testers-community@ + winka-tester@googlegroups.com; 178 countries. `play.py complete` fails while the app is a draft app ("Only releases with status draft"); use the Console instead.

- Billing secrets (2026-12-11): MIYORI_BILLING_SEAL_KEY generated (in `~/.secrets/miyori-edge.env`), MIYORI_BILLING_ENVIRONMENTS=production,sandbox (switch to production before the public launch), MIYORI_PLAY_SERVICE_ACCOUNT set from `~/.secrets/miyori-play-billing-sa.json` (miyori-play-billing@miyori.iam.gserviceaccount.com; Android Publisher API enabled in Cloud project miyori; invited in Play Console for Miyori only: view app info + view financial data). A probe right after the invite returned 404 applicationNotFound: recheck after propagation (up to ~24 h).
- Web account deletion now confirms with Google sign-in (PKCE) at https://winka.top/apps/miyori/delete-account/ (Supabase redirect allow list includes it). The data-deletion page links to it; the email fallback stays.

- FCM (2026-12-11): Firebase added to Cloud project `miyori` (Google Analytics OFF). Android app com.apps.winka.miyori registered; MIYORI_FCM_{API_KEY,APP_ID,SENDER_ID,PROJECT_ID} filled in `miyori.v3.local.json` (client defines; no google-services.json needed). Server: service account miyori-fcm-sender@ (role Firebase Cloud Messaging API Admin), key `~/.secrets/miyori-fcm-sender-sa.json`, Supabase secrets MIYORI_FCM_SERVICE_ACCOUNT + MIYORI_FCM_PROJECT_ID. validate_only probe → 400 INVALID_ARGUMENT for a fake token (auth OK). Client push needs the next build (1.0.0 (3)).
- RTDN (2026-12-11): Pub/Sub topic projects/miyori/topics/play-rtdn (publisher: google-play-developer-notifications@system.gserviceaccount.com); push subscription play-rtdn-supabase → https://joayairmaoytocagvted.supabase.co/functions/v1/miyori-store-notifications/google with OIDC (SA miyori-rtdn-push@, audience = endpoint URL; Pub/Sub agent has Token Creator). Supabase secrets MIYORI_RTDN_AUDIENCE / MIYORI_RTDN_SERVICE_ACCOUNT. Play Console RTDN enabled (subscriptions, voided and all one-time products). Test notification reached the function: store_notifications row google/done.

- Owner decisions (2026-12-12): E2EE cloud sync disabled for 1.0 (C14, migration 0049, flag `e2ee_sync`=false on hosted). Stay on the Supabase Free plan: GitHub Actions keep-alive (`.github/workflows/supabase-keepalive.yml` on main, every 2 days) prevents pausing. Migrations 0040–0049 applied (0042/C8 held). 12-tester tasks dropped from the production checklist.

## Open issues
- E2EE is off for 1.0; C7/C11 must land before re-enabling it.
- Database backup on the Free plan: owner decision 2026-12-13: turn it on right after the production launch (GitHub encrypted daily dump recommended, 30 days). Until then the privacy page must not promise backups.
- versionCode 3 (1.0.0, 2026-12-13): FCM client defines, Love Book order/covers, scrapbook free crop, Voice Diary pause/resume, capsule notices. Built on the second PC (key.properties storeFile points to C:/Users/Winka/.secrets there), alpha completed via play.py.
- versionCode 4 (1.0.0, 2026-12-13): two-account emulator test passed (Google sign-in on both, pairing, shared date both ways, push both ways, shared note, Voice Diary pause/resume). Fixed: Google account chooser (prompt=select_account), invite-code joiner now creates a local space, notes default shared + share offer after save, push switch progress, pinned setup finish, Voice Diary one-step save. Alpha completed. Not done: push when a plan is shared (needs an Edge Function change).
- versionCode 5 (1.0.0, 2026-12-13): polish round: Us = profile + keepsakes, Together = things you do (no duplicate tiles); Widget Studio gallery first; question buttons renamed; untitled voice entries show length; Plus shows cloud space first and hides the 6-month plan (product kept on Play/server); Plus prices never wrap; bell label; Activity lists notes/wishes/playlists/expenses. Push texts name the shared plan kind (dispatch-miyori-push v9). Alpha completed.
- versionCode 6 (1.0.0, 2026-12-13): polish round 2 (docs/POLISH_ROUND_2.md): Today together card with ritual streak, On this day, milestone celebrations; nav bubble centred; hold/double-tap hearts, swipe journal entries, shake to hug, heartbeat ping (preset love + note 'heartbeat', no migration); hero plates and mood faces; empty pages with both chibis; chibis sleep 23-06; soft synthesized sounds behind the Sounds switch; tiles grow into their page; Love Ping widget heart opens miyori://ping/heartbeat and sends at once. Deferred: thumb kiss (Realtime broadcast needs a new realtime.messages INSERT policy). Alpha completed.
- versionCode 7 (1.0.0, 2026-12-13): Thumb kiss (private Realtime channel miyori-touch:<couples.touch_channel>, migration 202612130050; presence + broadcast, nothing stored), invite via Love Ping note 'thumbkiss'; Home hug opt-in (setting showTogether, both must turn it on); notice_fill labels love_ping heartbeat/thumbkiss (migration 202612130051) and dispatch-miyori-push says so; Today card counts cloud pings and the shared question, reveal when both are done; Voice of Love sends through the cloud as a shared memory tagged 'Voice of Love' (copy of the recording, max 3 min); voice note composer has no separate Keep step; prop art for empty pages (assets/illustrations/empty); page() grows from the last tap; new-star bursts in Galaxy; iOS ping widget heartbeat link (not built on a Mac yet). New store listing text (en/vi) pushed with this build. Landing page on winka-studio branch miyori-landing (not merged). Alpha completed.
- versionCode 8 (1.0.0, 2026-12-13): motion and layout. Icons pop out of their tiles (9 icons split into base/part layers in assets/illustrations/keobong/parts, props, whole-icon acts) and fly into the page title (FeatureMark Hero); chibis peek over tapped tiles, idle tricks every 7-14 s, a partner's ping makes their chibi run in (PingArrival, on notices of kind love_ping), balloon pull-to-refresh on Home, high five when both are done, who answered on the shared question, sulk after an Angry check-in (cloud, huff, shut eyes) until a ping; mood faces act out their mood; fewer heart eyes (heart pose only where love is the point). Four tabs (Home, Journal, Together, Us); Home = counter, Today with one next step, next date, one memory; Together in three shelves; Widget Studio in Us. Paired couples open the shared question from the Question tile. The account hint channel now rejoins after an error or close (pings and shared changes no longer wait for a push). Alpha.
- versionCode 9 (1.0.0, 2026-12-14): chibis dress for the day (night cap 23-06, party hat on the anniversary, santa 20-26 Dec, witch 25-31 Oct, marigold first 3 days of Tet 2027-2030; only when no hat is chosen; switch 'Dress up for the day' in Customize home), today's check-in mood beside each head on Home, sun or moon over the couple, a chibi hops along the tab bar, a wave at the end of the journal (4+ entries), water drops on the tree for moments added since the last visit (preference treeSeen). Alpha.
- Next build (10, not uploaded yet): avatars look the same on both phones (missing hair/skin/outfit filled from the person's name; auto-share once when paired). Today's mood replaces the daily check-in (Home card + Together tile + widget/reminder/shortcut text): 8 moods shared through the cloud check-in ledger; migration 202612140052 (applied 2026-12-14) adds soothe_act/step/answer to checkin_shares, RPCs checkin_soothe/checkin_answer and notices mood_shared/mood_soothed/mood_answered. Angry: sorry or sign, then flowers or bubble tea, then a gift; "Not yet" twice at most, the third act cannot be refused; Forgive makes the chibis hug. Low moods take hug, warm drink or come over, then Thank you. New chibi poses (sulk, sorry, flowers, boba, sign, gift, hug, sad, tired, sit, dance) and bust faces (angry, tired) by Codex, base outfit, 4-frame idle loops. Removed from the app (data kept, old links still open): Daily check-in, Shared notes, Couple Expenses, Love Fortune Cookie, Our Galaxy; merged: Calendar into Date Planner, Love Wishlist into Bucket list, Thumb kiss into Love Ping, Our Firsts into Our timeline. dispatch-miyori-push mood texts written, deploy waits for the owner's OK.
- Store screenshots (2026-12-14): 8 captioned shots per language (en-US with English UI, vi with Vietnamese UI), captions from the ASO plan with hand line breaks, composed by `python tool/store_compose.py <shots dir> android/fastlane/metadata/android assets/fonts/Baloo2-800.ttf` from emulator captures (`s1..s8-full.png`, `w3` = widgets in tooling/widget-host from Handy-Suite, `-vi` variants); pushed with `play.py listing --images`. No E2EE claim (off in release builds).
- Custom SMTP: not needed (owner 2026-12-13). Release builds offer Google only (Apple to be added for iOS); account deletion re-confirms through the provider, not an email code.
- C8 (sealed upload size policy) held pending a live Storage test.

## Tooling on this PC
- gstack browse installed (`~/.claude/skills/gstack/browse/dist/browse.exe`); run it from the repo root.
