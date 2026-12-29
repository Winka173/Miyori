# Miyori Privacy Policy

Draft for review. Last updated: [DATE]. Lines marked [CONFIRM] must be checked by the release lead against the build and hosting setup that ships. Remove every placeholder before you publish.

[Tiếng Việt bên dưới](#chính-sách-quyền-riêng-tư-của-miyori)

## Who we are

Miyori is an app for two partners, provided by [OPERATOR NAME] ("we"). Contact: [CONTACT EMAIL]. Postal address: [POSTAL ADDRESS].

## The short version

- You can use Miyori without an account. In guest mode your data stays in encrypted storage on your device. We receive nothing.
- An account is optional. It lets two partners share the records that they choose to share. Private entries stay on your device.
- We do not sell your data. Miyori contains no advertising and no third-party analytics SDK.
- You can export your data and delete your account in the app or on our web page.

## Data on your device

Your entries, settings, media originals and drafts are stored in an encrypted database on your device. The key is held in the platform's secure storage (Android Keystore, iOS Keychain). App lock (PIN or biometrics) hides the app's screens. App lock is separate from this encryption. Voice recordings, Journal entries that you do not share, letters and capsules that you keep local, private notes of older check-ins, your birthday and home time zone, and allergy and boundary details stay on the device. They leave the device only in an encrypted `.miyori` file that you choose to save or send.

PDF and image exports (Journal pages, Relationship Book, wallpapers, scrapbook pages, Photobooth prints) are created on your device. Once you save or share them, they are no longer encrypted. When you save a file to a cloud drive with your system file picker, that provider's terms apply. Miyori has no Google Drive integration of its own.

## Data we process when you create an account

| Data | When | Why |
| --- | --- | --- |
| Email address, sign-in provider identity (Google or Apple, if you choose them), account ID, device session metadata (sign-in time, last activity, device description) | Sign-up and sign-in | Running your account, signing you in on several devices, showing your device list and revoking sessions |
| Couple membership, invitation records (stored as hashes; they expire after 30 minutes) | Pairing | Connecting exactly two partners |
| Records that you publish to "Our cloud space": plans, calendar events, bucket-list goals, milestones, wishlist items, playlist entries, Firsts, coupons, the care profile details you choose, Passport entries, virtual gifts, date ideas and Date Jar picks, the relationship start date, and shared notes and expenses published with earlier versions | When you publish them, or when you copy them with the guest migration wizard after you agree | Showing them to your partner and syncing them between your devices |
| Daily Question answers, moods, Love Pings and their short notes, Photobooth directions | When you send them | The shared feature. Your partner sees an answer only after both of you have answered |
| Photos, Photobooth frames, shared memories media | When you upload them | Showing them to your partner. The app resizes photos and removes embedded metadata (including GPS) before upload |
| Approximate location and time zone | Only when you share your area for the distance feature | Showing the distance to your partner. Each sample expires after 24 hours, and you can revoke it earlier |
| Presence status | Only when both partners have turned presence on | Showing your status. The status is kept as a lease that expires about 100 seconds after the app stops renewing it |
| Push token and language | When you allow notifications on a device | Sending push notifications through Firebase Cloud Messaging and Apple Push Notification service |
| Purchase records (store, product, plan, status, expiry, environment) | When you buy or restore Miyori Plus | Checking your purchase with Google Play or the App Store and giving premium features to you and your current partner [CONFIRM: billing verification is enabled in this release] |
| Technical logs (IP address, request time, error codes) | When the app contacts our servers | Security, abuse prevention and troubleshooting. They are kept by our hosting provider for [LOG RETENTION] |

We never record continuous location and never track you in the background. Miyori has no feature that shows a precise map position.

## Encryption: what it covers and what it does not

- **In transit:** all connections to our servers use HTTPS (TLS).
- **At rest on our servers:** our hosting provider encrypts its storage. This is provider encryption, not end-to-end encryption. People with server access could technically read data that is not end-to-end encrypted.
- **End-to-end encryption (E2EE)** [CONFIRM: ships in this release]: if you turn it on, shared Journal entries, Love Letters, Time Capsules (including capsule contributions) and their attachments are encrypted on your device. Only your enrolled devices and your partner's enrolled devices hold the keys, so we cannot read the content. The following are still visible to us:
  - who wrote a record
  - its type and size
  - when it changed
  - when it is due to open, and the time zone used for that date
- Letters and capsules scheduled to open later are released by our server clock. This is a server-enforced release. It is not cryptographic proof against a malicious server or sender.
- E2EE does not cover the other shared features listed above, such as plans, notes, photos, answers and pings. They are protected in transit and by provider encryption at rest, and the server can read them to provide the feature.
- **Keys and recovery** [CONFIRM]: your private keys never leave your devices unencrypted. You can create a recovery secret. If you lose all your devices and the recovery secret, we cannot recover end-to-end encrypted content. Removing a device stops it from receiving future content. It cannot erase copies that device already decrypted.

## Your partner

Your partner can see everything you publish to your shared cloud space. They can also see answers that have been revealed, and your presence or distance while you have it turned on. Your partner can keep copies they have already downloaded or exported. If you unpair, cloud access ends for both of you immediately, and pending scheduled deliveries are cancelled. Your old shared data is never shown to a new partner. We cannot remotely erase copies that are already on your partner's devices.

## Notifications

Push notifications contain generic text such as "Your partner added something". They do not include the content of your records. The app loads the content only after you open it with a signed-in session. You can choose categories, quiet hours and the lock-screen preview in the app. Push tokens are removed when you sign out, when the provider reports them invalid, or after 120 days without activity. Delivery records are deleted after 30 days.

## Storage quotas

Each couple has a cloud storage allowance for uploaded media. The proposed initial allowances are Free 100 MB, Premium Monthly 5 GB and Premium Lifetime 1 GB [CONFIRM: final values shown in the app before purchase]. If you go over the allowance after a downgrade, we keep your existing content. You can still view, export and delete it, but new uploads are blocked until you are under the limit. There is no unlimited storage.

## Moving to the cloud and restoring

The guest migration wizard copies only the kinds of shared records that you select, and only after you agree. Private entries never upload. Your local data stays on your device. On a new device, signing in restores shared cloud records. Content that exists only on your old device, such as private entries, local Journal entries, letters, capsules, voice notes, original photos and drafts, can only be moved with an encrypted `.miyori` backup that you create.

## Who processes data for us

- Supabase: database, authentication, storage, realtime messages and server functions. Region: [HOSTING REGION].
- Google Firebase Cloud Messaging and Apple Push Notification service: delivering push notifications.
- Google Play and Apple App Store: purchases.
- Your chosen sign-in provider (Google or Apple), if you use one.
- [EMAIL PROVIDER]: sending sign-in codes.

We do not sell or rent personal data. We do not use it for advertising. We do not share it with anyone other than the processors listed above, except where the law requires it.

## Retention

- Account and shared data: kept while your account is active, until you or your partner delete it, or until the account is deleted.
- Account deletion: we close your cloud spaces, revoke sessions and push registrations, delete stored files and shared data, and delete your login. A deletion receipt keeps only a hash and timestamps for 30 days.
- Distance samples: 24 hours. Presence leases: minutes.
- Finished notification and server job records: 30 days.
- Operator audit log (records of administrator actions, with no content): 400 days.
- Server backups: our hosting provider keeps backups for [BACKUP RETENTION]. After that, deleted data disappears from backups as they expire [CONFIRM].

## Operator access

A small number of operators can view aggregate service statistics, such as user counts, storage totals and delivery health. To do so they must sign in with multi-factor authentication. Every action they take is recorded in an audit log. The operator tools do not display your entries, photos, letters, keys or location. Operators cannot sign in as you.

## Your choices and rights

In the app you can:

- publish or stop publishing records
- turn presence, distance and notifications on or off
- export your device data as an encrypted file
- export your cloud data
- erase the data on your device
- delete your account in **Settings → Our cloud space**, or at [DELETION URL]

Depending on where you live, you may have rights to access, correct, delete, restrict or object to the processing of your data, and to data portability. To use them, contact [CONTACT EMAIL]. You may also complain to your local data protection authority. Store subscriptions are cancelled through the store.

## Children

Miyori is not directed at children. You must be at least [MINIMUM AGE, e.g. 16] [CONFIRM] to create an account. If you believe a child has created an account, contact us and we will delete it.

## Changes

We will update this policy when the app or our processors change. We will show significant changes in the app before they take effect.

---

# Chính sách quyền riêng tư của Miyori

Bản nháp để duyệt. Cập nhật lần cuối: [NGÀY]. Người phụ trách phát hành cần đối chiếu các dòng có [CONFIRM] với bản dựng và cấu hình máy chủ sẽ phát hành. Thay hết các chỗ để trống trước khi công bố.

## Chúng tôi là ai

Miyori là ứng dụng dành cho hai người yêu nhau, do [OPERATOR NAME] ("chúng tôi") cung cấp. Liên hệ: [CONTACT EMAIL]. Địa chỉ: [POSTAL ADDRESS].

## Tóm tắt

- Bạn dùng được Miyori mà không cần tài khoản. Ở chế độ khách, dữ liệu nằm trong bộ nhớ mã hóa trên thiết bị và chúng tôi không nhận được gì.
- Tài khoản là tùy chọn. Tài khoản cho phép hai người chia sẻ những bản ghi mà hai bạn chọn. Mục riêng tư vẫn ở trên thiết bị.
- Chúng tôi không bán dữ liệu. Ứng dụng không có quảng cáo và không có SDK phân tích của bên thứ ba.
- Bạn có thể xuất dữ liệu và xóa tài khoản ngay trong ứng dụng hoặc trên trang web của chúng tôi.

## Dữ liệu trên thiết bị

Mục nhập, cài đặt, ảnh gốc và bản nháp được lưu trong cơ sở dữ liệu mã hóa trên thiết bị. Khóa nằm trong kho bảo mật của hệ điều hành (Android Keystore, iOS Keychain). Khóa ứng dụng (mã PIN hoặc sinh trắc học) chỉ che giao diện và độc lập với lớp mã hóa này.

Các dữ liệu sau chỉ nằm trên thiết bị:

- ghi âm
- nhật ký chưa chia sẻ
- thư và hộp thời gian giữ cục bộ
- ghi chú riêng tư của các check-in cũ
- ngày sinh và múi giờ
- thông tin dị ứng và giới hạn cá nhân

Chúng chỉ rời thiết bị khi bạn tự lưu hoặc gửi một tệp `.miyori` đã mã hóa.

Ứng dụng tạo tệp PDF và ảnh xuất ra (trang nhật ký, sách kỷ niệm, hình nền, trang scrapbook, ảnh Photobooth) ngay trên thiết bị. Các tệp này không còn được mã hóa sau khi bạn lưu hoặc chia sẻ. Nếu bạn lưu tệp vào dịch vụ đám mây qua trình chọn tệp của hệ thống, điều khoản của dịch vụ đó sẽ áp dụng. Miyori không tích hợp Google Drive.

## Dữ liệu chúng tôi xử lý khi bạn có tài khoản

| Dữ liệu | Khi nào | Mục đích |
| --- | --- | --- |
| Email, danh tính nhà cung cấp đăng nhập (Google hoặc Apple nếu bạn chọn), mã tài khoản, thông tin phiên thiết bị (thời điểm đăng nhập, hoạt động gần nhất, mô tả thiết bị) | Khi đăng ký và đăng nhập | Vận hành tài khoản, đăng nhập trên nhiều thiết bị, hiển thị danh sách thiết bị và thu hồi phiên |
| Thông tin ghép đôi, lời mời (lưu dạng băm, hết hạn sau 30 phút) | Khi ghép đôi | Kết nối đúng hai người |
| Bản ghi bạn đăng lên "Không gian đám mây": kế hoạch, sự kiện lịch, mục tiêu, cột mốc, điều ước, danh sách nhạc, Lần đầu, phiếu yêu thương, thông tin chăm sóc bạn chọn, Hộ chiếu, quà ảo, ý tưởng hẹn hò, lựa chọn trong Hũ hẹn hò, ngày bắt đầu yêu, cùng ghi chú chung và chi tiêu đã đăng từ các phiên bản trước | Khi bạn đăng, hoặc khi bạn đồng ý sao chép bằng trình chuyển dữ liệu khách | Hiển thị cho người ấy và đồng bộ giữa các thiết bị của bạn |
| Câu trả lời Câu hỏi mỗi ngày, tâm trạng, Love Ping và ghi chú ngắn, hướng dẫn Photobooth | Khi bạn gửi | Tính năng chung. Mỗi người chỉ thấy câu trả lời của người kia sau khi cả hai đã trả lời |
| Ảnh, khung Photobooth, ảnh và video kỷ niệm chung | Khi bạn tải lên | Hiển thị cho người ấy. Ứng dụng thu nhỏ ảnh và xóa siêu dữ liệu (kể cả GPS) trước khi tải lên |
| Vị trí gần đúng và múi giờ | Chỉ khi bạn chia sẻ khu vực cho tính năng khoảng cách | Hiển thị khoảng cách. Mỗi mẫu hết hạn sau 24 giờ và bạn có thể thu hồi sớm hơn |
| Trạng thái hiện diện | Chỉ khi cả hai cùng bật | Hiển thị trạng thái. Trạng thái tự hết hạn khoảng 100 giây sau khi ứng dụng ngừng gia hạn |
| Mã thông báo đẩy và ngôn ngữ | Khi bạn cho phép thông báo | Gửi thông báo qua Firebase Cloud Messaging và Apple Push Notification service |
| Thông tin mua hàng (cửa hàng, sản phẩm, gói, trạng thái, hạn dùng, môi trường) | Khi mua hoặc khôi phục Miyori Plus | Xác minh giao dịch với Google Play hoặc App Store và cấp quyền lợi cho bạn và người ấy hiện tại [CONFIRM: tính năng xác minh thanh toán đã bật trong bản phát hành này] |
| Nhật ký kỹ thuật (địa chỉ IP, thời gian yêu cầu, mã lỗi) | Khi ứng dụng kết nối máy chủ | Bảo mật, chống lạm dụng, khắc phục sự cố. Nhà cung cấp hạ tầng lưu trong [LOG RETENTION] |

Chúng tôi không ghi lại vị trí liên tục và không theo dõi bạn khi ứng dụng chạy nền. Ứng dụng không có tính năng hiển thị vị trí chính xác trên bản đồ.

## Mã hóa: phạm vi bảo vệ

- **Khi truyền:** mọi kết nối tới máy chủ đều dùng HTTPS (TLS).
- **Khi lưu trên máy chủ:** nhà cung cấp hạ tầng mã hóa ổ lưu trữ. Đây không phải mã hóa đầu cuối. Người có quyền truy cập máy chủ về mặt kỹ thuật có thể đọc dữ liệu không được mã hóa đầu cuối.
- **Mã hóa đầu cuối (E2EE)** [CONFIRM: có trong bản phát hành này]: khi bật, nhật ký chia sẻ, thư tình, hộp thời gian (kể cả phần đóng góp) và tệp đính kèm được mã hóa trên thiết bị. Chỉ các thiết bị đã đăng ký của hai bạn giữ khóa, nên chúng tôi không đọc được nội dung. Chúng tôi vẫn thấy các thông tin sau:
  - người viết
  - loại bản ghi và kích thước
  - thời điểm thay đổi
  - thời điểm mở và múi giờ dùng cho thời điểm đó
- Thư và hộp thời gian hẹn ngày mở được máy chủ mở theo đồng hồ của máy chủ. Đây là cơ chế do máy chủ thực thi, không phải bảo đảm mật mã trước máy chủ hoặc người gửi có ý xấu.
- E2EE không áp dụng cho các tính năng chung khác (kế hoạch, ghi chú, ảnh, câu trả lời, Love Ping…). Dữ liệu đó được bảo vệ khi truyền và bằng mã hóa của nhà cung cấp khi lưu, và máy chủ đọc được để cung cấp tính năng.
- **Khóa và khôi phục** [CONFIRM]: khóa riêng không bao giờ rời thiết bị ở dạng chưa mã hóa. Bạn có thể tạo mã khôi phục. Nếu mất mọi thiết bị và cả mã khôi phục, chúng tôi không thể khôi phục nội dung đã mã hóa đầu cuối. Gỡ một thiết bị chỉ chặn thiết bị đó nhận nội dung mới. Nội dung thiết bị đó đã giải mã thì không xóa được.

## Người ấy của bạn

Người ấy thấy mọi thứ bạn đăng lên không gian chung, các câu trả lời đã mở, và trạng thái hiện diện hoặc khoảng cách khi bạn bật. Người ấy có thể giữ bản sao đã tải về hoặc đã xuất. Khi hủy ghép đôi, cả hai mất quyền truy cập đám mây ngay lập tức và các nội dung hẹn giờ đang chờ bị hủy. Dữ liệu chung cũ không bao giờ hiển thị cho người mới. Chúng tôi không thể xóa từ xa bản sao đã nằm trên thiết bị của người ấy.

## Thông báo

Thông báo đẩy chỉ có nội dung chung chung như "Người ấy vừa thêm một điều mới". Thông báo không chứa nội dung bản ghi. Ứng dụng chỉ tải nội dung khi bạn mở ứng dụng với phiên đã đăng nhập. Trong ứng dụng, bạn có thể chọn loại thông báo, giờ yên lặng và cách xem trước trên màn hình khóa. Mã thông báo bị xóa khi bạn đăng xuất, khi nhà cung cấp báo mã không hợp lệ, hoặc sau 120 ngày không hoạt động. Hồ sơ gửi thông báo bị xóa sau 30 ngày.

## Hạn mức lưu trữ

Mỗi cặp đôi có một hạn mức lưu trữ đám mây cho tệp tải lên. Mức đề xuất ban đầu là Miễn phí 100 MB, Premium theo tháng 5 GB và Premium trọn đời 1 GB [CONFIRM: mức cuối cùng được hiển thị trong ứng dụng trước khi mua]. Nếu vượt hạn mức sau khi hạ gói, dữ liệu hiện có vẫn được giữ. Bạn vẫn xem, xuất và xóa được, nhưng không tải lên được tệp mới cho tới khi dung lượng về dưới hạn mức. Không có gói lưu trữ không giới hạn.

## Chuyển lên đám mây và khôi phục

Trình chuyển dữ liệu khách chỉ sao chép những loại bản ghi chung mà bạn chọn, và chỉ sau khi bạn đồng ý. Mục riêng tư không bao giờ được tải lên. Dữ liệu trên thiết bị vẫn được giữ nguyên. Trên thiết bị mới, khi đăng nhập, các bản ghi chung trên đám mây được khôi phục. Nội dung chỉ có trên thiết bị cũ chỉ chuyển được bằng bản sao lưu `.miyori` mã hóa do bạn tạo, gồm:

- mục riêng tư
- nhật ký cục bộ
- thư và hộp thời gian
- ghi âm
- ảnh gốc
- bản nháp

## Bên xử lý dữ liệu

- Supabase: cơ sở dữ liệu, xác thực, lưu trữ, tin nhắn thời gian thực và hàm máy chủ. Khu vực: [HOSTING REGION].
- Google Firebase Cloud Messaging và Apple Push Notification service: gửi thông báo đẩy.
- Google Play và Apple App Store: thanh toán.
- Nhà cung cấp đăng nhập bạn chọn (Google hoặc Apple).
- [EMAIL PROVIDER]: gửi mã đăng nhập.

Chúng tôi không bán hay cho thuê dữ liệu cá nhân và không dùng dữ liệu cho quảng cáo. Ngoài các bên xử lý ở trên, chúng tôi không chia sẻ dữ liệu với ai, trừ khi pháp luật yêu cầu.

## Thời gian lưu giữ

- Tài khoản và dữ liệu chung: lưu khi tài khoản còn hoạt động, cho tới khi bạn hoặc người ấy xóa, hoặc khi tài khoản bị xóa.
- Xóa tài khoản: chúng tôi đóng không gian đám mây, thu hồi phiên và đăng ký thông báo, xóa tệp và dữ liệu chung, rồi xóa thông tin đăng nhập. Biên nhận xóa chỉ giữ mã băm và mốc thời gian trong 30 ngày.
- Mẫu khoảng cách: 24 giờ. Trạng thái hiện diện: vài phút.
- Hồ sơ thông báo và tác vụ máy chủ đã hoàn tất: 30 ngày.
- Nhật ký thao tác quản trị (không chứa nội dung): 400 ngày.
- Bản sao lưu máy chủ: nhà cung cấp giữ trong [BACKUP RETENTION]. Dữ liệu đã xóa biến mất khỏi bản sao lưu khi bản sao lưu hết hạn [CONFIRM].

## Quyền truy cập của người vận hành

Một số ít người vận hành có thể xem thống kê tổng hợp của dịch vụ, như số người dùng, tổng dung lượng lưu trữ và tình trạng gửi thông báo. Họ phải đăng nhập bằng xác thực nhiều lớp, và mọi thao tác đều được ghi vào nhật ký kiểm tra. Công cụ vận hành không hiển thị mục nhập, ảnh, thư, khóa hay vị trí của bạn, và người vận hành không thể đăng nhập dưới danh nghĩa bạn.

## Lựa chọn và quyền của bạn

Trong ứng dụng, bạn có thể:

- đăng hoặc ngừng đăng bản ghi
- bật hoặc tắt hiện diện, khoảng cách và thông báo
- xuất dữ liệu trên thiết bị thành tệp mã hóa
- xuất dữ liệu trên đám mây
- xóa dữ liệu trên thiết bị
- xóa tài khoản tại **Cài đặt → Không gian đám mây** hoặc tại [DELETION URL]

Tùy nơi bạn sống, bạn có thể có quyền truy cập, chỉnh sửa, xóa, hạn chế hoặc phản đối việc xử lý dữ liệu, và quyền mang dữ liệu đi nơi khác. Để thực hiện các quyền này, hãy liên hệ [CONTACT EMAIL]. Bạn cũng có thể khiếu nại với cơ quan bảo vệ dữ liệu tại nơi bạn sống. Gói thuê bao được hủy qua cửa hàng ứng dụng.

## Trẻ em

Miyori không dành cho trẻ em. Bạn phải từ [MINIMUM AGE, ví dụ 16] tuổi trở lên [CONFIRM] để tạo tài khoản. Nếu bạn cho rằng một trẻ em đã tạo tài khoản, hãy liên hệ để chúng tôi xóa tài khoản đó.

## Thay đổi

Chúng tôi sẽ cập nhật chính sách khi ứng dụng hoặc các bên xử lý dữ liệu thay đổi. Thay đổi quan trọng sẽ được thông báo trong ứng dụng trước khi có hiệu lực.
