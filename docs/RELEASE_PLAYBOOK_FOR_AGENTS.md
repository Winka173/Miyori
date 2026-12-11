# Release playbook for agents: Play Console, Google Cloud, Supabase, website, App Store

Written 2026-12-11 for an agent that has a nearly finished Flutter app in its own
repo and must take it to Google Play, the App Store and the website the way the
Handy apps were released. Everything here was done for real on Handy Docs and
Handy Photo (Dec 2026) unless marked **(new for Supabase)**. Read it top to
bottom once, then work section by section. Keep a short state file
(`<repo>/docs/RELEASE_STATE.md`, under 2k tokens) and update it after each step.

Placeholders: `<App>` = store name (for example "Handy Notes"), `<app>` = short
id (`notes`), `<pkg>` = `com.apps.winka.<app>` (Android application id and iOS
bundle id), `<repo>` = the app's repo.

---

## 0. Ground rules (read first)

**Who does what**

- The owner signs in to Google, Apple, Supabase and Cloudflare and types every
  password or 2-step code. Stop at any password or 2FA screen and ask.
- The agent does everything else: fills forms, uploads, runs the APIs, writes
  the texts, builds, tests.
- The owner has authorised the agent to tick the Play Console declarations:
  - Developer Program Policies and US export laws on "Tạo ứng dụng";
  - the IARC terms;
  - the App content forms.

  The Claude Code auto-mode safety check may still block a tick. If it does, say
  which page and which box, and ask the owner to say "tick it yourself" (that
  worked) or to tick it.

- Merging to `main` of the website repo `winka-studio` publishes winka.top. Push
  a branch, then ask the owner before merging.
- Never print, commit or paste secrets: passwords, keystores, service-account
  JSON, Supabase `service_role` key. They live in `~/.secrets/` only.
- Contact facts:
  - Public developer email: `apps.winka.studio@gmail.com`.
  - Website: `https://winka.top`.
  - Never put the owner's personal email or street address on a page.
- The Play Console is in **Vietnamese**. Labels below are the Vietnamese ones the
  owner sees.

**Fixed identities**

| Thing                             | Value                                                                                                     |
| --------------------------------- | --------------------------------------------------------------------------------------------------------- |
| Play developer account            | "Winka Studio", id `5080364487976666246`, personal account, declared **trader**                           |
| Play service account for API      | `~/.secrets/play-publisher.json` (account-level access; works for new apps at once)                       |
| Apple team                        | `69TBX2U2XS` (automatic signing)                                                                          |
| Price of Pro (if the app has one) | one-time, USD 9.99 / VN 129.000đ, product id `<app>_pro` (Handy apps use `handy_<app>_pro`)               |
| Website                           | winka.top on Cloudflare Pages, repo `C:\Users\Winka\Projects\winka-studio`, `main` auto-deploys           |
| Tester groups                     | `testers-community@googlegroups.com` and `winka-tester@googlegroups.com`                                  |
| License testing                   | Quản lý tài khoản › Cài đặt ứng dụng Play › Thử nghiệm giấy phép = group `winka-tester`, RESPOND_NORMALLY |

**Browser driving (gstack `$B`)**

- `B="$HOME/.claude/skills/gstack/browse/dist/browse"`.
- Always run `$B` from `C:\Users\Winka\Projects\Handy-Suite`. That repo's browser
  profile is the one signed in to Play Console. Another cwd gives a signed-out
  browser.
- `$B status` shows `Mode: launched` (headless, signed out)? Run `$B stop` then
  `$B connect`.
- A sign-in page is often false. Run `$B goto` the page up to 3 times. Still
  signed out? Run `$B handoff "Sign in to Play Console"`, wait for the owner,
  then `$B resume`.
- Play forms are Angular. Snapshot refs sometimes land in a hidden iframe:
  - Clicks: prefer `$B js "(()=>{const b=[...document.querySelectorAll('button')].find(b=>b.innerText.trim()=='Lưu');b.click()})()"`.
  - Text fields: `$B click @ref` then `$B type "…"`. Setting `.value` does not
    register.
