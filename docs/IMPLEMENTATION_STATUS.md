# Tiến độ triển khai Miyori

Cập nhật ngày **10/12/2026**. Android đã có bản cài đặt cho **QA nội bộ**. Các yêu cầu chưa hoàn tất của prompt gốc, V2 và V3 được ghi trong cột Còn mở. iOS được nghiệm thu sau khi hoàn thiện Android.

## Tính năng

| Hạng mục | Đã triển khai và kiểm chứng | Còn mở |
| --- | --- | --- |
| Hồ sơ, đăng nhập và ghép đôi | Chế độ khách, OTP qua email, TOTP, quản lý phiên, lời mời có thời hạn và thu hồi quyền khi hủy ghép đôi. Đã chạy kiểm thử hai tài khoản trên Supabase cục bộ. | Nghiệm thu Google và Apple OAuth, SMTP, App Links và khôi phục tài khoản trên staging. |
| Love Counter, Lịch, Bucket List và cột mốc | Lưu cục bộ, liên kết giữa các mục và đồng bộ các bản ghi văn bản được chọn. Hàng đợi lưu qua lần khởi động lại và có xử lý xung đột phiên bản. | Đồng bộ ảnh đính kèm, phản hồi và kiểm thử nhắc lịch trên thiết bị thật. |
| Remote Photobooth và Kỷ niệm | Android đã chụp, sửa, duyệt bản in bằng hai tài khoản và mở lại bản in từ Kỷ niệm. Kho ảnh chung kiểm tra quyền truy cập. | Nghiệm thu camera trên hai thiết bị thật, FCM và đồng bộ bản ghi Kỷ niệm có ảnh qua cloud. |
| Daily Check-in, Daily Questions, Love Ping và Distance | Chia sẻ tâm trạng theo lựa chọn, mở câu trả lời sau khi cả hai gửi, gửi và hẹn giờ ping, chia sẻ trạng thái theo đồng thuận và vị trí gần đúng có hạn. Đã kiểm thử luồng đồng bộ cục bộ. | Nghiệm thu thông báo, chế độ nền cùng quyền thiết bị, và câu trả lời bằng giọng nói. (Bộ câu hỏi đã có 1.071 câu song ngữ theo chủ đề, đổi câu lúc nửa đêm theo giờ máy, có bỏ qua, yêu thích, thư viện và chế độ trả lời chung một máy. Cloud dùng catalog phiên bản 2 qua migration 0023.) |
| Wishlist, Notes, Playlist, Expenses, Our Firsts và Love Coupons | Có luồng lưu cục bộ và chia sẻ bản ghi đủ điều kiện. Android đã mở lại playlist đúng thứ tự, xuất CSV theo loại tiền và mở ảnh gốc từ Our Firsts. Hai tài khoản đã kiểm thử luồng yêu cầu và xác nhận dùng phiếu. | Đồng bộ ảnh và liên kết nguồn của Our Firsts, kiểm thử trên thiết bị thật và nghiệm thu thông báo. |
| Journal, Love Doodle, Letters và Time Capsules | Có lưu cục bộ mã hóa, bản nháp và trao đổi tệp cho nội dung đủ điều kiện. Doodle lưu nét vẽ có thể chỉnh sửa. Thư có trạng thái nháp, đã hẹn, sẵn sàng, đã mở, đã lưu, có thể trả lời một lá thư trước và ghi rõ giờ mở theo đồng hồ và múi giờ của máy. Time capsule chọn người nhận (cả hai, người ấy, bản thân), có trạng thái niêm phong, sẵn sàng, đã mở, lưu trữ, nhận phản hồi sau khi mở và lưu thành Kỷ niệm. Voice Diary: một mục Nhật ký có thể là bản ghi giọng nói (ghi, tạm dừng/tiếp tục, dừng, nghe lại có thanh tua, ghi lại, bỏ bản ghi khi đang ghi hoặc sau khi giữ; tiêu đề, tâm trạng và ghi chú chữ không bắt buộc; tối đa 3 phút như Voice of Love). Mặc định riêng tư, có trong bản sao lưu mã hóa, không gửi đi và không đồng bộ cloud (E2EE tắt ở bản 1.0). Xin quyền micro đúng lúc dùng, có trạng thái bị từ chối và bị chặn hẳn kèm nút mở Cài đặt; có trạng thái trống, đang ghi, tạm dừng, đang lưu và lỗi (micro bận, hết dung lượng, lưu lỗi thì giữ bản ghi để lưu lại). Logic một lần ghi nằm ở `VoiceTake` trong `lib/core/voice.dart`, có kiểm thử đơn vị và kiểm thử giao diện (chữ lớn 1.3 ở 360 dp, giảm chuyển động, nhãn cho trình đọc màn hình, mục nhật ký cũ vẫn mở được). | Nghiệm thu ghi âm Voice Diary trên thiết bị thật, Photo Scrapbook nhiều lớp, đồng bộ mã hóa đầu cuối, khôi phục khóa và mở nội dung đúng lịch khi ứng dụng đã đóng. |
| Galaxy, Relationship Tree và avatar | Có trải nghiệm cục bộ và liên kết đến các bản ghi liên quan. Khoảnh khắc mới chờ duyệt trong khay (hoặc tự thêm nếu chọn), có thể ẩn rồi khôi phục. Sao có màu và kiểu riêng, chòm sao đặt tên và xóa được, các sao luôn giữ khoảng cách tối thiểu. Cây giải thích điều kiện từng giai đoạn. | Đồng bộ avatar, khử trùng lặp nguồn và đối chiếu tiến độ giữa hai thiết bị. |
| Hồ sơ người ấy và cách thể hiện tình cảm | Hồ sơ lưu riêng tư theo mặc định và có câu hỏi gợi mở. Mỗi người chọn từng mục để chia sẻ và có thể thu hồi hồ sơ đã đồng bộ. Dị ứng và ranh giới cá nhân chỉ có thể chia sẻ bằng tệp mã hóa. | Nghiệm thu trên hai thiết bị thật. |
| Hộ chiếu hai ta và Bánh lời nhắn | Hộ chiếu lưu chuyến đi, ảnh và dấu, mở lại Kỷ niệm hoặc Nhật ký gốc và đồng bộ chuyến đi chỉ có văn bản. Bánh lời nhắn có nội dung song ngữ, mục yêu thích lưu cục bộ và chia sẻ qua Android. | Đồng bộ ảnh và nguồn Hộ chiếu, nghiệm thu trên thiết bị thật. |
| Quà yêu thương | Bốn mẫu thiệp ImageGen, lời nhắn tùy chọn, bản nháp riêng tư và xuất ảnh. Có thể gửi thiệp qua tệp mã hóa hoặc không gian chung. Thiệp đã gói giữ nguyên lời nhắn. Người gửi có thể thu hồi bản đồng bộ. | Nghiệm thu gửi và nhận trên hai thiết bị thật. |
| Các tính năng V2 bổ sung | Date Planner có 75 ý tưởng song ngữ, lọc theo danh mục, chi phí và thời lượng; ý tưởng tự tạo và Hũ hẹn hò chung đồng bộ qua cloud (migration 0024). Love Wrapped tổng kết theo tháng hoặc năm và xuất thẻ ảnh. 12 thử thách và 6 hành trình có hướng dẫn. Voice Diary và Voice of Love ghi âm tối đa 3 phút, chỉ lưu trên máy. Nhật ký có bộ lọc, chế độ đọc như sách, xuất ảnh và PDF, cùng Sách tình yêu. Scrapbook ảnh nhiều lớp, Doodle vẽ lên ảnh và thêm chữ, sticker. Hình nền đôi với 5 mẫu. Love Ping có 10 mẫu và lời nhắn tối đa 80 ký tự (migration 0025). Scrapbook cắt ảnh tự do (kéo góc, cạnh hoặc cả khung, có thao tác cho trình đọc màn hình và nút bỏ cắt); khung cắt lưu trong lớp ảnh, ảnh gốc giữ nguyên, trang cũ vẫn mở được. Sách tình yêu cho sắp xếp trang theo từng chương (kéo tay nắm hoặc nút Đưa lên/Đưa xuống, có nút Theo ngày để trở lại mặc định) và chọn bìa trong 6 kiểu màu cùng ảnh bìa lấy từ chính sách; PDF in đúng thứ tự và bìa đã chọn. Cách sắp xếp lưu trong bản ghi riêng tư `relationship_book`, có trong bản sao lưu nhưng không gửi đi; sách cũ vẫn in theo ngày với bìa cổ điển. | Nghiệm thu ghi âm, hình nền và PDF trên thiết bị thật. |
| Giao diện và Widget Studio | Hệ thiết kế Kẹo bông (V2 §10, viết lại tháng 12/2026): thẻ kẹo, nút kẹo, ruy băng, sticker, nền mesh, thanh tab nổi và chibi vẽ tay. Codex vẽ 10 tư thế toàn thân và 12 biểu cảm bán thân cho An và Minh; màu da và màu áo được đổi lúc chạy bằng mask. Các tư thế và ba biểu cảm có idle loop 4 khung vẽ tay cùng 9 khung hành động 12 fps (thở, chớp mắt, vẫy tay, nhảy, tim đập, cười), còn nhịp thở chạy bằng code theo tần số quét màn hình. Lần mở đầu tiên là onboarding 5 bước: màn chào, tên của bạn, tạo chibi với toàn bộ tủ đồ (có nút Ngẫu nhiên), người ấy và ngày bên nhau, rồi chọn cách kết nối (mã mời qua cloud, tệp mã hóa ngoại tuyến, hoặc để sau). Bản nháp được lưu ở mọi bước. Tủ đồ trong mục Avatar đôi có 24 màu áo, 14 họa tiết và 112 phụ kiện (mũ, kính, đồ đeo cổ) bám theo từng khung, cùng 72 bộ đồ chia làm sáu nhóm. Trình chọn mở sẵn nhóm Hằng ngày, gồm 20 bộ casual, trong đó có áo đôi ghép thành một trái tim. Các nhóm còn lại là Đi chơi (đi biển, bốn bộ đồ bơi, lướt sóng, nghỉ dưỡng, leo núi, cắm trại, du lịch, lễ hội âm nhạc…), Ngủ & ở nhà, Dịp đặc biệt, Khắp thế giới (trang phục truyền thống của 14 nước và vùng) và Thể thao & nghề nghiệp. Font Baloo 2, Nunito, Mali. Đã áp dụng cho Trang chủ, Nhật ký, Cùng nhau, Hai ta, các màn chức năng con và các thành phần dùng chung. Bộ chuyển động V2 §10.7 (`lib/ui/motion.dart`): chibi chớp mắt, thở, nghiêng, nhảy; tiêu đề và ruy băng chuyển động; chữ gõ ra dần; số đếm cuộn; tim bay; ăn mừng bằng confetti; màn trập và đếm ngược khi chụp; ảnh Polaroid hiện dần; mở phong bì, quà, time capsule và bánh may mắn; thẻ lật; con dấu; sao hiện ra; cây mọc; icon tab có chuyển động riêng. Tab không hiển thị thì tạm dừng, và mọi hiệu ứng tôn trọng chế độ Giảm chuyển động. Đợt vẽ thứ hai cũng do Codex vẽ:
- 36 icon chức năng, hiển thị ở lưới chức năng, màn trống và Trang chủ;
- 27 sticker cho dải ảnh và quà lưu niệm (bản cũ của ứng dụng hiển thị ký tự thay thế);
- sáu mẫu in có sticker trang trí quanh ảnh, dùng được với mọi số ảnh;
- mây và đồi hoa vẽ tay ở chế độ sáng;
- bảy tranh An và Minh cho màn trống, mất mạng, lỗi và các thẻ giới thiệu trong onboarding;
- bốn món quà ảo;
- icon ứng dụng mới cho Android (cả dạng thường và adaptive) và iOS.

