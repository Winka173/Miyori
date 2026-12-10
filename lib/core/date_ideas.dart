/// The bundled, bilingual Date Planner catalog and the date idea record rules.
///
/// Every catalog idea has a stable string [DateIdea.id]. Favorites, the
/// device Date Jar (`dateJar` preference), Calendar and Bucket List links
/// (`dateIdeaSource: date-idea/<id>`) and shared Date Jar picks reference
/// these ids, so never rename or remove one. Append new ideas instead.
library;

import 'domain.dart';

/// A custom date idea written by the user. Private by default; a shared one
/// can be published to the couple's cloud plans.
const dateIdeaKind = 'date_idea';

/// One idea placed in the couple's shared Date Jar.
const dateJarKind = 'date_jar';

enum DateCategory {
  atHome('At home'),
  outdoors('Outdoors'),
  food('Food'),
  creative('Creative'),
  free('Budget-free'),
  longDistance('Long distance'),
  rainyDay('Rainy day'),
  adventure('Adventure'),
  seasonal('Seasonal');

  const DateCategory(this.label);

  /// English UI label and stored value. Vietnamese lives in `vi_labels.dart`.
  final String label;

  static DateCategory? fromLabel(Object? label) =>
      values.where((item) => item.label == label).firstOrNull;
}

enum DateCost {
  free('Free'),
  small('Small budget'),
  flexible('Flexible budget');

  const DateCost(this.label);
  final String label;

  static DateCost? fromLabel(Object? label) =>
      values.where((item) => item.label == label).firstOrNull;
}

enum DateLength {
  short('Under an hour'),
  medium('One to two hours'),
  halfDay('Half a day'),
  fullDay('A full day');

  const DateLength(this.label);
  final String label;

  static DateLength? fromLabel(Object? label) =>
      values.where((item) => item.label == label).firstOrNull;
}

/// Older custom ideas (before the catalog expansion) stored these fields.
/// They stay valid and are mapped onto categories by [customDateIdeaTags].
const legacyDateSettings = ['At home', 'Outdoors', 'Indoors', 'Long distance'];
const legacyDateInterests = [
  'Food',
  'Creative',
  'Explore',
  'Rest',
  'Conversation',
];
const legacyDateWeather = ['Any weather', 'Dry weather', 'Rainy day'];

class DateIdea {
  const DateIdea(
    this.id,
    this._categories,
    this.cost,
    this.length,
    this.en,
    this.enNotes,
    this.vi,
    this.viNotes, {
    this.priceVi = '',
  });

  final String id;
  final List<DateCategory> _categories;
  final DateCost cost;
  final DateLength length;
  final String en, enNotes, vi, viNotes;

  /// An optional price hint in đồng, shown only in Vietnamese.
  final String priceVi;

  /// Budget-free is derived from the cost so the two filters always agree.
  Set<DateCategory> get categories => {
    ..._categories,
    if (cost == DateCost.free) DateCategory.free,
  };

  String title(bool vi) => vi ? this.vi : en;
  String notes(bool vi) => vi ? viNotes : enNotes;
}

/// Category, cost and duration for a custom idea, with legacy fields mapped.
({Set<DateCategory> categories, DateCost cost, DateLength length})
customDateIdeaTags(Json data) {
  final cost = DateCost.fromLabel(data['budget']) ?? DateCost.free;
  final categories = <DateCategory>{
    ?DateCategory.fromLabel(data['category']),
    if (data['setting'] == 'At home') DateCategory.atHome,
    if (data['setting'] == 'Outdoors') DateCategory.outdoors,
    if (data['setting'] == 'Long distance') DateCategory.longDistance,
    if (data['interest'] == 'Food') DateCategory.food,
    if (data['interest'] == 'Creative') DateCategory.creative,
    if (data['interest'] == 'Explore') DateCategory.adventure,
    if (data['weather'] == 'Rainy day') DateCategory.rainyDay,
    if (cost == DateCost.free) DateCategory.free,
  };
  return (
    categories: categories,
    cost: cost,
    length: DateLength.fromLabel(data['duration']) ?? DateLength.short,
  );
}

bool _text(Object? value, int max, {bool required = false}) =>
    value is String &&
    value.runes.length <= max &&
    (!required || value.trim().isNotEmpty);

bool _choice(Object? value, Iterable<String> options) =>
    value is String && options.contains(value);