- After every Save, read the page for "Đã lưu thay đổi".

---

## 1. Prepare the repo (before any console)

1. **Ids and version.**
   - `applicationId` and the iOS bundle id are `<pkg>`. Debug builds may use a
     suffix.
   - Version `1.0.0+1` for the first upload. Every upload needs a higher build
     number (`+2`, `+3`, …).
2. **Release signing (Android).**
   - Make the key:
     `keytool -genkeypair -v -keystore ~/handy-<app>-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000`.
   - Passwords go only in `~/.secrets/handy-<app>-upload.properties`. Copy that
     file to the git-ignored `android/key.properties`.
   - `android/app/build.gradle.kts` signs the release build from it.
   - Check `.gitignore` covers `key.properties` and `*.jks`.
   - Check the bundle is signed: `unzip -l app-release.aab | grep META-INF/.*RSA`
     must show an UPLOAD signature.
3. **Build the release AAB** with your app's dart-defines:
   `flutter build appbundle --release --obfuscate --split-debug-info=build/symbols`.
   - "Missing classes detected while running R8" usually comes from ML Kit text
     recognition. Add `android/app/proguard-rules.pro` with
     `-dontwarn com.google.mlkit.vision.text.chinese.**`, the same for
     devanagari, japanese and korean, then rebuild.
4. **Permissions audit.** Read the merged manifest:
   `build/app/intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml`.
   Each of these needs a Play declaration or a removal:
   - `AD_ID` / `ACCESS_ADSERVICES_*`: come from an ads SDK. With no ads, remove
     the SDK, its manifest meta-data (`com.google.android.gms.ads.APPLICATION_ID`)
     and the iOS `GADApplicationIdentifier`, so you can declare "no ads".
   - `FOREGROUND_SERVICE_<TYPE>`, for example `MEDIA_PROJECTION`: needs a video
     and a declaration. Remove it with `tools:node="remove"` if the feature is
     not essential.
   - Location, Bluetooth, activity recognition: each needs
     `<uses-feature … android:required="false">`, plus Data safety and possibly
     the Health declaration.
   - `READ_MEDIA_IMAGES` / `READ_EXTERNAL_STORAGE`: use the system photo picker
     instead. Broad photo access needs a declaration.
5. **iOS files**, prepared on Windows and finished on the Mac:
   - `Info.plist`: a purpose string for every permission used, and
     `ITSAppUsesNonExemptEncryption = false`.
   - `ios/Runner/PrivacyInfo.xcprivacy` with UserDefaults CA92.1 and file
     timestamp C617.1, plus your own reasons.
   - `TARGETED_DEVICE_FAMILY = "1,2"` and all iPad orientations.
   - An app icon 1024×1024 without alpha.
6. **Store texts.** Write by hand in `android/fastlane/metadata/android/{vi,en-US}`:
   - `title.txt`: at most 30 characters, no price or emoji.
   - `short_description.txt`: at most 80 characters, keep the words people
     search for.
   - `full_description.txt`.
   - `images/icon.png` (512×512) and `images/featureGraphic.png` (1024×500).
   - `images/phoneScreenshots/1..6.png`: 1080×1920 plain app screens with the
     app's own sample data, no captions or frames.

   Same texts in `ios/fastlane/metadata/{vi,en-US}/` (name ≤ 30, subtitle ≤ 30,
   keywords ≤ 100, description, promotional text).
   Translate the other 21 languages only if the app is localized. The Handy
   tooling for that is `tooling/l10n_store.py` and `tooling/l10n_appstore.py` in
   Handy-Suite.

7. **Smoke-test the release build on an emulator.** R8 and obfuscation can break
   things that debug hides.
   - Build: `flutter build apk --release … --target-platform android-x64`.
   - Install: `adb -s emulator-5554 install -r …`.
   - Launch, watch `adb logcat` for `FATAL` or `E/flutter`, take a screenshot.
   - Tap only by uiautomator bounds, never blind coordinates.

---

## 2. Supabase **(new for Supabase)**

A backend with accounts changes several store answers. Settle these before the
consoles.

