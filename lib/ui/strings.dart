import 'package:material_ui/material_ui.dart';

import '../core/desk.dart';
import '../core/app_lock.dart';
import '../core/voice.dart' show voiceDiaryTitle, voiceNoteTitle;
import 'pc_words.dart';
import 'vi_labels.dart';

class MiyoriStrings {
  const MiyoriStrings(this.language);
  final String language;

  static MiyoriStrings of(BuildContext context) =>
      MiyoriStrings(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  bool get vi => language == 'vi';
  String label(String english) {
    final said = onPc ? miyoriPcLabels[english] ?? english : english;
    return vi ? miyoriViLabels[said] ?? said : said;
  }

  /// A day someone is free on; [label] says "Free" as in costs nothing.
  String availability(String value) =>
      vi && value == 'Free' ? 'Rảnh' : label(value);
  String clearField(String field) =>
      vi ? 'Xóa ${field.toLowerCase()}' : 'Clear ${field.toLowerCase()}';
  String attachment(int index) =>
      vi ? 'Tệp đính kèm $index' : 'Attachment $index';
  String removeAttachment(int index) =>
      vi ? 'Gỡ tệp đính kèm $index' : 'Remove attachment $index';
  String printFrame(int number) => vi ? 'Khung $number' : 'Frame $number';
  String frameRotation(int number, int degrees) => vi
      ? 'Khung $number xoay · $degrees°'
      : 'Frame $number rotation · $degrees°';
  String get home => vi ? 'Trang chủ' : 'Home';
  String get booth => vi ? 'Chụp ảnh' : 'Booth';
  String get memories => vi ? 'Kỷ niệm' : 'Memories';
  String get ourWorld => vi ? 'Thế giới của hai ta' : 'Our World';
  String get settings => vi ? 'Cài đặt' : 'Settings';
  String hello(String name) => vi ? 'Chào $name' : 'Hi, $name';
  String activity(int unread) {
    if (unread == 0) return label('Activity');
    return vi ? 'Hoạt động, $unread mục chưa đọc' : 'Activity, $unread unread';
  }

  String daysTogether(int days) => vi
      ? '$days ngày bên nhau'
      : '$days ${days == 1 ? 'day' : 'days'} together';

  /// The words after a big rolling day count ("days together so far").
  String daysSoFar(int days) => vi
      ? 'ngày bên nhau rồi đó'
      : '${days == 1 ? 'day' : 'days'} together so far';
  String questionCount(int n) =>
      vi ? '$n câu hỏi' : '$n ${n == 1 ? 'question' : 'questions'}';
  String gardenGrown(int count) => vi
      ? 'Khu vườn đã lớn lên qua $count khoảnh khắc chung và ngày kỷ niệm.'
      : 'Your garden has grown through $count shared moments and anniversaries.';
  String growthProgress(int count, int next, String stage) => vi
      ? '$count trên $next khoảnh khắc chung để thành ${stage.toLowerCase()}'
      : '$count of $next shared moments to ${stage.toLowerCase()}';
  String progressTo(String stage) =>
      vi ? 'Tiến độ đến $stage' : 'Progress to $stage';
  String stepOf(int step, int total) =>
      vi ? 'Bước $step trên $total' : 'Step $step of $total';
  String connectWith(String name) =>
      vi ? 'Kết nối với $name' : 'Bring $name in';
  String get yourPartner => vi ? 'người ấy' : 'your person';
  String weeksTogether(int weeks) =>
      vi ? '$weeks tuần' : '$weeks ${weeks == 1 ? 'week' : 'weeks'}';
  String calendarAge(int years, int months, int days, {bool spoken = false}) {
    if (vi) return '$years năm $months tháng $days ngày';
    if (spoken) {
      return '$years ${years == 1 ? 'year' : 'years'}, '
          '$months ${months == 1 ? 'month' : 'months'}, '
          '$days ${days == 1 ? 'day' : 'days'}';
    }
    return '${years}y ${months}m ${days}d';
  }

  String anniversaryCountdown(int days, String? title) {
    final custom = title?.trim() ?? '';
    final name = custom.isEmpty
        ? (vi ? 'ngày kỷ niệm' : 'our anniversary')
        : custom;
    if (days == 0) {
      return custom.isEmpty
          ? label('Our anniversary is today')
          : (vi ? 'Hôm nay · $name' : 'Today · $name');
    }
    return vi
        ? 'Còn $days ngày đến $name'
        : '$days ${days == 1 ? 'day' : 'days'} to $name';
  }

  String adventuresCompleted(int finished, int total) => vi
      ? 'Đã hoàn thành $finished/$total dự định'
      : '$finished of $total adventures completed';
  String frameCount(int n) => vi ? '$n khung' : '$n frames';
  String retakeFrame(int n) => vi ? 'Chụp lại khung $n' : 'Retake frame $n';
  String replaceFrame(int n) => vi ? 'Đổi ảnh khung $n' : 'Replace frame $n';
  String captureFrame(int n, int total) =>
      vi ? 'Chụp khung $n/$total' : 'Capture frame $n of $total';
  String shootAt(String time, String date) =>
      vi ? 'Chụp lúc $time, $date' : 'Shoot at $time on $date';
  String updatedBy(String name) =>
      vi ? '$name đã cập nhật' : 'Updated by $name';
  String celebrate(String title) => vi ? 'Ăn mừng: $title' : 'Celebrate $title';
  String momentFrom(String date) =>
      vi ? 'Khoảnh khắc $date' : 'A moment from $date';
  String dayEntries(String date, int n) =>
      vi ? '$date, $n mục' : '$date, $n ${n == 1 ? 'entry' : 'entries'}';
  String favoritePing(String title) =>
      vi ? 'Đánh dấu yêu thích: $title' : 'Favorite $title';
  String contributions(int n) => vi
      ? '$n phần đóng góp'
      : '$n ${n == 1 ? 'contribution' : 'contributions'}';
  String percent(String name, int value) =>
      vi ? '$name $value phần trăm' : '$name $value percent';
  String sharedMemories(int n) =>
      vi ? '$n kỷ niệm chung' : '$n shared ${n == 1 ? 'memory' : 'memories'}';
  String activeGoals(int n) => vi
      ? '$n dự định đang thực hiện'
      : '$n active ${n == 1 ? 'goal' : 'goals'}';
  String sharedMoments(int n) => vi
      ? '$n khoảnh khắc chung'
      : '$n shared ${n == 1 ? 'moment' : 'moments'}';
  String timeLeft(Duration left) {
    String part(int n, String one, String word) =>
        vi ? '$n $word' : '$n ${n == 1 ? one : '${one}s'}';
    return left.inDays > 0
        ? '${part(left.inDays, 'day', 'ngày')} ${vi ? '' : 'and '}'
              '${part(left.inHours % 24, 'hour', 'giờ')}'
        : '${part(left.inHours, 'hour', 'giờ')} ${vi ? '' : 'and '}'
              '${part(left.inMinutes % 60, 'minute', 'phút')}';
  }

  /// [distance] is already in the unit shown; it is rounded to tens.
  String distanceAbout(num distance, {required bool miles}) {
    final unit = vi ? (miles ? 'dặm' : 'km') : (miles ? 'mi' : 'km');
    if (distance < 10) return vi ? 'Chưa đến 10 $unit' : 'Within 10 $unit';
    final rounded = (distance / 10).round() * 10;
    return vi ? 'Khoảng $rounded $unit' : 'About $rounded $unit';
  }

  String moveUp(String section) =>
      vi ? 'Đưa mục ${label(section)} lên trên' : 'Move $section up';
  String relationshipDate(String date, {required bool ourDay}) =>
      ourDay ? '${label('Our day')} · $date' : togetherSince(date);
  String reminderLead(int? lead) => switch (lead) {
    null => label('Off'),
    0 => label('On the day'),
    1 => label('One day before'),
    7 => label('One week before'),
    _ => vi ? 'Trước $lead ngày' : '$lead days before',
  };

  String get languageLabel => vi ? 'Ngôn ngữ' : 'Language';
  String memoryCount(int count) =>
      vi ? '$count kỷ niệm' : '$count ${count == 1 ? 'memory' : 'memories'}';
  String attachmentNumber(int current, int total) =>
      vi ? 'Tệp $current/$total' : 'Attachment $current of $total';
  String addWidget(String title) =>
      vi ? 'Thêm widget ${label(title)}' : 'Add $title widget';
  String selectedItems(int total) =>
      vi ? 'Đã chọn $total mục' : '$total selected';
  String reviewPackage(int entries, int attachments) => vi
      ? 'Có $entries mục và $attachments tệp đính kèm. Nếu một mục được sửa trên cả hai thiết bị, Miyori giữ cả hai bản để bạn chọn.'
      : '$entries entries and $attachments attachments. Entries with conflicting edits will stay separate until you choose a version.';
  String importResult(int applied, int unchanged, int conflicts) => vi
      ? 'Đã áp dụng $applied mục, giữ nguyên $unchanged mục, còn $conflicts mục cần xem lại.'
      : '$applied applied, $unchanged unchanged, $conflicts to review.';
  String get automatic => vi ? 'Theo thiết bị' : 'Device language';
  String get createSpace =>
      vi ? 'Tạo không gian của hai ta' : 'Create our space';
  String get tagline => vi ? 'Thế giới nhỏ\ncủa hai ta.' : 'Our little\nworld.';
  String get setupTitle => vi ? 'Dành riêng\ncho hai ta.' : 'Make it\nyours.';
  String get privateSpace =>
      vi ? 'Một không gian riêng cho hai người.' : 'A private space for two.';
  String get letsBegin => vi ? 'Cùng bắt đầu' : 'Let’s begin';
  String get welcomeSubtitle => vi
      ? 'Lưu lại những kỷ niệm yêu thích và cùng nhau tạo thêm những kỷ niệm mới.'
      : 'Save your favorite moments and make new ones together.';
  String get restoreBackup =>
      vi ? 'Khôi phục bản sao lưu đã mã hóa' : 'Restore encrypted backup';
  String get privacy => vi ? 'Quyền riêng tư' : 'Privacy';
  String get relationship => vi ? 'Chuyện của hai ta' : 'Your relationship';
  String get yourName => vi ? 'Tên của bạn' : 'Your name';
  String get partnerName => vi ? 'Tên người ấy' : 'Partner’s name';
  String get enterYourName => vi ? 'Nhập tên của bạn.' : 'Enter your name.';
  String get enterPartnerName =>
      vi ? 'Nhập tên người ấy.' : 'Enter your partner’s name.';
  String togetherSince(String date) =>
      vi ? 'Bên nhau từ $date' : 'Together since $date';
  String get profilePhoto => vi ? 'Ảnh đại diện' : 'Your picture';
  String get chooseProfilePhoto =>
      vi ? 'Chọn ảnh đại diện' : 'Choose profile photo';
  String tone(int value) => vi ? 'Tông $value' : 'Tone $value';
  String get finishSetup =>
      vi ? 'Bắt đầu cùng Miyori' : 'Start our little world';
  String get back => vi ? 'Quay lại' : 'Back';
  String get appLock => vi ? 'Khóa ứng dụng' : 'App lock';
  String get lockSetting => vi
      ? 'Dùng phương thức mở khóa của thiết bị khi quay lại Miyori.'
      : onPc
      ? 'Ask for Windows Hello when you open or restore Miyori.'
      : 'Ask for your device screen lock when you return to Miyori.';
  String get lockedSpace =>
      vi ? 'Không gian của hai ta đang khóa' : 'Your space is locked';
  String get unlockInstruction => vi
      ? 'Dùng phương thức mở khóa của thiết bị để tiếp tục.'
      : onPc
      ? 'Unlock with Windows Hello.'
      : 'Unlock with your phone’s screen lock.';
  String get authenticating => vi ? 'Đang xác thực…' : 'Authenticating…';
  String get unlock => vi ? 'Mở khóa Miyori' : 'Unlock Miyori';
  String get enableLock =>
      vi ? 'Bật khóa Miyori' : 'Turn on the Miyori app lock';
  String get disableLock =>
      vi ? 'Tắt khóa Miyori' : 'Turn off the Miyori app lock';
  String lockFailure(AppLockFailure failure) => switch (failure) {
    AppLockFailure.cancelled =>
      vi
          ? 'Phiên xác thực đã bị hủy hoặc không thành công.'
          : 'Authentication was cancelled or unsuccessful.',
    AppLockFailure.unavailable =>
      vi
          ? 'Hãy kiểm tra phương thức mở khóa trong phần cài đặt thiết bị.'
          : onPc
          ? 'Set up Windows Hello in Windows Settings › Accounts › Sign-in options, then try again.'
          : 'Use your phone’s screen lock to authenticate. Check device settings if authentication is unavailable.',
    AppLockFailure.unexpected =>
      vi
          ? 'Miyori chưa thể xác thực. Hãy thử lại.'
          : 'Miyori could not complete authentication. Try again.',
  };
}

extension MiyoriLabel on BuildContext {
  String miyoriLabel(String english) => MiyoriStrings.of(this).label(english);

  /// A title or tag as the person knows it: the names a recording gets when
  /// none was typed are stored in English, anything typed stays as typed.
  String miyoriTitle(String title) =>
      title == voiceNoteTitle || title == voiceDiaryTitle
      ? miyoriLabel(title)
      : title;
}

class LocalizedText extends StatelessWidget {
  const LocalizedText(this.english, {super.key, this.style});
  final String english;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(context.miyoriLabel(english), style: style);
}