/// A custom date idea, as saved locally and as published to cloud plans.
bool validDateIdea(Json data) {
  for (final MapEntry(:key, :value) in data.entries) {
    final ok = switch (key) {
      'title' => _text(value, 170, required: true),
      'body' => _text(value, 2000),
      'cost' => _text(value, 60),
      'category' => _choice(value, DateCategory.values.map((c) => c.label)),
      'budget' => _choice(value, DateCost.values.map((c) => c.label)),
      'duration' => _choice(value, DateLength.values.map((c) => c.label)),
      'setting' => _choice(value, legacyDateSettings),
      'interest' => _choice(value, legacyDateInterests),
      'weather' => _choice(value, legacyDateWeather),
      _ => false,
    };
    if (!ok) return false;
  }
  return data.containsKey('title');
}

final _catalogId = RegExp(r'^[a-z][a-z0-9-]{0,39}$');
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// A shared Date Jar pick: `idea` is a catalog id or a custom idea's UUID,
/// and `title` is the idea's title when it was added (shown if the partner
/// does not have that custom idea).
bool validDateJarPick(Json data) {
  final idea = data['idea'];
  return data.length == 2 &&
      _text(data['title'], 170, required: true) &&
      idea is String &&
      (_catalogId.hasMatch(idea) || _uuid.hasMatch(idea));
}

DateIdea? catalogDateIdea(String id) =>
    dateIdeaCatalog.where((idea) => idea.id == id).firstOrNull;

const _home = DateCategory.atHome;
const _out = DateCategory.outdoors;
const _food = DateCategory.food;
const _craft = DateCategory.creative;
const _far = DateCategory.longDistance;
const _rain = DateCategory.rainyDay;
const _trip = DateCategory.adventure;
const _season = DateCategory.seasonal;
const _free = DateCost.free;
const _small = DateCost.small;
const _flex = DateCost.flexible;
const _short = DateLength.short;
const _medium = DateLength.medium;
const _half = DateLength.halfDay;
const _day = DateLength.fullDay;