1. **Project settings** (supabase.com › project):
   - Region close to the users. Note the project URL `https://<ref>.supabase.co`.
   - The app ships only the **anon/publishable key**. The `service_role` key
     never goes into the app or the repo. It is used only in Edge Functions or
     CI secrets.
   - **Row Level Security ON for every table**, with policies like
     `auth.uid() = user_id`. Test with a second user that they cannot read the
     first user's rows.
   - Storage buckets: private, with RLS policies on `storage.objects`.
   - Free-plan projects pause after a week without traffic. For a store
     release, move to a paid plan or confirm the owner accepts the risk.
2. **Auth › URL Configuration:**
   - Site URL `https://winka.top/en/apps/<app>/`.
   - Redirect URLs: the app's deep link (for example `<pkg>://login-callback/`)
     and the web URLs.
   - Register the same scheme in `AndroidManifest.xml` (intent-filter) and
     `Info.plist` (`CFBundleURLTypes`).
3. **Auth › Providers:**
   - **Email:** confirm-email on, and a custom SMTP sender under the studio
     email if the volume needs it. Edit the email templates (sender name
     `<App>`).
   - **Google:** needs the Google Cloud OAuth clients from §4.
     - In Supabase: Client ID = the **Web** client id, Secret = its secret.
     - Add the Android and iOS client ids to "Authorized Client IDs" (or the
       equivalent field) for native sign-in.
     - The app uses `google_sign_in` with `serverClientId` = Web client id, then
       `supabase.auth.signInWithIdToken`.
     - Check the current Supabase Flutter docs for the exact field names before
       relying on these.
   - **Apple:** required on iOS if Google (or any third-party) sign-in creates
     the main account (App Store Guideline 4.8). The Apple Developer portal
     needs a Services ID and a key. The Mac agent does the portal part.
4. **Account deletion is mandatory** when the app has accounts:
   - Google Play: in-app path, plus a web URL where people can request deletion
     without the app.
   - Apple: Guideline 5.1.1(v), in-app.

   Build it this way:
   - An in-app "Delete account" in Settings that asks first.
   - It calls an Edge Function that uses the service role:
     `auth.admin.deleteUser(uid)` after deleting the user's rows and files.
   - A web page `https://winka.top/<lang>/apps/<app>/data-deletion/` saying how
     to delete in the app and offering the email `apps.winka.studio@gmail.com`
     as the fallback.

5. **Privacy policy text must say:**
   - what is stored on Supabase (email, user id, the user's content);
   - where (Supabase, region);
   - why (account, sync);
   - how long it is kept;
   - how to delete it;
   - that Supabase is a processor acting for Winka Studio.

   Name the app and Winka Studio in it.

6. **Review access:**
   - If the app cannot be used without signing in, create a **demo account**
     (email + password).
   - Give it to Play (App access) and Apple (App Review Information).
   - Never put it in the repo; keep it in `~/.secrets/<app>-review-account.txt`.

---

## 3. Website: privacy, terms, deletion pages (winka-studio)

Play rejects an app whose privacy URL is not live.

1. In `C:\Users\Winka\Projects\winka-studio`, work on a branch:
   `git checkout -b <app>-pages` from an up-to-date `main`.
2. Add the app the way Handy Photo was added (commit `acc6988`):
   - `src/content/products.ts`: name, slug `<app>`, store links when known.
   - `src/content/legal-only.json`: `privacy` and `terms` markdown, en and vi.
     Add a `data-deletion` page for a Supabase app.
   - `src/content/media-manifest.json` and `public/products/<app>/`: icon and
     feature images (WebP).
   - Run the repo's checks: `scripts/validate-public-products.ts` and
     `scripts/public-products-qa.mjs`.
3. Push the branch and ask the owner: "Merge `<app>-pages` into main (publishes
   winka.top)?". Only after they say yes: merge, push `main`, and wait for
   Cloudflare (1–3 minutes).