Tám bảng màu sáng/tối, nội dung tiếng Việt và tiếng Anh, cùng 15 loại widget Android. Widget đã đổi sang nền và màu Kẹo bông, có bộ màu riêng cho chế độ tối. Đã ghim và mở Phiếu yêu thương từ launcher. | Mục tiêu 50 mẫu widget, lưu cấu hình riêng, TalkBack, đo hiệu năng chuyển động và rà soát toàn bộ giao diện trên thiết bị thật. Sprite chỉ có hai kiểu tóc (ngắn, dài). |
| Tiện ích chung | Đổi tên không gian, ngày sinh và múi giờ trong hồ sơ, thùng rác có Hoàn tác và khôi phục, chuỗi ngày check-in (tùy chọn), nhắc sự kiện sớm hơn, trang Trợ giúp & Giới thiệu với báo cáo chẩn đoán không chứa nội dung cá nhân, rung nhẹ khi chạm và lưu tạm quyền Plus. Thông báo có nút Mở (hoặc Check-in ngay với nhắc check-in), hộp thư đánh dấu đã đọc tất cả và nhóm theo ngày, widget tự làm mới lúc nửa đêm, widget khoảng cách (tùy chọn) và trang hướng dẫn Quick actions. Photobooth có đếm ngược 3/5/10 giây, lật ảnh camera trước, lưu vào thư viện ảnh, lớp vẽ tay và mẫu in mở khóa quanh ngày kỷ niệm. | Nghiệm thu trên thiết bị thật. |
| Sao lưu, xuất dữ liệu và xóa tài khoản | Sao lưu cục bộ bằng tệp mã hóa, xuất dữ liệu cloud dưới dạng ZIP mã hóa và xóa tài khoản trong Android hoặc qua trang web tiếng Việt, tiếng Anh. Đã kiểm tra thu hồi phiên, xóa ảnh và tra cứu biên nhận trên môi trường cục bộ. | Kiểm thử Google Drive qua trình chọn tệp, diễn tập khôi phục dữ liệu và ảnh trên staging, công bố URL xóa tài khoản. |
| Thanh toán | Có mã tích hợp mua và khôi phục Plus Lifetime qua cửa hàng. | Cấu hình sản phẩm Monthly, xác minh giao dịch phía server, gia hạn và hoàn tiền, quyền lợi đối tác, kiểm thử Play sandbox. |