const dateIdeaCatalog = <DateIdea>[
  // The original fourteen ideas keep their ids and order.
  DateIdea(
    'herbs',
    [_home, _craft],
    _small,
    _medium,
    'An herb garden for two',
    'Pick one herb each and reuse two jars as planters. Take a photo today so you can compare your leaves later.',
    'Vườn rau thơm của hai ta',
    'Mỗi người chọn một loại rau thơm rồi dùng lại hai lọ cũ làm chậu. Chụp một tấm hôm nay để sau này xem cây lớn đến đâu.',
    priceVi: '0–60.000 ₫',
  ),
  DateIdea(
    'pho',
    [_home, _food, _rain],
    _small,
    _short,
    'A phở toppings taste test',
    'Set out three toppings and take turns building one bowl for the other person.',
    'Hai tô phở, ba món thêm',
    'Bày ba món ăn kèm rồi lần lượt làm một tô phở cho người ấy.',
    priceVi: '80.000–160.000 ₫',
  ),
  DateIdea(
    'bookshop',
    [_craft, _rain],
    _small,
    _medium,
    'A bookshop dedication',
    'Choose a book the other person might like and write a short dedication on a separate bookmark.',
    'Lời đề tặng trong hiệu sách',
    'Chọn một cuốn sách người ấy có thể thích và viết một lời đề tặng lên thẻ đánh dấu trang.',
    priceVi: '60.000–250.000 ₫',
  ),
  DateIdea(
    'river',
    [_out],
    _free,
    _medium,
    'A riverside photo walk',
    'Pick a walkable stretch of river and take one close-up and one wide shot each. End with your favorite view.',
    'Đi dọc bờ sông chụp ảnh',
    'Chọn một đoạn bờ sông dễ đi bộ. Mỗi người chụp một ảnh cận cảnh và một ảnh toàn cảnh rồi cùng chọn góc yêu thích.',
  ),
  DateIdea(
    'market',
    [_out, _food],
    _small,
    _medium,
    'Market fruit picnic',
    'Pick a fruit neither of you has tried, ask how to cut it, and bring it to a park with tea.',
    'Dã ngoại với trái cây chợ',
    'Chọn một loại quả cả hai chưa từng ăn, hỏi cách gọt rồi đem ra công viên cùng một bình trà.',
    priceVi: '40.000–120.000 ₫',
  ),
  DateIdea(
    'postcard',
    [_far, _craft],
    _free,
    _short,
    'Write a postcard from today',
    'Write three lines about the day and a tiny drawing in the corner. Read your notes to each other on a call.',
    'Bưu thiếp từ hôm nay',
    'Viết ba dòng về ngày hôm nay, vẽ một hình nhỏ ở góc rồi gọi điện đọc cho nhau nghe.',
  ),
  DateIdea(
    'quiet',
    [_home, _food],
    _small,
    _short,
    'An unhurried breakfast',
    'Pick a breakfast together the evening before. Put phones away while you eat and ask what would make this week easier.',
    'Bữa sáng thong thả',
    'Chọn món từ tối hôm trước. Cất điện thoại trong lúc ăn và hỏi điều gì sẽ làm tuần này nhẹ nhàng hơn.',
    priceVi: '40.000–100.000 ₫',
  ),
  DateIdea(
    'dishes',
    [_home, _food, _rain],
    _small,
    _medium,
    'Cook from your childhood',
    'Choose one childhood dish and tell the other person where you used to eat it while it cooks.',
    'Nấu một món tuổi thơ',
    'Chọn một món hồi nhỏ và kể cho người ấy nghe bạn thường ăn món đó ở đâu trong lúc cả hai nấu.',
    priceVi: '100.000–220.000 ₫',
  ),
  DateIdea(
    'museum',
    [_trip, _rain],
    _flex,
    _half,
    'A slow museum afternoon',
    'Pick one room at a local museum. Take turns choosing an object and telling the other person what caught your eye.',
    'Chiều chậm trong bảo tàng',
    'Chọn một phòng ở bảo tàng gần nhà. Lần lượt chọn một hiện vật và kể vì sao nó khiến bạn dừng chân.',
  ),
  DateIdea(
    'skyline',
    [_out],
    _free,
    _short,
    'Follow the evening light',
    'Take a short walk around your neighborhood at dusk. Each person chooses a place to stop and notice the light.',
    'Đi dạo theo ánh chiều',
    'Đi bộ quanh khu mình ở lúc chạng vạng. Mỗi người chọn một chỗ dừng lại ngắm ánh sáng.',
  ),
  DateIdea(
    'playlist',
    [_far],
    _free,
    _medium,
    'Three songs and a story',
    'Choose three tracks, listen separately, then call to share one memory each song brings back.',
    'Ba bài nhạc, ba câu chuyện',
    'Chọn ba bài, nghe ở nơi mình đang ở rồi gọi cho nhau kể một kỷ niệm gắn với mỗi bài.',
  ),
  DateIdea(
    'hands',
    [_home, _craft, _rain],
    _free,
    _medium,
    'Make a frame by hand',
    'Use leftover card or paper for two small frames. Pick one photo to keep in each frame.',
    'Tự tay làm khung ảnh',
    'Dùng giấy cứng còn thừa làm hai khung ảnh nhỏ. Cùng chọn một tấm ảnh cho mỗi khung.',
    priceVi: '0–50.000 ₫',
  ),
  DateIdea(
    'break',
    [_food, _rain],
    _small,
    _medium,
    'A no-rush café visit',
    'Order a favorite drink and take a notebook. Write down places you have shared and choose one you would like to revisit.',
    'Ngồi cà phê không vội',
    'Gọi món mình thích và mang một cuốn sổ. Ghi lại những nơi hai ta từng đến rồi chọn một nơi muốn quay lại.',
    priceVi: '70.000–180.000 ₫',
  ),
  DateIdea(
    'recipe',
    [_far, _food],
    _small,
    _medium,
    'Make the same meal from afar',
    'Choose a simple recipe, agree on a time and eat the finished meals together over a call.',
    'Cùng nấu một món khi ở xa',
    'Chọn một công thức đơn giản, hẹn giờ rồi gọi cho nhau khi cả hai đã nấu xong.',
  ),
  // At home.
  DateIdea(
    'blanket-fort',
    [_home, _rain],
    _free,
    _medium,
    'Build a blanket fort',
    'Drape blankets over chairs, bring in pillows and fairy lights, and read aloud to each other inside.',
    'Dựng lều chăn',
    'Phủ chăn lên ghế, mang gối và đèn nháy vào rồi đọc to cho nhau nghe bên trong.',
  ),
  DateIdea(
    'puzzle-night',
    [_home, _rain],
    _small,
    _medium,
    'A jigsaw and tea night',
    'Pick a 500-piece puzzle, brew a pot of tea and see how far you get before bedtime.',
    'Tối ghép hình và trà',
    'Chọn một bộ ghép hình 500 mảnh, pha một ấm trà và xem hai bạn ghép được bao nhiêu trước giờ ngủ.',
  ),
  DateIdea(
    'home-spa',
    [_home],
    _small,
    _medium,
    'A home spa evening',
    'Warm towels, a face mask and slow music. Take turns giving a five-minute hand or shoulder massage.',
    'Buổi tối spa tại nhà',
    'Khăn ấm, mặt nạ và nhạc nhẹ. Lần lượt xoa bóp tay hoặc vai cho nhau năm phút.',
  ),
  DateIdea(
    'old-photos',
    [_home],
    _free,
    _short,
    'Old photo night',
    'Each choose ten old photos from your phones and tell the story behind every one.',
    'Tối xem ảnh cũ',
    'Mỗi người chọn mười tấm ảnh cũ trong điện thoại và kể câu chuyện phía sau từng tấm.',
  ),
  DateIdea(
    'kitchen-dance',
    [_home],
    _free,
    _short,
    'A kitchen dance party',
    'Each choose three songs, push the chairs aside and dance while dinner cooks.',
    'Nhảy trong bếp',
    'Mỗi người chọn ba bài, dẹp ghế sang một bên và nhảy trong lúc chờ cơm chín.',
  ),
  DateIdea(
    'board-games',
    [_home, _rain],
    _free,
    _medium,
    'A board game tournament',
    'Play best of three in a game you already own. The winner picks tomorrow’s dessert.',
    'Giải đấu cờ bàn',
    'Chơi ba ván một trò có sẵn trong nhà. Người thắng được chọn món tráng miệng ngày mai.',
  ),
  DateIdea(
    'new-corner',
    [_home],
    _free,
    _medium,
    'Refresh one corner',
    'Pick one corner of your home, rearrange it together and add one small thing you both love.',
    'Làm mới một góc nhà',
    'Chọn một góc trong nhà, cùng sắp xếp lại và thêm một món nhỏ cả hai cùng thích.',
  ),
  DateIdea(
    'jar-capsule',
    [_home, _craft],
    _free,
    _short,
    'A tiny time capsule',
    'Write a note each about this year, seal them in a jar and choose a date to open it.',
    'Hũ thư gửi tương lai',
    'Mỗi người viết một mảnh giấy về năm nay, cho vào lọ, đậy kín và chọn ngày cùng mở.',
  ),
  DateIdea(
    'bed-breakfast',
    [_home, _food],
    _small,
    _short,
    'Breakfast in bed',
    'Take turns: one person cooks, the other stays in bed. Swap roles next weekend.',
    'Bữa sáng trên giường',
    'Thay phiên nhau: một người nấu, người kia nằm chờ. Tuần sau đổi vai.',
  ),
  // Outdoors.
  DateIdea(
    'sunrise',
    [_out, _trip],
    _free,
    _medium,
    'Catch a sunrise',
    'Set an early alarm, bring a flask of something warm and find a spot facing east.',
    'Đón bình minh',
    'Đặt báo thức sớm, mang theo bình đồ uống nóng và tìm một chỗ nhìn về hướng đông.',
  ),
  DateIdea(
    'small-bites',
    [_out, _food],
    _small,
    _medium,
    'A picnic of small bites',
    'Each bring three small foods the other has never tried and share them on a blanket in the park.',
    'Dã ngoại với món nhỏ',
    'Mỗi người mang ba món nhỏ người kia chưa từng thử và cùng ăn trên tấm thảm trong công viên.',
  ),
  DateIdea(
    'stargazing',
    [_out],
    _free,
    _medium,
    'Stargazing with a sky map',
    'Find a dark spot, lie on a mat and use a sky map app to name three stars or planets.',
    'Ngắm sao',
    'Tìm một chỗ ít đèn, nằm trên tấm thảm và dùng ứng dụng bản đồ sao để gọi tên ba ngôi sao hoặc hành tinh.',
  ),
  DateIdea(
    'bike-loop',
    [_out, _trip],
    _small,
    _half,
    'A slow bike ride',
    'Rent or borrow two bikes, choose a flat loop and stop for a drink halfway.',
    'Đạp xe thong thả',
    'Thuê hoặc mượn hai chiếc xe đạp, chọn một vòng đường bằng phẳng và dừng giữa chừng uống nước.',
  ),
  DateIdea(
    'plant-names',
    [_out],
    _free,
    _medium,
    'A garden of names',
    'Visit a garden or park and each pick a plant whose name you will look up and remember.',
    'Khu vườn của những cái tên',
    'Đến một khu vườn hoặc công viên, mỗi người chọn một loài cây để tra tên và ghi nhớ.',
  ),
  DateIdea(
    'kite',
    [_out],
    _small,
    _medium,
    'Fly a kite',
    'Buy or make a simple kite and find an open field on a breezy afternoon.',
    'Thả diều',
    'Mua hoặc tự làm một con diều đơn giản và tìm bãi đất trống vào một chiều có gió.',
  ),
  DateIdea(
    'local-tourists',
    [_out],
    _free,
    _medium,
    'Tourists in your own neighborhood',
    'Walk your area as if visiting for the first time and photograph five details you never noticed.',
    'Làm du khách ngay khu mình ở',
    'Đi bộ quanh khu nhà như thể lần đầu ghé thăm và chụp năm chi tiết trước giờ chưa để ý.',
  ),
  DateIdea(
    'corner-questions',
    [_out],
    _free,
    _short,
    'A question at every corner',
    'On a long walk, take turns asking one meaningful question at every street corner.',
    'Mỗi góc phố một câu hỏi',
    'Trong một buổi đi bộ dài, lần lượt hỏi nhau một câu thật ý nghĩa ở mỗi góc phố.',
  ),
  // Food.
  DateIdea(
    'street-food',
    [_food, _trip],
    _small,
    _medium,
    'A street food crawl',
    'Pick one street and share one small dish at three different stalls. Rate each one together.',
    'Đi ăn vặt một con phố',
    'Chọn một con phố và cùng chia một món nhỏ ở ba hàng khác nhau. Cùng chấm điểm từng món.',
  ),
  DateIdea(
    'dumplings',
    [_food, _home, _rain],
    _small,
    _medium,
    'Fold dumplings together',
    'Make one filling, fold them side by side and see whose shapes hold up in the pot.',
    'Cùng gói bánh',
    'Làm một mẻ nhân, ngồi cạnh nhau gói bánh và xem bánh của ai giữ dáng khi luộc.',
  ),
  DateIdea(
    'blind-taste',
    [_food, _home],
    _small,
    _short,
    'A blindfold taste test',
    'Take turns tasting five snacks with your eyes closed and guessing what they are.',
    'Bịt mắt đoán món',
    'Lần lượt nhắm mắt nếm năm món ăn vặt và đoán xem đó là gì.',
  ),
  DateIdea(
    'dessert-hunt',
    [_food],
    _small,
    _medium,
    'A dessert hunt',
    'Share three desserts from three places in one evening and crown a winner.',
    'Săn món tráng miệng',
    'Cùng ăn ba món tráng miệng ở ba nơi trong một buổi tối và chọn ra món thắng cuộc.',
  ),
  DateIdea(
    'cook-off',
    [_food, _home],
    _small,
    _medium,
    'A friendly cook-off',
    'Pick one ingredient and each make a small dish with it. Swap plates and give kind reviews.',
    'Thi nấu ăn thân thiện',
    'Chọn một nguyên liệu và mỗi người làm một món nhỏ từ nó. Đổi đĩa cho nhau và nhận xét thật dễ thương.',
  ),
  DateIdea(
    'brew-tasting',
    [_food, _home],
    _small,
    _short,
    'Coffee or tea tasting',
    'Brew two kinds side by side, taste them slowly and write one word for each.',
    'Nếm thử cà phê hoặc trà',
    'Pha hai loại đặt cạnh nhau, nếm thật chậm và ghi một từ để tả mỗi loại.',
  ),
  DateIdea(
    'night-market',
    [_food, _out],
    _small,
    _medium,
    'A night market wander',
    'Set a small budget each and find one thing to eat and one tiny gift for the other.',
    'Dạo chợ đêm',
    'Mỗi người đặt một khoản nhỏ, tìm một món để ăn và một món quà tí hon cho người kia.',
  ),
  // Creative.
  DateIdea(
    'portraits',
    [_craft, _home],
    _small,
    _medium,
    'Paint each other’s portraits',
    'Sit across from each other for twenty minutes and paint or sketch. No peeking until both are done.',
    'Vẽ chân dung nhau',
    'Ngồi đối diện nhau hai mươi phút để vẽ. Không được nhìn trộm cho đến khi cả hai vẽ xong.',
  ),
  DateIdea(
    'comic',
    [_craft],
    _free,
    _short,
    'A four-panel comic of us',
    'Draw a four-panel comic about a small moment you shared this month. Stick figures count.',
    'Truyện tranh bốn khung về hai ta',
    'Vẽ một truyện tranh bốn khung về một khoảnh khắc nhỏ trong tháng này. Vẽ người que cũng được.',
  ),
  DateIdea(
    'pottery',
    [_craft, _trip],
    _flex,
    _half,
    'A pottery class',
    'Book a beginner class and make one cup each. Swap them when they come out of the kiln.',
    'Lớp làm gốm',
    'Đăng ký một lớp cho người mới và mỗi người nặn một chiếc cốc. Khi nung xong thì đổi cốc cho nhau.',
  ),
  DateIdea(
    'love-lyrics',
    [_craft],
    _free,
    _short,
    'Rewrite a love song',
    'Pick a song you both know and rewrite one verse about your own story.',
    'Viết lại lời một bài hát',
    'Chọn một bài cả hai cùng thuộc và viết lại một đoạn kể về câu chuyện của hai bạn.',
  ),
  DateIdea(
    'one-color',
    [_craft, _out],
    _free,
    _medium,
    'A one-color photo challenge',
    'Choose a color and each photograph ten things in that color. Make a small collage afterwards.',
    'Thử thách chụp ảnh một màu',
    'Chọn một màu và mỗi người chụp mười thứ mang màu đó. Sau đó ghép thành một tấm ảnh nhỏ.',
  ),
  DateIdea(
    'scrapbook',
    [_craft, _home, _rain],
    _small,
    _medium,
    'Make a scrapbook page',
    'Print a few photos, add tickets or receipts you kept and fill one page together.',
    'Làm một trang sổ lưu niệm',
    'In vài tấm ảnh, thêm vé hay hóa đơn còn giữ và cùng trang trí một trang sổ.',
  ),
  DateIdea(
    'candles',
    [_craft, _home],
    _small,
    _medium,
    'Pour your own candles',
    'Melt wax, choose a scent together and pour two candles for nights at home.',
    'Làm nến thơm',
    'Đun chảy sáp, cùng chọn mùi hương và đổ hai cây nến cho những buổi tối ở nhà.',
  ),
  // Long distance.
  DateIdea(
    'synced-film',
    [_far],
    _free,
    _medium,
    'A synced movie night',
    'Start the same film at the same second, keep a call open and pause for snack breaks.',
    'Xem phim cùng lúc',
    'Bật cùng một bộ phim đúng một giây, giữ cuộc gọi và tạm dừng để đi lấy đồ ăn vặt.',
  ),
  DateIdea(
    'virtual-museum',
    [_far, _trip],
    _free,
    _short,
    'A virtual museum tour',
    'Open an online museum tour together and take turns choosing which room to enter.',
    'Tham quan bảo tàng trực tuyến',
    'Cùng mở một chuyến tham quan bảo tàng trực tuyến và lần lượt chọn phòng để vào.',
  ),
  DateIdea(
    'posted-letter',
    [_far, _craft],
    _small,
    _short,
    'Send a letter by post',
    'Write a handwritten letter, add a pressed flower or a sticker and post it today.',
    'Gửi thư tay qua bưu điện',
    'Viết một lá thư tay, kẹp thêm một bông hoa ép hoặc một miếng dán rồi gửi đi ngay hôm nay.',
  ),
  DateIdea(
    'walk-apart',
    [_far, _out],
    _free,
    _short,
    'Walk together, apart',
    'Go for a walk at the same time on a call and describe the most interesting thing you each see.',
    'Đi dạo cùng nhau từ xa',
    'Cùng ra ngoài đi dạo một lúc qua cuộc gọi và kể cho nhau điều thú vị nhất mỗi người nhìn thấy.',
  ),
  DateIdea(
    'online-game',
    [_far],
    _free,
    _short,
    'Play an online game together',
    'Choose a free two-player puzzle or word game and play three rounds over a call.',
    'Chơi game trực tuyến cùng nhau',
    'Chọn một trò giải đố hoặc trò chơi chữ miễn phí cho hai người và chơi ba ván qua cuộc gọi.',
  ),
  DateIdea(
    'snack-delivery',
    [_far, _food],
    _small,
    _short,
    'Order each other a snack',
    'Without telling, order a small snack delivered to the other person’s door.',
    'Đặt đồ ăn cho nhau',
    'Không báo trước, đặt một món ăn vặt nhỏ giao đến tận cửa người kia.',
  ),
  DateIdea(
    'next-visit',
    [_far],
    _free,
    _short,
    'Plan the next visit',
    'Open a shared note and list three things you will do the next time you are in the same city.',
    'Lên kế hoạch lần gặp tới',
    'Mở một ghi chú chung và liệt kê ba điều sẽ làm khi lần tới ở cùng thành phố.',
  ),
  DateIdea(
    'bedtime-chapter',
    [_far, _rain],
    _free,
    _short,
    'Read a chapter aloud',
    'Pick a short book and read one chapter to each other before sleep every night this week.',
    'Đọc to một chương sách',
    'Chọn một cuốn sách ngắn và đọc cho nhau nghe một chương trước giờ ngủ mỗi tối trong tuần này.',
  ),
  // Rainy day.
  DateIdea(
    'film-marathon',
    [_rain, _home],
    _free,
    _half,
    'A rainy film marathon',
    'Choose a theme, pick two films each and build a snack tray before pressing play.',
    'Chạy phim ngày mưa',
    'Chọn một chủ đề, mỗi người chọn hai bộ phim và chuẩn bị khay đồ ăn trước khi bấm chiếu.',
  ),
  DateIdea(
    'one-umbrella',
    [_rain, _out],
    _free,
    _short,
    'A walk under one umbrella',
    'Share one umbrella on a gentle rainy evening and stop for something warm to drink.',
    'Đi dạo dưới một chiếc ô',
    'Che chung một chiếc ô vào một tối mưa nhẹ và ghé đâu đó uống chút gì ấm.',
  ),
  DateIdea(
    'rain-letters',
    [_rain, _craft],
    _free,
    _short,
    'Letters to the sound of rain',
    'Sit by the window and write each other a short note about a favorite rainy memory.',
    'Viết thư nghe mưa',
    'Ngồi bên cửa sổ và viết cho nhau một mẩu thư ngắn về một kỷ niệm ngày mưa yêu thích.',
  ),
  DateIdea(
    'warm-bake',
    [_rain, _food, _home],
    _small,
    _medium,
    'Bake something warm',
    'Bake banana bread or simple cookies and eat the first piece while it is still warm.',
    'Nướng bánh ngày mưa',
    'Nướng bánh chuối hoặc bánh quy đơn giản và ăn miếng đầu tiên khi bánh còn ấm.',
  ),
  DateIdea(
    'climbing-gym',
    [_rain, _trip],
    _flex,
    _medium,
    'Indoor climbing',
    'Try a beginner session at a climbing gym and cheer each other up the easiest wall.',
    'Leo núi trong nhà',
    'Thử một buổi cho người mới ở phòng leo núi và cổ vũ nhau leo bức tường dễ nhất.',
  ),
  // Adventure.
  DateIdea(
    'day-trip',
    [_trip],
    _flex,
    _day,
    'A day trip to a nearby town',
    'Take a bus or train to a town within two hours and decide everything else when you arrive.',
    'Chuyến đi trong ngày',
    'Đi xe buýt hoặc tàu đến một thị trấn trong vòng hai giờ và quyết định mọi thứ khác khi đến nơi.',
  ),
  DateIdea(
    'easy-hike',
    [_trip, _out],
    _free,
    _half,
    'An easy hike',
    'Choose a well-marked trail, pack water and snacks and take a photo at the highest point.',
    'Leo núi nhẹ nhàng',
    'Chọn một cung đường có biển chỉ dẫn rõ ràng, mang nước và đồ ăn nhẹ, chụp một tấm ở điểm cao nhất.',
  ),
  DateIdea(
    'new-bus',
    [_trip],
    _small,
    _half,
    'Ride an unfamiliar bus route',
    'Take a bus line you have never used, get off where something catches your eye and explore.',
    'Đi một tuyến xe buýt lạ',
    'Lên một tuyến xe buýt chưa từng đi, xuống ở chỗ nào thấy thú vị rồi cùng khám phá.',
  ),
  DateIdea(
    'paddle',
    [_trip, _out],
    _flex,
    _half,
    'Paddle together',
    'Rent a two-person kayak or pedal boat and find a quiet spot on the water.',
    'Cùng chèo thuyền',
    'Thuê một chiếc thuyền kayak đôi hoặc thuyền đạp vịt và tìm một góc yên tĩnh trên mặt nước.',
  ),
  DateIdea(
    'one-class',
    [_trip, _craft],
    _flex,
    _medium,
    'Try a one-time class',
    'Sign up for a beginner class neither of you has tried, such as dance, cooking or calligraphy.',
    'Thử một lớp học một buổi',
    'Đăng ký một lớp cơ bản mà cả hai chưa từng thử, như khiêu vũ, nấu ăn hay thư pháp.',
  ),
  DateIdea(
    'camping',
    [_trip, _out],
    _flex,
    _day,
    'A night of camping',
    'Book a simple campsite, cook one meal on a camping stove and count the stars before sleeping.',
    'Một đêm cắm trại',
    'Đặt một chỗ cắm trại đơn giản, nấu một bữa bằng bếp dã ngoại và đếm sao trước khi ngủ.',
  ),
  DateIdea(
    'volunteer',
    [_trip],
    _free,
    _half,
    'Volunteer together',
    'Spend a morning helping at a local animal shelter, clean-up or community kitchen.',
    'Cùng đi tình nguyện',
    'Dành một buổi sáng giúp đỡ ở trạm cứu hộ động vật, buổi dọn rác hay bếp ăn cộng đồng gần nhà.',
  ),
  // Seasonal.
  DateIdea(
    'tet-flowers',
    [_season, _out],
    _small,
    _medium,
    'A flower market before Tết',
    'Walk a flower market in the last days of the lunar year and choose one small plant for home.',
    'Dạo chợ hoa ngày Tết',
    'Đi chợ hoa những ngày cuối năm âm lịch và chọn một chậu cây nhỏ mang về nhà.',
  ),
  DateIdea(
    'lanterns',
    [_season, _craft],
    _small,
    _medium,
    'A Mid-Autumn lantern evening',
    'Make or buy two lanterns, share a mooncake and walk together under the full moon.',
    'Tối rước đèn Trung thu',
    'Làm hoặc mua hai chiếc đèn lồng, chia nhau một chiếc bánh trung thu và cùng dạo dưới trăng rằm.',
  ),
  DateIdea(
    'season-fruit',
    [_season, _food],
    _small,
    _short,
    'Taste the season’s fruit',
    'Buy one fruit that is only in season now and try it three ways: fresh, in a drink and in a dessert.',
    'Nếm trái cây theo mùa',
    'Mua một loại quả chỉ có vào mùa này và thử ba cách: ăn tươi, làm nước và làm món tráng miệng.',
  ),
  DateIdea(
    'year-review',
    [_season, _home],
    _free,
    _medium,
    'A year-end look back',
    'At the end of the year, list twelve favorite moments together, one for each month.',
    'Nhìn lại cuối năm',
    'Vào cuối năm, cùng liệt kê mười hai khoảnh khắc yêu thích, mỗi tháng một khoảnh khắc.',
  ),
  DateIdea(
    'first-chill',
    [_season, _out],
    _free,
    _short,
    'A first cold-day walk',
    'On the first chilly day of the season, wrap up warm and share a hot drink outdoors.',
    'Dạo phố ngày đầu lạnh',
    'Vào ngày se lạnh đầu tiên của mùa, mặc thật ấm và cùng uống một cốc nóng ngoài trời.',
  ),
  DateIdea(
    'festive-lights',
    [_season, _out],
    _free,
    _medium,
    'A holiday lights walk',
    'Find the streets with the brightest decorations and pick a favorite window together.',
    'Dạo phố ngắm đèn lễ hội',
    'Tìm những con phố trang trí rực rỡ nhất và cùng chọn ô cửa sổ đẹp nhất.',
  ),
  DateIdea(
    'first-date-again',
    [_season],
    _flex,
    _half,
    'Recreate your first date',
    'On an anniversary, go back to where you first met or recreate that day at home.',
    'Tái hiện buổi hẹn đầu',
    'Vào ngày kỷ niệm, quay lại nơi hai bạn gặp nhau lần đầu hoặc tái hiện ngày ấy ngay tại nhà.',
  ),
  // More budget-free ideas.
  DateIdea(
    'library',
    [_rain],
    _free,
    _medium,
    'A library date',
    'At a public library, each pick a book for the other and read the first pages side by side.',
    'Hẹn hò ở thư viện',
    'Ở thư viện công cộng, mỗi người chọn một cuốn sách cho người kia và đọc vài trang đầu bên nhau.',
  ),
  DateIdea(
    'dream-board',
    [_home, _craft],
    _free,
    _medium,
    'A shared dream board',
    'Cut pictures from old magazines and build one board of places and plans for the year ahead.',
    'Bảng ước mơ chung',
    'Cắt hình từ tạp chí cũ và ghép một tấm bảng về những nơi muốn đến và dự định cho năm tới.',
  ),
  DateIdea(
    'gratitude-swap',
    [_home],
    _free,
    _short,
    'Three thank-yous',
    'Sit facing each other and take turns saying three specific things you are grateful for in the other person.',
    'Ba lời cảm ơn',
    'Ngồi đối diện nhau và lần lượt nói ba điều cụ thể mà bạn biết ơn ở người kia.',
  ),
];