4. Check each URL answers 200:
   `curl -s -o /dev/null -w '%{http_code}' https://winka.top/en/apps/<app>/privacy/`.
   Do the same for `/terms/`, `/data-deletion/` and the `vi` versions.
   URL pattern: `https://winka.top/<en|vi>/apps/<app>/<privacy|terms|data-deletion>/`.
5. If Play keeps showing "URL 404" after the page is live (it caches), give it
   `…/privacy/?from=play`.

---

## 4. Google Cloud (OAuth for Google sign-in / Drive)

Needed for Google sign-in (Supabase) and for Drive `appdata` sync. Labels are
English in Cloud Console.

1. Create a project `handy-<app>-winka`, or `<app>-winka` for a non-Handy app.
2. **Google Auth Platform** (OAuth consent):
   - User type External. App name `<App>`, support email
     `apps.winka.studio@gmail.com`.
   - App domain: home `https://winka.top`, privacy
     `https://winka.top/en/apps/<app>/privacy/`, terms
     `https://winka.top/en/apps/<app>/terms/`.
   - Authorized domains: `winka.top`, plus `supabase.co` for Supabase.
   - Developer contact: `apps.winka.studio@gmail.com`.
   - Scopes: only what is used (`openid`, `email`, `profile`; add
     `drive.appdata` only for Drive sync).
   - Publishing status: **In production**. Basic scopes need no verification;
     a logo may trigger brand verification.
3. **Clients** (Credentials › Create OAuth client):
   - **Web application** (for Supabase): authorized redirect URI
     `https://<ref>.supabase.co/auth/v1/callback`. Put the client id and secret
     in Supabase (§2), never in the repo.
   - **Android**, one client per certificate, all with package `<pkg>`:
     - **Play app-signing key SHA-1** (Play Console › Kiểm thử và phát hành ›
       Tính toàn vẹn của ứng dụng › Ký ứng dụng Play › Chứng chỉ khoá ký ứng
       dụng). Missing this one is the classic "sign-in works from Android Studio
       but not from Play" bug;
     - the **upload key** SHA-1;
     - the **debug key** SHA-1 (`keytool -list -v -keystore ~/.android/debug.keystore -storepass android`).
   - **iOS**: bundle id `<pkg>`. Put `GIDClientID` and the reversed client id
     URL scheme in `Info.plist`.
4. Enable the APIs used (Drive API only for Drive sync).
5. On day one after the first Play upload, check sign-in works from the
   **Play-installed** build (internal or closed track), not only from a local
   build.

---

## 5. Google Play Console, step by step

URL base: `https://play.google.com/console/u/0/developers/5080364487976666246/`.

### 5.1 Create the app

Go to "Tất cả ứng dụng" › "Tạo ứng dụng", or straight to `…/create-new-app`.

- Tên ứng dụng: `<App>`. App package name: `<pkg>`.
- "Ứng dụng hay trò chơi": **Ứng dụng**. "Miễn phí hay có tính phí":
  **Miễn phí** (Pro is an in-app product).
- Tick "Xác nhận rằng ứng dụng tuân thủ Chính sách chương trình dành cho nhà
  phát triển" and "Tuân thủ luật xuất khẩu của Hoa Kỳ" (owner-authorised).
- Leave "Tự động bảo vệ" on.
- Click "Tạo ứng dụng". The URL becomes `…/app/<appId>/app-dashboard`. Note
  `<appId>` in your state file.

### 5.2 API tool

- Copy `C:\Users\Winka\Projects\Handy-Suite\apps\handy_docs\tool\play.py` into
  `<repo>/tool/play.py`.
- Change `DEFAULT_PACKAGE = '<pkg>'`.
- Commands:
  - `python -X utf8 tool/play.py check`: tracks, version codes, one-time
    products.
  - `… upload <aab> alpha --name "1.0.0 (1)" --notes notes.json`: notes is
    `[{"language":"vi","text":…},{"language":"en-US","text":…}]`.
  - `… listing --images --email apps.winka.studio@gmail.com --website https://winka.top/`:
    all fastlane locales, icon and feature graphic.
  - `… complete alpha <code>`: roll out once the app is reviewable.