- C4 bổ sung hiệu ứng Hero khi mở ảnh từ thư viện ảnh chung và khi chạm vào avatar người ấy ở màn Cùng nhau để mở hồ sơ. Cả hai hiệu ứng đều tắt khi bật Giảm chuyển động. Màn hình, danh sách và thẻ đang tải dùng khung chờ Kẹo bông đứng yên ở chế độ này.

### Wave 3: backend V3 (migration 0027–0032)

- **Thanh toán:** xác minh giao dịch phía server (gói tháng/trọn đời), giới hạn dung lượng theo gói của cặp đôi. Migration 0044 kiểm tra quyền sở hữu giao dịch Google Play cũ và vô hiệu hóa token cũ trong cùng giao dịch ghi nhận gói thay thế đã hoàn tất. Các lần xác minh và thông báo sau đó không thể kích hoạt lại token cũ.
- **Mã hóa đầu cuối (E2EE)** cho nhật ký đồng bộ, thư tình, hộp thời gian và tệp đính kèm:
  - Bản 1.0 tắt đồng bộ E2EE qua cloud trong khi chờ củng cố xác thực danh tính và ràng buộc phiên với thiết bị (C7/C11). Nhật ký, thư tình, hộp thời gian, lời góp và tệp đính kèm vẫn dùng được trên thiết bị.
  - Bản dựng mặc định dùng `MIYORI_E2EE_SYNC=off`. Migration `202612120049` tắt cờ `e2ee_sync` trên máy chủ, chặn ghi dữ liệu mã hóa, đăng ký thiết bị và tải tệp lên. Các luồng đọc, xóa và dọn dẹp dữ liệu hiện có vẫn hoạt động.
  - Hỗ trợ duyệt thiết bị, mã khôi phục, số an toàn và thay khóa.
  - Thư và hộp hẹn giờ chỉ mở khi đồng hồ máy chủ tới giờ.
  - Migration `202612120040` và tác vụ định kỳ bổ sung luồng xóa tệp mã hóa đến hạn khỏi `miyori-sealed-files`. Hạn mức chỉ được hoàn lại sau khi xác nhận tệp đã bị xóa. Migration `202612110034` đã bổ sung tệp mã hóa vào luồng xóa tài khoản.
  - Migration 0041 kiểm tra lại phiên bản hiện tại và thời điểm mở trước khi gửi thông báo. Khi quản trị viên chạy lại job bị lỗi, job chỉ được lên lịch cho phiên bản hiện tại và phải chờ tới giờ mở.
