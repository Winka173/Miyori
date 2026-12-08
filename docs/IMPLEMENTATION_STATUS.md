# Tiến độ triển khai Miyori

Cập nhật ngày **08/12/2026**. Mốc mã nguồn được kiểm chứng là commit `89fbc75`. Android đã có bản cài đặt cho **QA nội bộ**. Toàn bộ yêu cầu trong prompt gốc, V2 và V3 vẫn còn các mục mở. iOS được nghiệm thu sau khi hoàn thiện Android.

## Tính năng

| Hạng mục | Đã triển khai và kiểm chứng | Còn mở |
| --- | --- | --- |
| Hồ sơ, đăng nhập và ghép đôi | Chế độ khách, OTP qua email, TOTP, quản lý phiên, lời mời có thời hạn và thu hồi quyền khi hủy ghép đôi. Đã chạy kiểm thử hai tài khoản trên Supabase cục bộ. | Nghiệm thu Google và Apple OAuth, SMTP, App Links và khôi phục tài khoản trên staging. |
| Love Counter, Lịch, Bucket List và cột mốc | Lưu cục bộ, liên kết giữa các mục và đồng bộ các bản ghi văn bản được chọn. Hàng đợi lưu qua lần khởi động lại và có xử lý xung đột phiên bản. | Đồng bộ ảnh đính kèm, phản hồi và kiểm thử nhắc lịch trên thiết bị thật. |
| Remote Photobooth và Kỷ niệm | Android đã chụp, sửa, duyệt bản in bằng hai tài khoản và mở lại bản in từ Kỷ niệm. Kho ảnh chung kiểm tra quyền truy cập. | Nghiệm thu camera trên hai thiết bị thật, FCM và đồng bộ bản ghi Kỷ niệm có ảnh qua cloud. |
| Daily Check-in, Daily Questions, Love Ping và Distance | Chia sẻ tâm trạng theo lựa chọn, mở câu trả lời sau khi cả hai gửi, gửi và hẹn giờ ping, chia sẻ trạng thái theo đồng thuận và vị trí gần đúng có hạn. Đã kiểm thử luồng đồng bộ cục bộ. | Mở rộng bộ câu hỏi và nghiệm thu thông báo, chế độ nền cùng quyền thiết bị. |
| Wishlist, Notes, Playlist, Expenses, Our Firsts và Love Coupons | Có luồng lưu cục bộ và chia sẻ bản ghi đủ điều kiện. Android đã mở lại playlist đúng thứ tự, xuất CSV theo loại tiền và mở ảnh gốc từ Our Firsts. Hai tài khoản đã kiểm thử luồng yêu cầu và xác nhận dùng phiếu. | Đồng bộ ảnh và liên kết nguồn của Our Firsts, kiểm thử trên thiết bị thật và nghiệm thu thông báo. |
| Journal, Love Doodle, Letters và Time Capsules | Có lưu cục bộ mã hóa, bản nháp và trao đổi tệp cho nội dung đủ điều kiện. Doodle lưu nét vẽ có thể chỉnh sửa. | Voice Diary, Photo Scrapbook nhiều lớp, đồng bộ mã hóa đầu cuối, khôi phục khóa và mở nội dung đúng lịch khi ứng dụng đã đóng. |
| Galaxy, Relationship Tree và avatar | Có trải nghiệm cục bộ và liên kết đến các bản ghi liên quan. | Đồng bộ avatar, khử trùng lặp nguồn và đối chiếu tiến độ giữa hai thiết bị. |
| Các tính năng V2 còn mở | Date Planner và Date Jar đã có danh mục, mục yêu thích, bộ lọc và đường dẫn sang Lịch hoặc Bucket List. | Love Languages, Partner Profile, Voice of Love, Love Wrapped, Challenges, Guided Journeys, Virtual Gifts, Passport, Fortune Cookie, Wallpapers và Relationship Books còn yêu cầu chưa hoàn tất. |
| Giao diện và Widget Studio | Sweetheart Pop, tám bảng màu sáng/tối, nội dung tiếng Việt và tiếng Anh, cùng 15 loại widget Android. Đã ghim và mở Phiếu yêu thương từ launcher. | Mục tiêu 50 mẫu widget, lưu cấu hình riêng, TalkBack và rà soát toàn bộ giao diện trên thiết bị thật. |
| Sao lưu, xuất dữ liệu và xóa tài khoản | Sao lưu cục bộ bằng tệp mã hóa, xuất dữ liệu cloud dưới dạng ZIP mã hóa và xóa tài khoản trong Android hoặc qua trang web tiếng Việt, tiếng Anh. Đã kiểm tra thu hồi phiên, xóa ảnh và tra cứu biên nhận trên môi trường cục bộ. | Kiểm thử Google Drive qua trình chọn tệp, diễn tập khôi phục dữ liệu và ảnh trên staging, công bố URL xóa tài khoản. |
| Thanh toán | Có mã tích hợp mua và khôi phục Plus Lifetime qua cửa hàng. | Cấu hình sản phẩm Monthly, xác minh giao dịch phía server, gia hạn và hoàn tiền, quyền lợi đối tác, kiểm thử Play sandbox. |

## Kết quả kiểm thử và build

- `flutter analyze --no-pub` không báo lỗi. **64 bài kiểm thử Flutter** đã qua ở mốc mã nguồn trên.
- Đã kiểm tra **20 migration Supabase** bằng bộ kiểm thử SQL và chạy các luồng tích hợp trên stack cục bộ. Kiểm thử Android gồm Photobooth, xuất CSV, Our Firsts, Phiếu yêu thương, widget và xóa tài khoản.
- APK QA đã xác minh chữ ký QA. AAB vẫn chưa ký phân phối. Cả hai có mã ARMv7, ARM64 và x86-64. Tệp build và mã SHA-256 được ghi trong [kết quả V3](v3-status.md#reproducible-checks).

## Điều kiện phát hành

1. Hoàn thiện chức năng còn mở, ưu tiên mã hóa đầu cuối cho nội dung riêng tư và xác minh giao dịch Play.
2. Cấu hình Supabase staging, SMTP, OAuth, Firebase Cloud Messaging và Android App Links. Công bố trang quyền riêng tư và URL xóa tài khoản.
3. Nghiệm thu trên hai thiết bị Android thật, xác minh mua và khôi phục trong Play sandbox, diễn tập sao lưu và khôi phục, rồi ký bản phân phối.
4. Nghiệm thu và phát hành iOS sau khi Android hoàn tất.

## Tài liệu đối chiếu

[Master Prompt gốc](../master_prompt.md) · [Complete Feature Spec](MOMIRI_COMPLETE_FEATURE_SPEC.md) · [Platform Features Spec](MOMIRI_PLATFORM_FEATURES_SPEC.md) · [Master Prompt V2](MOMIRI_V2_FEATURE_EXPANSION_UI_UX_MASTER_PROMPT.md) · [Master Prompt V3](MOMIRI_V3_SUPABASE_BACKEND_MASTER_PROMPT.md)

[Ma trận prompt gốc](features.md) · [Ma trận V2](v2-status.md) · [Ma trận V3](v3-status.md) · [Hướng dẫn phát hành](release.md)