- Never run `check` while another script holds an edit: it deletes that edit.
- A Python helper must not sit in a folder with files named like stdlib modules
  (`copy.py`, `json.py`). Run helpers from their own folder with `python -I`.

### 5.3 First upload

- Run `tool/play.py upload … alpha`. On a new app it stays a **draft** release
  until the App content is done and you send it for review.
- Upload screenshots with `tooling/store_shots.py play <app>` if the app is wired
  into Handy-Suite's shot tool. Otherwise use `tool/play.py listing --images`
  after putting PNGs in fastlane `phoneScreenshots/`.

### 5.4 Pro product (one-time)

Create it through the monetization API by copying a sibling product. This script
worked for Photo; run it from its own folder:

```python
import importlib.util
s=importlib.util.spec_from_file_location('play','<repo>/tool/play.py'); play=importlib.util.module_from_spec(s); s.loader.exec_module(play)
m=play.service().monetization().onetimeproducts()
src=m.get(packageName='com.apps.winka.handydocs', productId='handy_docs_pro').execute()
body={k:v for k,v in src.items() if k in ('listings','purchaseOptions','taxAndComplianceSettings','offerTags')}
body.update(packageName='<pkg>', productId='<app>_pro')
for l in body['listings']: l['title']='<App> Pro'; l['description']='Unlock every <App> Pro feature, one time.' if not l['languageCode'].startswith('vi') else 'Mở khoá mọi tính năng Pro của <App>, mua một lần.'
for o in body['purchaseOptions']: o.pop('state',None)
r=m.patch(packageName='<pkg>', productId='<app>_pro', allowMissing=True, updateMask='listings,purchaseOptions,taxAndComplianceSettings', regionsVersion_version=src.get('regionsVersion',{}).get('version','2026/01'), body=body).execute()
for o in r['purchaseOptions']:
    m.purchaseOptions().batchUpdateStates(packageName='<pkg>', productId='<app>_pro', body={'requests':[{'activatePurchaseOptionRequest':{'packageName':'<pkg>','productId':'<app>_pro','purchaseOptionId':o['purchaseOptionId']}}]}).execute()
```

Then `play.py check` must show `option lifetime: ACTIVE`. Use the same product id
in the app's store config.

### 5.5 App content

Path: Chính sách và chương trình › Nội dung ứng dụng, or
`…/app/<appId>/app-content/overview`. Each item has a "Bắt đầu khai báo" button.
The "no account" column is what Handy Photo answered; the Supabase column is
what changes when the app has accounts.

| Item (URL slug)                                            | No account (Handy Photo)                                                                                                      | App with Supabase accounts                                                                                                                                                                                                                                                                                                               |
| ---------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Chính sách quyền riêng tư (`privacy-policy`)               | `https://winka.top/en/apps/<app>/privacy/?from=play` › Lưu                                                                    | same                                                                                                                                                                                                                                                                                                                                     |
| Thông tin đăng nhập (`testing-credentials`)                | "Không" (nothing restricted)                                                                                                  | **"Có"**: add the demo account (§2.6), with instructions to sign in with email and password                                                                                                                                                                                                                                              |
| Quảng cáo (`ads-declaration`)                              | "Không, ứng dụng của tôi không chứa quảng cáo". True only after the ads SDK is gone, otherwise the safety check blocks it     | same                                                                                                                                                                                                                                                                                                                                     |
| Mã nhận dạng cho quảng cáo (`ad-id-declaration`)           | "Không"                                                                                                                       | same, unless an SDK adds `AD_ID`                                                                                                                                                                                                                                                                                                         |
| Ứng dụng của chính phủ (`government-apps`)                 | "Không"                                                                                                                       | same                                                                                                                                                                                                                                                                                                                                     |
| Tính năng tài chính (`finance`)                            | tick "Ứng dụng của tôi không cung cấp tính năng tài chính nào" › Tiếp theo › Lưu                                              | same unless it handles money                                                                                                                                                                                                                                                                                                             |
| Ứng dụng sức khoẻ (`health`)                               | tick "Ứng dụng của tôi không có tính năng liên quan đến sức khoẻ" › Tiếp theo › Lưu                                           | same unless health                                                                                                                                                                                                                                                                                                                       |
| Nội dung và đối tượng mục tiêu (`target-audience-content`) | tick only "18 tuổi trở lên" › Tiếp theo › Lưu                                                                                 | same (avoid under-13 or the Families rules apply)                                                                                                                                                                                                                                                                                        |
| Tư cách người bán (`trader-status`)                        | "Có, tư cách người bán của tôi áp dụng cho ứng dụng này"; Điều khoản dịch vụ = `https://winka.top/en/apps/<app>/terms/` › Lưu | same                                                                                                                                                                                                                                                                                                                                     |
| Mức phân loại nội dung (`content-rating-overview`)         | Email `apps.winka.studio@gmail.com`; category "Mọi loại ứng dụng khác"; tick IARC terms; see the answers below                | user-to-user interaction: "Có" only if users can see each other's content                                                                                                                                                                                                                                                                |
| An toàn dữ liệu (`data-privacy-security`)                  | "Ứng dụng của bạn có thu thập hoặc chia sẻ loại dữ liệu người dùng cần thiết nào không?" = **Không**                          | **Có**. Collected, not shared (Supabase is a service provider): Thông tin cá nhân › Địa chỉ email; Mã nhận dạng › Mã nhận dạng người dùng; plus the user's content type (ảnh, tệp, tin nhắn…). Purpose: Chức năng ứng dụng, Quản lý tài khoản. Encrypted in transit: Có. Users can request deletion: Có, with the deletion URL from §2.4 |

