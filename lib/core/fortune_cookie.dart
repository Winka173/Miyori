import 'domain.dart';

typedef Fortune = ({String id, String en, String vi});

const fortunes = <Fortune>[
  (
    id: 'morning',
    en: 'What ordinary morning would you gladly repeat together?',
    vi: 'Có buổi sáng bình thường nào hai ta muốn sống lại một lần nữa?',
  ),
  (
    id: 'cup',
    en: 'Leave a favourite cup out for the other person tomorrow.',
    vi: 'Ngày mai, để sẵn chiếc cốc người ấy thích ở chỗ dễ thấy.',
  ),
  (
    id: 'return',
    en: 'Take turns naming a place that feels like coming home.',
    vi: 'Mỗi người kể về một nơi khiến mình có cảm giác như được trở về nhà.',
  ),
  (
    id: 'laugh',
    en: 'Tell each other about a moment you still laugh about.',
    vi: 'Kể cho nhau nghe một chuyện mà nhắc lại vẫn thấy buồn cười.',
  ),
  (
    id: 'notice',
    en: 'Think of something your partner does that quietly makes your day easier.',
    vi: 'Nghĩ về một việc nhỏ người ấy làm khiến ngày của mình nhẹ nhàng hơn.',
  ),
  (
    id: 'ten',
    en: 'If you had ten peaceful minutes together, how would you spend them?',
    vi: 'Nếu có mười phút thật yên bên nhau, hai ta muốn làm gì?',
  ),
  (
    id: 'rain',
    en: 'Plan a small way to make the next rainy day feel cosy.',
    vi: 'Nghĩ một việc nhỏ để ngày mưa tới thêm ấm áp.',
  ),
  (
    id: 'song',
    en: 'Share a song that reminds you of a place you visited together.',
    vi: 'Gửi một bài hát gợi nhớ đến nơi hai ta từng ghé.',
  ),
  (
    id: 'team',
    en: 'When did you feel like the two of you made a good team?',
    vi: 'Khi nào hai ta cảm thấy mình phối hợp thật ăn ý?',
  ),
  (
    id: 'gift',
    en: 'What small gift would say “I remembered” without needing a special occasion?',
    vi: 'Món quà nhỏ nào nói được “mình vẫn nhớ” ngay cả khi chẳng có dịp gì?',
  ),
  (
    id: 'rest',
    en: 'Ask what would make it easier for your partner to take a proper break.',
    vi: 'Hỏi xem điều gì sẽ giúp người ấy có một quãng nghỉ thật sự.',
  ),
  (
    id: 'photo',
    en: 'Pick a favourite photo and tell the story just outside its frame.',
    vi: 'Chọn một tấm ảnh yêu thích và kể chuyện xảy ra ngoài khung hình.',
  ),
  (
    id: 'hobby',
    en: 'Invite your partner to show you a small part of a hobby they enjoy.',
    vi: 'Rủ người ấy chỉ cho mình một phần nhỏ trong sở thích của họ.',
  ),
  (
    id: 'wait',
    en: 'What helps you feel close when plans have to wait?',
    vi: 'Điều gì giữ hai ta gần nhau khi kế hoạch phải lùi lại?',
  ),
  (
    id: 'kind',
    en: 'Name one kind thing you can do for each other this week.',
    vi: 'Mỗi người nghĩ một việc tử tế có thể làm cho người ấy trong tuần này.',
  ),
  (
    id: 'walk',
    en: 'On your next walk, each pick something the other person might miss.',
    vi: 'Lần tới đi dạo, mỗi người chỉ cho nhau một điều nhỏ dễ bỏ qua.',
  ),
];

Fortune fortuneForDay(DateTime date) {
  final index = civil(date).difference(DateTime.utc(2026, 1, 1)).inDays;
  return fortunes[index % fortunes.length];
}

Fortune? fortuneWithId(Object? id) =>
    fortunes.where((item) => item.id == id).firstOrNull;

Fortune nextFortune(DateTime date, Object? previous) {
  final last = fortunes.indexWhere((item) => item.id == previous);
  if (last >= 0) return fortunes[(last + 1) % fortunes.length];
  final daily = fortunes.indexOf(fortuneForDay(date));
  return fortunes[(daily + 1) % fortunes.length];
}
