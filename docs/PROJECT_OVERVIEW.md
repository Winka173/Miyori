# Miyori: tổng quan dự án (để review)

Cập nhật: 2026-12-12. Nhánh làm việc: `keobong-wave2`.

Trạng thái chi tiết hơn nằm ở [RELEASE_STATE.md](RELEASE_STATE.md), [CODEX_TASKS.md](CODEX_TASKS.md), [v3-status.md](v3-status.md) và [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

## 1. Sản phẩm

Miyori ("Our little world") là app dành cho cặp đôi.

- **Local-first.** Không cần tài khoản vẫn dùng được toàn bộ app ở chế độ khách: dữ liệu lưu trên máy và được mã hóa.
- **Cloud tùy chọn.** Khi đăng nhập có thêm tài khoản, ghép đôi và một số tính năng chia sẻ. Người dùng tự chọn nội dung nào được đẩy lên cloud.
- **Nền tảng.** Đợt phát hành đầu chỉ có Android. Bản iOS build được nhưng chưa nghiệm thu trên thiết bị.
- **Thu phí.** Gói Miyori Plus cho cả cặp, có 4 sản phẩm: tháng, 6 tháng, năm và trọn đời.

## 2. Công nghệ sử dụng

### App (Flutter)

| Mảng | Công nghệ |
|---|---|
| Framework | Flutter 3.50.2 (Dart đi kèm). Android minSdk 24, iOS 15 |
| Build Android | JDK 21, Android SDK 37, NDK 28.2. AAB ký bằng upload key và được obfuscate |
| UI | `material_ui`, hệ thiết kế riêng **Kẹo bông** (`lib/ui/keobong.dart`, `motion.dart`). Font Baloo 2, Nunito, Mali. Chibi vẽ tay dạng sprite webp, có tint mask |
| State | Một `ChangeNotifier` (`World`). Mọi dữ liệu là `Entry` generic gồm `kind` và JSON `data` |
| Lưu trữ cục bộ | `sqflite` (SQLite), payload mã hóa AES-GCM (`cryptography`), khóa giữ trong `flutter_secure_storage` |
| Sao lưu/chuyển máy | Gói `.miyori` mã hóa (PBKDF2 + AES-256-GCM chia chunk), `archive`. Gộp dữ liệu theo operation ID, xung đột do người dùng tự chọn |
| Cloud client | `supabase_flutter` 2.18.3 (Auth, RPC, Realtime, Storage) |
| Đăng nhập | Google OAuth qua Supabase Auth. Bản 1.0 chỉ có Google |
| Push | `firebase_core` + `firebase_messaging` (FCM), `flutter_local_notifications` |
| Thanh toán | `in_app_purchase` + `in_app_purchase_android` (Google Play Billing) |
| Media | `camera`, `image_picker`, `image`, `video_player`, `record`, `audioplayers`, `file_picker` |
| Khác | `geolocator` (khoảng cách), `timezone`/`flutter_timezone`, `local_auth` (khóa app), `app_links` (deep link `miyori://`), `quick_actions`, `share_plus`, `qr_flutter`, `pdf`, `flutter_svg`, `url_launcher`, `intl`, `uuid` |
| i18n | Tiếng Anh + tiếng Việt, không dùng ARB. Chuỗi tiếng Việt nằm trong map `vi_labels.dart` |
| Native | Android: widget, share intent, launcher. iOS: WidgetKit, Share Extension |
| Test | `flutter_test`, `sqflite_common_ffi`, `flutter_lints` (khoảng 273 test) |

### Backend (Supabase)

| Mảng | Công nghệ |
|---|---|
| Hosting | Supabase, gói **Free**, vùng Singapore, PostgreSQL 17 |
| Dữ liệu | Schema riêng `miyori_cloud`, bật RLS. Client chỉ gọi các RPC được cấp quyền hẹp, không đụng trực tiếp vào bảng. 42 migration đánh số tuần tự |
| Edge Functions (Deno) | `delete-miyori-account`, `dispatch-miyori-push`, `miyori-media`, `miyori-photos`, `miyori-sealed-cleanup`, `miyori-store-notifications` (RTDN), `verify-miyori-purchase` |
| Lịch chạy | `pg_cron` (12 job), Vault giữ URL và secret của cron |
| Realtime | Chỉ gửi gợi ý không chứa nội dung. Client nhận gợi ý rồi tự kéo dữ liệu qua RPC |
| Storage | Ảnh và media chia sẻ, có bucket riêng cho file sealed |
| Chống pause (gói Free) | GitHub Actions `supabase-keepalive.yml` gọi một RPC ẩn danh mỗi 2 ngày |

### Dịch vụ Google

- Google Cloud project `miyori`: OAuth consent screen ở trạng thái In production.
- Firebase (FCM): đã tắt Analytics.
- Pub/Sub topic `play-rtdn`, có push subscription dùng OIDC trỏ về Edge Function.
- Service account:
  - `miyori-play-billing` để xác minh giao dịch mua;
  - `miyori-fcm-sender` để gửi push;
  - `miyori-rtdn-push` để ký OIDC.
- Google Play Console: app `com.apps.winka.miyori`, 4 sản phẩm, đã điền đủ App content, track closed testing.

### Web

- Trang `winka.top` (repo `winka-studio`): merge vào `main` là tự deploy.
- Đã có các trang pháp lý (privacy, terms, data-deletion) bằng EN/VI.
- Trang xóa tài khoản trên web: `winka.top/apps/miyori/delete-account/`, xác thực bằng Google (PKCE).

### Công cụ phát triển

- Supabase CLI, chạy qua `npx supabase@latest`.
- Deno 2.9.9: chạy `deno check` cho Edge Functions.
- Node: chạy test SQL trên PGlite và unit test billing.
- Codex CLI: làm task phụ trong git worktree. Claude review, commit, merge rồi deploy.
- gstack browse / Playwright: thao tác Play Console và kiểm tra web.

## 3. Đã làm xong

### Sản phẩm và UI

- Hệ thiết kế Kẹo bông áp dụng cho toàn app, kèm motion, chibi và wardrobe.
- Đã làm xong các tính năng V2/V3. Một số tiêu biểu:
  - kỷ niệm, thư hẹn giờ, time capsule;
  - quà ảo, Love Ping, Presence, khoảng cách;
  - bộ đếm chung, câu hỏi, Photobooth, bầu trời sao chung.
- Paywall thiết kế lại theo hướng gói cho cặp đôi. Có hero và skeleton cho trạng thái loading.

### Phát hành

- Đổi package id thành `com.apps.winka.miyori`, tạo upload key và ký AAB.
- Đã có store listing (EN/VI): mô tả, icon, feature graphic và ảnh chụp màn hình.
- AAB 1.0.0 (2) đã upload lên closed testing và gửi duyệt.
- Đã điền xong App content: privacy, quảng cáo, IARC, trader, data safety.

### Backend và hạ tầng

- Đã tạo Supabase project, chạy migration 0001–0049 (trừ 0042) và deploy 7 Edge Function.
- Google OAuth, FCM và RTDN đều đã chạy. RTDN đã test từ đầu đến cuối.
- Đã đặt secret cho billing (seal key, environments, danh sách sản phẩm được phép, service account).
- Trang xóa tài khoản trên web dùng xác thực Google.
- Keep-alive GitHub Actions để gói Free không bị pause.

### Hardening (Codex làm, Claude review)

| Task | Nội dung | Migration |
|---|---|---|
| C1 | Dọn file sealed mồ côi (function và cron mỗi 15 phút) | 0040 |
| C2 | Kiểm tra lại thời điểm mở nội dung hẹn giờ | 0041 |
| C3 | `deno check` cho cả 7 function đều qua | — |
| C6 | Test cho luồng xóa tài khoản | — |
| C9 | Bầu trời sao chung: chỉ nhận nguồn hợp lệ, quota theo từng thành viên, ID chuẩn hóa | 0048 |
| C10 | Hardening admin (grant gắn với TOTP) | 0043 |
| C12 | Hardening push (TTL 10 phút, riêng loại security là 24 giờ) | 0045 |
| C13 | Xử lý thay thế gói đăng ký Play | 0044 |
| C14 | **Tắt E2EE sync cho bản 1.0**, chặn ở cả app lẫn server (cờ `e2ee_sync`) | 0049 |

## 4. Đang làm và sắp làm

### Đang chạy

- **C4:** Hero transition (ảnh trong gallery chuyển sang viewer, avatar chuyển sang profile) và thay spinner bằng skeleton. Codex đang làm nốt.

### Kỹ thuật, cần làm trước khi lên production

1. **C5.** Rà layout: padding cứng; kiểm tra ở màn 360 dp và text scale 1.3.
2. **C8.** Giới hạn kích thước khi upload file sealed. Code nằm ở nhánh `codex/C8`, chưa merge. Phải test Storage thật trước khi deploy. Vì E2EE đang tắt, task này có thể để sau.
3. **Chạy bộ test tích hợp với Supabase thật** (`tool/test_v3_supabase.mjs`). Bộ này chưa từng chạy.
4. **Build 1.0.0 (3).** Bản này bật FCM, tắt E2EE, rồi upload lên Play.
5. **QA trên thiết bị:**
   - đăng nhập Google, ghép đôi;
   - media, push;
   - mua và khôi phục gói;
   - xóa tài khoản trong app và trên web.
6. **Thêm license tester trên Play** để test mua hàng thật mà không bị trừ tiền.
7. **Chụp lại ảnh store** theo UI mới.
8. **Khi launch:** đổi `MIYORI_BILLING_ENVIRONMENTS` thành `production`.
9. **Gia hạn Supabase access token**, hết hạn khoảng ngày 2026-12-18.

### Ngoài phạm vi bản 1.0

- C7/C11: hardening E2EE. Phải xong trước khi bật lại E2EE sync.
- iOS / App Store.
- Đăng nhập admin console bằng email.
- Các task liên quan 12 tester của Google: owner đã bỏ.

## 5. Các điểm cần quyết định

| # | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| 1 | Sao lưu database khi ở gói Free | (a) GitHub Actions dump mã hóa hằng tuần; owner tự thêm secret `SUPABASE_DB_URL` và `BACKUP_PASSPHRASE`. (b) Task Scheduler trên máy này; cần cài PostgreSQL client. (c) Lên gói Pro để có backup hằng ngày | (a): chạy tự động, không phụ thuộc máy bật hay tắt |
| 2 | C8 (giới hạn upload sealed) | Làm ngay, hoặc hoãn tới khi bật lại E2EE | Hoãn, vì E2EE đang tắt nên không ai upload được |
| 3 | E2EE sync | Giữ tắt ở 1.0; bật lại sau khi xong C7/C11 | Giữ tắt |
| 4 | Gói Supabase | Free kèm keep-alive, hoặc Pro ($25/tháng) | Free cho tới khi có người dùng trả phí |
| 5 | iOS | Làm sau Android 1.0, hoặc song song | Làm sau |

## 6. Rủi ro đã biết

- **Gói Free:** không có backup tự động, giới hạn dung lượng DB 500 MB và Storage 1 GB. Project bị pause nếu keep-alive hỏng.
- **Supabase access token** của CLI hết hạn sau 7 ngày. Mỗi lần deploy cần token còn hạn.
- **Bộ test tích hợp live và QA thiết bị chưa chạy.** Đây là hai lỗ hổng xác minh lớn nhất còn lại.
- **Secret** chỉ nằm trong `~/.secrets/` trên máy này. Chưa có bản sao dự phòng ngoài máy.