Content rating answers (IARC):

- rated content in the package: Không;
- users interact or exchange content: Không;
- promotes content not in the download: Không;
- sells age-restricted goods: Không;
- shares precise location with others: Không;
- **digital purchases: Có** (if Pro), then loot boxes: Không;
- cash or crypto rewards: Không;
- web browser or search engine: Không;
- mainly education or news: Không.

Click "Lưu", then "Tiếp theo", then "Lưu" on the summary page. The result page
shows "Có thể mua hàng kỹ thuật số".

Data safety quirk: on the last step "Lưu" may stay disabled. Click "Lưu dưới
dạng bản nháp", reopen the form, walk "Tiếp theo" to step 5/5, and "Lưu" is
enabled. The overview must end with "Đã xử lý" and nothing under "Cần chú ý".

### 5.6 Store settings and listing check

- Cài đặt cửa hàng: category (for example Công cụ, Năng suất, Nhiếp ảnh),
  contact email, website `https://winka.top/`.
- Trang thông tin trên cửa hàng Play: every language has a title, short and
  full description, icon, feature graphic and at least 2 phone screenshots.

### 5.7 Closed test and review

- Kiểm thử và phát hành › Thử nghiệm › Thử nghiệm khép kín (alpha):
  - Quốc gia/khu vực: add all.
  - Người kiểm thử: Google Groups `testers-community@googlegroups.com` and
    `winka-tester@googlegroups.com`. Type them; do not set the value with JS.
  - Copy the opt-in link into the state file.
- Promote the draft release to the closed track (`play.py complete alpha <code>`),
  then open "Tổng quan về việc xuất bản" › "Gửi thay đổi để xem xét".
  - Changing a declaration while a release is in review restarts the review.
- New personal accounts need **12 opted-in testers for 14 days** before
  production. Start the clock as early as possible. The owner uses the tester
  swap apps (Testers Community, SwapTest). After 14 days:
  - Bảng điều khiển › "Đăng ký phát hành công khai": answer truthfully about
    what the test changed.
  - When approved: Phát hành công khai › Quốc gia/khu vực › Thêm quốc gia/khu
    vực, select all, Lưu. Without countries the API says "Release in track
    targeting no countries".
  - Release to production at 100%.
- License testers can buy Pro with test cards. Set this once at account level
  (see the table in §0).

---

## 6. App Store (Mac agent)

Windows prepares; the Mac builds and submits.