- **Kỷ niệm chung:**
  - Album, bình luận và cảm xúc.
  - Tải media lên có thể tiếp tục khi bị gián đoạn, có hạn mức dung lượng.
  - Ảnh in Photobooth lưu được thành kỷ niệm.
- **Thông báo:** cài đặt theo từng loại, giờ yên lặng, hàng đợi job chạy bằng pg_cron.
  - Migration 0045 kiểm tra lại phiên đăng nhập, chế độ xem trước, cài đặt tắt thông báo và giờ yên lặng ngay trước khi gửi. Cảnh báo bảo mật được ưu tiên. FCM và APNs chỉ thử gửi ngay, còn hộp thư lưu thông báo để xem lại khi có kết nối. Job và lượt gửi chỉ được ghi nhận hoàn tất khi lease hiện tại còn hiệu lực.
- **Trang quản trị:** hiển thị số liệu tổng hợp và ghi nhật ký kiểm toán. Migration 0043 yêu cầu chủ cơ sở dữ liệu gắn mỗi quyền quản trị, kể cả quyền đã cấp, với một yếu tố TOTP đã xác minh. Phiên `aal2` phải dùng đúng yếu tố đó trong vòng 12 giờ. Danh sách tác vụ hiển thị độ trễ theo khoảng 15 phút và các yêu cầu làm mới tổng quan được xử lý tuần tự cho từng quản trị viên.
- **Avatar và bầu trời** đồng bộ lên mây; chuyển dữ liệu khách lên mây; trang khôi phục.
  - Migration 0048 (C9) chỉ nhận lượt duyệt khoảnh khắc mới khi nguồn trên đám mây đủ điều kiện. Mỗi thành viên có thể duyệt riêng cùng một nguồn, còn ứng dụng chỉ hiển thị một ngôi sao hoặc một bước phát triển của cây cho mỗi nguồn. Các lượt duyệt cũ vẫn đọc được. Trong 24 giờ, mỗi thành viên có thể thêm tối đa 100 khoảnh khắc và 100 bản ghi sao, với tổng hạn mức lần lượt là 750 và 250. Máy chủ kiểm tra ID chuẩn trước khi ghi và giữ bản ghi sao hoặc thiên hà đã có khi hai người tạo trùng. Lượt duyệt từ nguồn chỉ có trên thiết bị được lưu trên thiết bị.