1. Write `<repo>/ios/MAC_AGENT_SUBMIT.md`. Model:
   `C:\Users\Winka\Projects\Handy-Suite\apps\handy_habit\ios\MAC_AGENT_SUBMIT.md`.
   - Sections: "Already done on Windows (date)", "Still for the Mac / owner",
     "Your steps on the Mac", "Notes for Review", "If rejected".
   - List bundle ids, the App Group (if widgets), entitlements (Sign in with
     Apple for a Supabase app with Google sign-in), purpose strings,
     `PrivacyInfo.xcprivacy`, and the Pro product id.
2. App Store Connect content:
   - **App record:** name `<App>`, primary language Vietnamese, add English
     (U.S.); SKU = `<pkg>`; bundle id `<pkg>`.
   - **URLs:** Support `https://winka.top/en/support/`; Marketing
     `https://winka.top/en/apps/<app>/`; Privacy
     `https://winka.top/en/apps/<app>/privacy/` (and the `vi` ones).
   - **App Privacy (nutrition labels):**
     - no account: "Data Not Collected";
     - **Supabase:** Contact Info › Email Address (Linked to the user, App
       Functionality, not Tracking); Identifiers › User ID (Linked, App
       Functionality); User Content › the kinds stored (Linked, App
       Functionality); Tracking: No;
     - third-party SDKs that send data count as well.
   - **Age rating:** answer the questionnaire truthfully. Handy apps land at
     4+, or 9+ for health topics.
   - **Pricing:** Free, all countries. "iPhone and iPad Apps on Apple Silicon
     Macs": available.
   - **In-App Purchase** `<app>_pro`, Non-Consumable, USD 9.99: display name
     and description in vi and en-US, a review screenshot of the Pro screen,
     review notes. It goes to review with the version.
   - **App Review Information:**
     - demo account (Supabase app);
     - contact: same name and phone as in Handy Habit's brief;
     - notes: what to try, where Pro is, that sign-in is optional or required.
   - **Screenshots:** iPhone 6.9" 1320×2868 (6.3" 1206×2622 accepted) and iPad
     13" 2064×2752. Handy-Suite renders them with
     `tooling/store_shots.py render <app> --ios` / `--ipad`.
   - **EU DSA trader status:** already declared at account level. Nothing per
     app.
3. Apple rules that bite a Supabase app:
   - **4.8:** offer Sign in with Apple if Google sign-in creates the main
     account.
   - **5.1.1(v):** in-app account deletion.
   - **3.1.1:** Pro only through IAP, with a Restore button.
4. Files go to the Mac by USB (not OneDrive). Put them in the repo, or list
   paths in the brief.

---

## 7. Optional: Microsoft Store

- Windows build: `flutter build windows`, then `dart run msix:create`.
  - The output goes to `artifacts/msstore-<date>`.
  - `msix_config` in `pubspec.yaml` holds identity and publisher from Partner
    Center.
- The owner uploads in Partner Center; the agent fills the listing and the age
  rating (IARC) there.
- A Pro add-on is created as a Durable add-on. After the app is live, put the
  add-on's 12-character Store id into the app config, then rebuild.

---

## 8. Order of work and what to hand back

1. Repo prep: §1, then §2 for a Supabase app.
2. Website branch: §3, then ask the owner to merge.
3. Google Cloud OAuth: §4. The Play signing SHA-1 is added after the first
   upload.
4. Play: create app, upload AAB, listing, Pro, App content, tester groups, then
   send for review (§5).
5. Add the Play app-signing SHA-1 to Google Cloud and test sign-in on the
   Play-installed build.
6. Mac brief and App Store Connect texts (§6).
7. Report to the owner in Vietnamese, short:
   - what is done;
   - what waits for them, with exact Vietnamese menu paths: passwords, the
     website merge approval, any blocked tick, the tester clock;
   - links: the closed-test opt-in link, the privacy URLs, the Play app id.

Every step above has a check. Do not report a step as done without it:

- HTTP 200 for the URLs;
- `play.py check` for tracks and products;
- "Đã lưu thay đổi" after each form;
- "Đã xử lý" on App content;
- a screenshot from the Play-installed build for sign-in.