- **Còn chặn phát hành:**
  - Chưa kiểm thử trên thiết bị và với Supabase thật.
  - Các mục pháp lý trong `docs/legal/` cần chủ sở hữu xác nhận.

## Kết quả kiểm thử và build

- Kiểm thử widget cho luồng xóa tài khoản kiểm tra lời nhắc xác thực lại bằng Google bằng tiếng Anh và tiếng Việt, thông báo trung tính khi yêu cầu xóa của người dùng Google thất bại và luồng xác minh bằng mã email.
- `flutter analyze --no-pub` không báo lỗi. **200 bài kiểm thử Flutter** đã qua.
- Đã kiểm tra **26 migration Supabase** bằng bộ kiểm thử SQL. Hai tài khoản trên stack Supabase cục bộ đã kiểm tra quyền sửa và thu hồi hồ sơ chia sẻ, chặn đồng bộ mục nhạy cảm, sửa Hộ chiếu dùng chung và nhận thiệp.
- Máy ảo Android API 36 mở từ Device Manager của Android Studio đã chạy APK QA. Đã lưu hồ sơ và chỉ chia sẻ mục được chọn, đóng dấu Hộ chiếu và mở Kỷ niệm Photobooth gốc từ chuyến đi liên kết, giữ lời nhắn yêu thích sau khi khởi động lại và mở bảng chia sẻ Android.
- Trên máy ảo, đã tạo và gói một tấm thiệp gấu bông, xem ảnh trong bảng chia sẻ Android, lưu tệp mã hóa qua trình chọn tệp và mở lại lời nhắn sau khi khởi động lại ứng dụng.
- APK QA đã xác minh chữ ký QA. AAB vẫn chưa ký phân phối. Cả hai có mã ARMv7, ARM64 và x86-64. Tệp build và mã SHA-256 được ghi trong [kết quả V3](v3-status.md#reproducible-checks).

## Điều kiện phát hành

1. Hoàn thiện chức năng còn mở, ưu tiên mã hóa đầu cuối cho nội dung riêng tư và xác minh giao dịch Play.
2. Cấu hình Supabase staging, SMTP, OAuth, Firebase Cloud Messaging và Android App Links. Công bố trang quyền riêng tư và URL xóa tài khoản.
3. Nghiệm thu trên hai thiết bị Android thật, xác minh mua và khôi phục trong Play sandbox, diễn tập sao lưu và khôi phục, rồi ký bản phân phối.
4. Nghiệm thu và phát hành iOS sau khi Android hoàn tất.

## Tài liệu đối chiếu

[Master Prompt gốc](../master_prompt.md) · [Complete Feature Spec](MOMIRI_COMPLETE_FEATURE_SPEC.md) · [Platform Features Spec](MOMIRI_PLATFORM_FEATURES_SPEC.md) · [Master Prompt V2](MOMIRI_V2_FEATURE_EXPANSION_UI_UX_MASTER_PROMPT.md) · [Master Prompt V3](MOMIRI_V3_SUPABASE_BACKEND_MASTER_PROMPT.md)

[Ma trận prompt gốc](features.md) · [Ma trận V2](v2-status.md) · [Ma trận V3](v3-status.md) · [Hướng dẫn phát hành](release.md)
