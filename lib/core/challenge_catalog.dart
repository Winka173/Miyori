part of 'challenges.dart';

typedef _S = ChallengeStep;
const _journal = ChallengeLink.journal;
const _question = ChallengeLink.question;
const _calendar = ChallengeLink.calendar;

/// Original, optional activities. Append new templates at the end.
const challengeCatalog = <ChallengeTemplate>[
  ChallengeTemplate(
    id: 'gratitude-7',
    type: ChallengeType.challenge,
    titleEn: '7 days of gratitude',
    titleVi: '7 ngày biết ơn',
    summaryEn: 'One small thank-you a day for the person next to you.',
    summaryVi: 'Mỗi ngày một lời cảm ơn nhỏ dành cho người bên cạnh.',
    steps: [
      _S(
        'Thank them for one ordinary thing they did today.',
        'Cảm ơn người ấy vì một việc bình thường họ đã làm hôm nay.',
      ),
      _S(
        'Write down three things about them you are grateful for.',
        'Ghi lại ba điều ở người ấy mà bạn thấy biết ơn.',
        link: _journal,
      ),
      _S(
        'Tell them about a moment this year when they made things easier.',
        'Kể cho người ấy nghe một lần trong năm nay họ đã giúp mọi chuyện nhẹ nhàng hơn.',
      ),
      _S(
        'Leave a short thank-you note somewhere they will find it.',
        'Để một mẩu giấy cảm ơn ở chỗ người ấy sẽ nhìn thấy.',
      ),
      _S(
        'Share one thing about your life together you never want to take for granted.',
        'Chia sẻ một điều trong cuộc sống chung mà bạn không bao giờ muốn xem là hiển nhiên.',
      ),
      _S(
        'Thank them for something they did for someone else.',
        'Cảm ơn người ấy vì một việc họ đã làm cho người khác.',
      ),
      _S(
        'Look back at the week and say which thank-you meant the most.',
        'Nhìn lại cả tuần và nói lời cảm ơn nào khiến bạn nhớ nhất.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'kindness-7',
    type: ChallengeType.challenge,
    titleEn: 'A week of small kindnesses',
    titleVi: 'Một tuần tử tế nho nhỏ',
    summaryEn: 'Seven quiet gestures, no big plans needed.',
    summaryVi: 'Bảy cử chỉ nhẹ nhàng, không cần kế hoạch lớn.',
    steps: [
      _S(
        'Make or bring them a drink without being asked.',
        'Pha hoặc mang cho người ấy một ly nước mà không cần đợi nhờ.',
      ),
      _S(
        'Take over one chore they usually do.',
        'Làm thay một việc nhà người ấy hay làm.',
      ),
      _S(
        'Send a message in the middle of the day just to say hi.',
        'Nhắn một tin giữa ngày chỉ để hỏi thăm.',
      ),
      _S(
        'Save them the last piece of something they like.',
        'Để dành cho người ấy miếng cuối của món họ thích.',
      ),
      _S(
        'Offer a ten-minute shoulder rub or a long hug.',
        'Xoa vai mười phút hoặc ôm thật lâu.',
      ),
      _S(
        'Plan something tiny they will enjoy tomorrow.',
        'Chuẩn bị một điều nho nhỏ để ngày mai người ấy vui.',
      ),
      _S(
        'Ask which gesture this week felt the nicest.',
        'Hỏi người ấy cử chỉ nào trong tuần làm họ thấy dễ chịu nhất.',
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'listening-7',
    type: ChallengeType.challenge,
    titleEn: '7 days of listening',
    titleVi: '7 ngày lắng nghe',
    summaryEn: 'Practise hearing each other without rushing to answer.',
    summaryVi: 'Tập nghe nhau mà không vội trả lời.',
    steps: [
      _S(
        'Ask about their day and only ask follow-up questions.',
        'Hỏi về ngày của người ấy và chỉ hỏi thêm, không chen ý mình.',
      ),
      _S(
        'Repeat back one thing they said before you reply.',
        'Nhắc lại một điều người ấy vừa nói trước khi đáp lời.',
      ),
      _S(
        'Answer today’s question and listen to their answer first.',
        'Trả lời câu hỏi hôm nay và nghe câu trả lời của người ấy trước.',
        link: _question,
      ),
      _S(
        'Put phones in another room for one conversation.',
        'Để điện thoại ở phòng khác trong một cuộc trò chuyện.',
      ),
      _S(
        'Ask what is on their mind this week.',
        'Hỏi tuần này người ấy đang bận lòng điều gì.',
      ),
      _S(
        'Ask how you can support them, then simply say thank you.',
        'Hỏi bạn có thể hỗ trợ thế nào, rồi chỉ cần nói cảm ơn.',
      ),
      _S(
        'Share one thing you learned about them this week.',
        'Chia sẻ một điều bạn mới hiểu thêm về người ấy trong tuần này.',
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'unplugged-7',
    type: ChallengeType.challenge,
    titleEn: 'Seven unplugged evenings',
    titleVi: 'Bảy buổi tối không màn hình',
    summaryEn: 'Thirty phone-free minutes together each evening.',
    summaryVi: 'Mỗi tối ba mươi phút bên nhau không điện thoại.',
    steps: [
      _S(
        'Pick a phone basket and a time to start.',
        'Chọn một chỗ để điện thoại và giờ bắt đầu.',
      ),
      _S('Cook or snack together.', 'Cùng nấu ăn hoặc ăn vặt.'),
      _S(
        'Take a short walk around the block.',
        'Đi bộ một vòng quanh khu nhà.',
      ),
      _S(
        'Play a card game or a board game.',
        'Chơi một ván bài hoặc trò chơi bàn cờ.',
      ),
      _S(
        'Read side by side and share one line you liked.',
        'Ngồi cạnh nhau đọc sách và chia sẻ một câu bạn thích.',
      ),
      _S('Look through old photos together.', 'Cùng xem lại ảnh cũ.'),
      _S(
        'Decide which evening habit you want to keep.',
        'Chọn thói quen buổi tối nào hai bạn muốn giữ lại.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'appreciation-7',
    type: ChallengeType.challenge,
    titleEn: 'A week of specific compliments',
    titleVi: 'Một tuần khen thật cụ thể',
    summaryEn: 'Notice something real and name it out loud.',
    summaryVi: 'Để ý một điều có thật và nói thành lời.',
    steps: [
      _S(
        'Compliment something they did, not how they look.',
        'Khen một việc người ấy đã làm, không phải ngoại hình.',
      ),
      _S(
        'Tell them a skill of theirs you admire.',
        'Nói cho người ấy biết một kỹ năng của họ mà bạn ngưỡng mộ.',
      ),
      _S(
        'Name a habit of theirs that makes your days better.',
        'Kể một thói quen của người ấy làm ngày của bạn tốt hơn.',
      ),
      _S(
        'Praise them in front of a friend or family member.',
        'Khen người ấy trước mặt bạn bè hoặc người thân.',
      ),
      _S(
        'Write one compliment in a note or a message.',
        'Viết một lời khen vào mẩu giấy hoặc tin nhắn.',
      ),
      _S(
        'Tell them how they have grown since you met.',
        'Nói người ấy đã trưởng thành ra sao kể từ khi hai bạn quen nhau.',
      ),
      _S(
        'Ask which compliment they will remember.',
        'Hỏi người ấy sẽ nhớ lời khen nào nhất.',
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'memory-lane-7',
    type: ChallengeType.challenge,
    titleEn: 'A walk down memory lane',
    titleVi: 'Dạo bước về ngày xưa',
    summaryEn: 'Seven days of remembering how you got here.',
    summaryVi: 'Bảy ngày cùng nhớ lại hai bạn đã đi đến đây thế nào.',
    steps: [
      _S(
        'Tell each other your first impression of the other.',
        'Kể cho nhau nghe ấn tượng đầu tiên về đối phương.',
      ),
      _S(
        'Find the oldest photo you have together.',
        'Tìm tấm ảnh chung cũ nhất của hai bạn.',
      ),
      _S(
        'Write about your first date in the journal.',
        'Viết về buổi hẹn đầu tiên vào nhật ký.',
        link: _journal,
      ),
      _S(
        'Name a song that reminds you of the early days.',
        'Kể tên một bài hát gợi nhớ những ngày đầu.',
      ),
      _S(
        'Recall a time you laughed until you cried.',
        'Nhớ lại một lần hai bạn cười chảy nước mắt.',
      ),
      _S(
        'Share a moment when you knew this was special.',
        'Chia sẻ khoảnh khắc bạn biết mối quan hệ này thật đặc biệt.',
      ),
      _S(
        'Save one memory from this week as a journal entry.',
        'Lưu một kỷ niệm của tuần này thành một trang nhật ký.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'move-together-7',
    type: ChallengeType.challenge,
    titleEn: 'Move together for a week',
    titleVi: 'Một tuần cùng vận động',
    summaryEn: 'Gentle movement, at your own pace.',
    summaryVi: 'Vận động nhẹ nhàng, theo nhịp của riêng hai bạn.',
    steps: [
      _S('Stretch together for ten minutes.', 'Cùng giãn cơ mười phút.'),
      _S(
        'Take a walk and pick a new route.',
        'Đi bộ và thử một con đường mới.',
      ),
      _S(
        'Dance to two songs in the kitchen.',
        'Nhảy theo hai bài hát ngay trong bếp.',
      ),
      _S(
        'Try a short beginner yoga or workout video.',
        'Thử một video yoga hoặc tập luyện ngắn cho người mới.',
      ),
      _S(
        'Ride bikes or walk somewhere instead of driving.',
        'Đạp xe hoặc đi bộ thay vì đi xe máy.',
      ),
      _S(
        'Rest day: stretch slowly before bed.',
        'Ngày nghỉ: giãn cơ chậm rãi trước khi ngủ.',
      ),
      _S(
        'Plan one active date for next month.',
        'Lên kế hoạch một buổi hẹn vận động cho tháng sau.',
        link: _calendar,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'distance-7',
    type: ChallengeType.challenge,
    titleEn: 'Close from afar',
    titleVi: 'Gần nhau dù xa',
    summaryEn: 'A week of small rituals for days spent apart.',
    summaryVi: 'Một tuần với những thói quen nhỏ cho những ngày xa nhau.',
    steps: [
      _S(
        'Send a photo of the view from where you are.',
        'Gửi một tấm ảnh khung cảnh nơi bạn đang ở.',
      ),
      _S(
        'Have a call while you both eat the same meal.',
        'Gọi cho nhau trong lúc cả hai cùng ăn một món.',
      ),
      _S(
        'Answer today’s question and talk about it on a call.',
        'Trả lời câu hỏi hôm nay rồi gọi điện bàn về nó.',
        link: _question,
      ),
      _S(
        'Watch the same short video and share reactions.',
        'Cùng xem một video ngắn rồi kể cảm nhận cho nhau.',
      ),
      _S(
        'Send a voice message instead of a text.',
        'Gửi tin nhắn thoại thay vì tin nhắn chữ.',
      ),
      _S(
        'Pick a date for your next visit.',
        'Chọn ngày cho lần gặp tiếp theo.',
        link: _calendar,
      ),
      _S(
        'Say good night on a call at the same time.',
        'Gọi cho nhau để chúc ngủ ngon cùng một giờ.',
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'questions-14',
    type: ChallengeType.challenge,
    titleEn: '14 days of questions',
    titleVi: '14 ngày hỏi han',
    summaryEn: 'Two weeks of talking a little deeper.',
    summaryVi: 'Hai tuần trò chuyện sâu hơn một chút.',
    steps: [
      _S(
        'Answer today’s question together.',
        'Cùng trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'What made you smile this week?',
        'Tuần này điều gì làm bạn mỉm cười?',
      ),
      _S(
        'Which childhood memory do you return to most?',
        'Kỷ niệm tuổi thơ nào bạn hay nghĩ đến nhất?',
      ),
      _S(
        'What is a small dream you have never said out loud?',
        'Một ước mơ nhỏ bạn chưa từng nói ra là gì?',
      ),
      _S(
        'Answer today’s question together.',
        'Cùng trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'What does a perfect lazy Sunday look like?',
        'Một ngày Chủ nhật lười biếng hoàn hảo trông thế nào?',
      ),
      _S(
        'When do you feel most like yourself?',
        'Khi nào bạn thấy mình là chính mình nhất?',
      ),
      _S(
        'What is something you want to learn this year?',
        'Năm nay bạn muốn học thêm điều gì?',
      ),
      _S(
        'Answer today’s question together.',
        'Cùng trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'What tradition would you like us to start?',
        'Bạn muốn hai ta bắt đầu truyền thống nào?',
      ),
      _S(
        'What helps you most after a hard day?',
        'Sau một ngày mệt mỏi, điều gì giúp bạn nhiều nhất?',
      ),
      _S(
        'Which place would you love to see together?',
        'Bạn muốn cùng nhau đến nơi nào nhất?',
      ),
      _S(
        'Answer today’s question together.',
        'Cùng trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'Which answer from these two weeks surprised you?',
        'Câu trả lời nào trong hai tuần qua khiến bạn bất ngờ?',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'rituals-14',
    type: ChallengeType.challenge,
    titleEn: 'Two weeks of tiny rituals',
    titleVi: 'Hai tuần nghi thức nhỏ',
    summaryEn: 'Try small habits and keep the ones that fit.',
    summaryVi: 'Thử những thói quen nhỏ và giữ lại cái hợp với hai bạn.',
    steps: [
      _S(
        'Say good morning before checking your phone.',
        'Chào buổi sáng trước khi xem điện thoại.',
      ),
      _S(
        'Kiss or hug for six seconds when you meet after work.',
        'Ôm hoặc hôn sáu giây khi gặp lại nhau sau giờ làm.',
      ),
      _S(
        'Share one high and one low from the day.',
        'Kể một điều vui và một điều buồn trong ngày.',
      ),
      _S(
        'Make a shared playlist for slow evenings.',
        'Tạo một danh sách nhạc chung cho những buổi tối thong thả.',
      ),
      _S(
        'Do a daily check-in and read each other’s mood.',
        'Check-in hằng ngày và xem tâm trạng của nhau.',
      ),
      _S(
        'Eat one meal at the table without screens.',
        'Ăn một bữa tại bàn, không màn hình.',
      ),
      _S(
        'Write a two-line note about the week.',
        'Viết hai dòng ghi chú về tuần vừa qua.',
        link: _journal,
      ),
      _S(
        'Make each other’s coffee or tea in the morning.',
        'Pha cà phê hoặc trà cho nhau vào buổi sáng.',
      ),
      _S('Take an after-dinner walk.', 'Đi dạo sau bữa tối.'),
      _S(
        'Say one thing you appreciate before sleeping.',
        'Nói một điều bạn trân trọng trước khi ngủ.',
      ),
      _S(
        'Plan a weekly date night slot.',
        'Chọn một tối cố định trong tuần để hẹn hò.',
        link: _calendar,
      ),
      _S(
        'Tidy one small corner of home together.',
        'Cùng dọn gọn một góc nhỏ trong nhà.',
      ),
      _S(
        'Send a midday photo of what you are doing.',
        'Gửi một tấm ảnh giữa ngày về việc bạn đang làm.',
      ),
      _S(
        'Choose the two rituals you want to keep.',
        'Chọn hai nghi thức hai bạn muốn giữ lại.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'dates-30',
    type: ChallengeType.challenge,
    titleEn: '30-day date challenge',
    titleVi: 'Thử thách 30 ngày hẹn hò',
    summaryEn: 'A small date a day, most of them free and at home.',
    summaryVi: 'Mỗi ngày một buổi hẹn nhỏ, phần lớn miễn phí và ở nhà.',
    steps: [
      _S('Cook a new recipe together.', 'Cùng nấu một món mới.'),
      _S(
        'Have a picnic on the floor of your living room.',
        'Bày một buổi dã ngoại ngay trên sàn phòng khách.',
      ),
      _S(
        'Watch the sunset somewhere nearby.',
        'Ngắm hoàng hôn ở một nơi gần nhà.',
      ),
      _S(
        'Build a blanket fort and watch a film inside.',
        'Dựng một chiếc lều chăn và xem phim bên trong.',
      ),
      _S(
        'Visit a café you have never tried.',
        'Ghé một quán cà phê hai bạn chưa từng đến.',
      ),
      _S(
        'Draw each other’s portrait in five minutes.',
        'Vẽ chân dung nhau trong năm phút.',
      ),
      _S('Go stargazing or cloud watching.', 'Ngắm sao hoặc ngắm mây.'),
      _S(
        'Recreate your first date as closely as you can.',
        'Tái hiện buổi hẹn đầu tiên giống nhất có thể.',
      ),
      _S(
        'Try a street food stall neither of you knows.',
        'Thử một quán ăn vỉa hè cả hai chưa biết.',
      ),
      _S(
        'Have a karaoke night at home.',
        'Tổ chức một tối hát karaoke tại nhà.',
      ),
      _S(
        'Write a letter to each other to open in a year.',
        'Viết cho nhau một lá thư để mở sau một năm.',
      ),
      _S(
        'Visit a park or garden and find your favourite tree.',
        'Đến công viên hoặc vườn hoa và tìm cái cây hai bạn thích nhất.',
      ),
      _S(
        'Bake something, even if it goes wrong.',
        'Cùng làm bánh, hỏng cũng không sao.',
      ),
      _S('Do a puzzle together.', 'Cùng ghép một bộ xếp hình.'),
      _S(
        'Plan a dream trip with a pretend budget.',
        'Lên kế hoạch cho một chuyến đi mơ ước với ngân sách tưởng tượng.',
      ),
      _S(
        'Take a photo walk and pick your best shot each.',
        'Đi dạo chụp ảnh và mỗi người chọn tấm đẹp nhất.',
      ),
      _S('Have breakfast for dinner.', 'Ăn bữa sáng vào giờ ăn tối.'),
      _S(
        'Visit a museum, gallery or bookshop.',
        'Ghé bảo tàng, phòng tranh hoặc hiệu sách.',
      ),
      _S(
        'Learn a short dance from a video.',
        'Tập một điệu nhảy ngắn theo video.',
      ),
      _S(
        'Make a time capsule of this month.',
        'Làm một hộp thời gian cho tháng này.',
      ),
      _S(
        'Ride a bus or boat route just for the view.',
        'Đi một tuyến xe buýt hoặc thuyền chỉ để ngắm cảnh.',
      ),
      _S(
        'Have a spa evening with face masks and music.',
        'Tối thư giãn với mặt nạ và nhạc nhẹ.',
      ),
      _S(
        'Cook a dish from one of your hometowns.',
        'Nấu một món đặc trưng quê của một trong hai bạn.',
      ),
      _S('Play a game from your childhood.', 'Chơi một trò chơi hồi nhỏ.'),
      _S(
        'Volunteer or do a kind deed together.',
        'Cùng đi tình nguyện hoặc làm một việc tốt.',
      ),
      _S(
        'Make a scrapbook page of your month.',
        'Làm một trang sổ lưu niệm về tháng này.',
        link: _journal,
      ),
      _S(
        'Watch a film the other person loves.',
        'Xem bộ phim mà người kia rất thích.',
      ),
      _S(
        'Have a slow morning with no plans until noon.',
        'Một buổi sáng thong thả, không kế hoạch gì đến trưa.',
      ),
      _S(
        'Book or plan a bigger date for next month.',
        'Đặt chỗ hoặc lên kế hoạch cho một buổi hẹn lớn hơn vào tháng sau.',
        link: _calendar,
      ),
      _S(
        'Choose your favourite date of the month and say why.',
        'Chọn buổi hẹn yêu thích nhất trong tháng và nói vì sao.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'connection-30',
    type: ChallengeType.challenge,
    titleEn: '30 days of little connections',
    titleVi: '30 ngày gắn kết nho nhỏ',
    summaryEn: 'Five minutes a day to feel a little closer.',
    summaryVi: 'Mỗi ngày năm phút để thấy gần nhau hơn một chút.',
    steps: [
      _S('Hold hands for a whole walk.', 'Nắm tay nhau suốt một quãng đi bộ.'),
      _S(
        'Tell them one thing you love about today.',
        'Kể cho người ấy một điều bạn thích trong ngày hôm nay.',
      ),
      _S(
        'Answer today’s question.',
        'Trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'Send a song that made you think of them.',
        'Gửi một bài hát khiến bạn nghĩ đến người ấy.',
      ),
      _S(
        'Ask about something they are looking forward to.',
        'Hỏi người ấy đang mong chờ điều gì.',
      ),
      _S(
        'Share a photo from your camera roll and its story.',
        'Chia sẻ một tấm ảnh trong máy và câu chuyện đằng sau.',
      ),
      _S(
        'Say thank you for something from this week.',
        'Cảm ơn người ấy vì một điều trong tuần này.',
      ),
      _S(
        'Make eye contact for one quiet minute.',
        'Nhìn vào mắt nhau trong một phút yên lặng.',
      ),
      _S('Do a daily check-in together.', 'Cùng check-in trong ngày.'),
      _S(
        'Tell them about a worry and just be heard.',
        'Kể cho người ấy một nỗi lo và chỉ cần được lắng nghe.',
      ),
      _S(
        'Write one line about your relationship today.',
        'Viết một dòng về mối quan hệ của hai bạn hôm nay.',
        link: _journal,
      ),
      _S(
        'Share a funny video or meme you know they will like.',
        'Gửi một video hay ảnh vui mà bạn biết người ấy sẽ thích.',
      ),
      _S(
        'Ask what made them feel loved recently.',
        'Hỏi gần đây điều gì khiến người ấy thấy được yêu thương.',
      ),
      _S(
        'Cook or order their comfort food.',
        'Nấu hoặc đặt món ăn quen thuộc người ấy thích.',
      ),
      _S(
        'Answer today’s question.',
        'Trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'Tell them one goal of yours for this year.',
        'Kể cho người ấy một mục tiêu của bạn trong năm nay.',
      ),
      _S(
        'Do something together you both used to love.',
        'Cùng làm một việc cả hai từng rất thích.',
      ),
      _S(
        'Leave a note in their bag or pocket.',
        'Để một mẩu giấy nhỏ trong túi của người ấy.',
      ),
      _S(
        'Talk about a place you want to go back to.',
        'Kể về một nơi bạn muốn quay lại.',
      ),
      _S(
        'Spend ten minutes just lying together and chatting.',
        'Dành mười phút nằm cạnh nhau trò chuyện.',
      ),
      _S(
        'Ask how their family or friends are doing.',
        'Hỏi thăm gia đình hoặc bạn bè của người ấy.',
      ),
      _S(
        'Share a small win from your day.',
        'Kể một thành công nhỏ trong ngày của bạn.',
      ),
      _S(
        'Answer today’s question.',
        'Trả lời câu hỏi hôm nay.',
        link: _question,
      ),
      _S(
        'Plan something to look forward to this weekend.',
        'Lên một kế hoạch nhỏ để mong chờ cuối tuần này.',
        link: _calendar,
      ),
      _S(
        'Tell them a quality of theirs you hope never changes.',
        'Nói với người ấy một nét tính cách bạn mong sẽ không bao giờ đổi.',
      ),
      _S(
        'Take a selfie together, even a silly one.',
        'Chụp chung một tấm ảnh, ngộ nghĩnh cũng được.',
      ),
      _S(
        'Ask what you could do to make tomorrow easier.',
        'Hỏi bạn có thể làm gì để ngày mai nhẹ nhàng hơn.',
      ),
      _S(
        'Share a memory from this month.',
        'Chia sẻ một kỷ niệm trong tháng này.',
        link: _journal,
      ),
      _S(
        'Say what you have enjoyed most about these weeks.',
        'Nói điều bạn thích nhất trong những tuần qua.',
      ),
      _S(
        'Choose one connection habit to keep going.',
        'Chọn một thói quen gắn kết để tiếp tục duy trì.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-our-story',
    type: ChallengeType.journey,
    titleEn: 'Our story so far',
    titleVi: 'Câu chuyện của hai ta',
    summaryEn: 'A guided look back at the chapters you have shared.',
    summaryVi: 'Cùng nhìn lại những chương đã đi qua bên nhau.',
    steps: [
      _S(
        'How did you meet? Each tell the story from your side.',
        'Hai bạn gặp nhau thế nào? Mỗi người kể lại theo góc nhìn của mình.',
      ),
      _S(
        'Which early moment made you want to know more about each other?',
        'Khoảnh khắc nào lúc đầu khiến bạn muốn hiểu thêm về người ấy?',
      ),
      _S(
        'Name a hard season you went through and what helped.',
        'Kể về một giai đoạn khó khăn hai bạn từng trải qua và điều gì đã giúp.',
      ),
      _S(
        'What are you proudest of building together?',
        'Bạn tự hào nhất về điều gì hai bạn đã cùng xây dựng?',
      ),
      _S(
        'Write the title of your next chapter in the journal.',
        'Viết tên chương tiếp theo của hai bạn vào nhật ký.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-dreams',
    type: ChallengeType.journey,
    titleEn: 'Dreaming together',
    titleVi: 'Cùng nhau mơ ước',
    summaryEn: 'Five prompts to talk about the life you are imagining.',
    summaryVi: 'Năm gợi ý để trò chuyện về cuộc sống hai bạn đang hình dung.',
    steps: [
      _S(
        'Describe an ordinary happy day five years from now.',
        'Tả một ngày bình thường mà hạnh phúc của năm năm nữa.',
      ),
      _S(
        'List three places you want to visit together.',
        'Liệt kê ba nơi hai bạn muốn cùng đến.',
      ),
      _S(
        'Share one personal dream and how the other can cheer it on.',
        'Chia sẻ một ước mơ riêng và cách người kia có thể cổ vũ.',
      ),
      _S(
        'Pick one dream and choose a first small step.',
        'Chọn một ước mơ và quyết định bước nhỏ đầu tiên.',
      ),
      _S(
        'Put that first step on the calendar.',
        'Đưa bước đầu tiên đó vào lịch.',
        link: _calendar,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-busy-seasons',
    type: ChallengeType.journey,
    titleEn: 'Staying close in busy seasons',
    titleVi: 'Gần nhau khi bận rộn',
    summaryEn: 'Plan ahead for weeks when time feels short.',
    summaryVi: 'Chuẩn bị trước cho những tuần ít thời gian.',
    steps: [
      _S(
        'What does a busy week usually look like for each of you?',
        'Một tuần bận rộn của mỗi người thường trông thế nào?',
      ),
      _S(
        'Name the signs that tell you the other is stretched thin.',
        'Kể những dấu hiệu cho thấy người kia đang quá tải.',
      ),
      _S(
        'Choose a five-minute ritual that still works on busy days.',
        'Chọn một nghi thức năm phút vẫn làm được vào ngày bận.',
      ),
      _S(
        'Agree on one thing you will each take off the other’s plate.',
        'Thống nhất mỗi người sẽ đỡ cho người kia một việc.',
      ),
      _S(
        'Write your plan down so you can find it later.',
        'Ghi lại kế hoạch để sau này dễ tìm lại.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-feeling-loved',
    type: ChallengeType.journey,
    titleEn: 'How we feel loved',
    titleVi: 'Cách mình thấy được yêu',
    summaryEn: 'Gentle reflections on giving and receiving care.',
    summaryVi: 'Những suy ngẫm nhẹ nhàng về cách trao và nhận yêu thương.',
    steps: [
      _S(
        'Recall a time you felt truly cared for. What happened?',
        'Nhớ lại một lần bạn thấy mình thật sự được quan tâm. Lúc đó đã xảy ra điều gì?',
      ),
      _S(
        'Which small gestures mean more to you than big ones?',
        'Những cử chỉ nhỏ nào có ý nghĩa với bạn hơn cả những điều lớn lao?',
      ),
      _S(
        'How do you usually show love, and how would you like to receive it?',
        'Bạn thường thể hiện yêu thương thế nào, và bạn muốn được nhận theo cách nào?',
      ),
      _S(
        'Answer today’s question with this in mind.',
        'Trả lời câu hỏi hôm nay với điều này trong đầu.',
        link: _question,
      ),
      _S(
        'Each choose one gesture to try for the other this week.',
        'Mỗi người chọn một cử chỉ để thử dành cho người kia trong tuần này.',
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-home',
    type: ChallengeType.journey,
    titleEn: 'Making a home together',
    titleVi: 'Cùng nhau vun một mái nhà',
    summaryEn: 'What home means to each of you, room by room.',
    summaryVi: 'Mái nhà có ý nghĩa gì với mỗi người, từng góc một.',
    steps: [
      _S(
        'What did home feel like when you were growing up?',
        'Hồi nhỏ, nhà với bạn mang cảm giác thế nào?',
      ),
      _S(
        'Which corner of your home do you love most and why?',
        'Bạn thích góc nào trong nhà nhất, vì sao?',
      ),
      _S(
        'Share one habit at home that helps you rest.',
        'Chia sẻ một thói quen ở nhà giúp bạn nghỉ ngơi.',
      ),
      _S(
        'Choose one small change that would make home cosier.',
        'Chọn một thay đổi nhỏ để ngôi nhà ấm cúng hơn.',
      ),
      _S(
        'Make that change and save a photo of it.',
        'Thực hiện thay đổi đó và lưu lại một tấm ảnh.',
        link: _journal,
      ),
    ],
  ),
  ChallengeTemplate(
    id: 'journey-roots',
    type: ChallengeType.journey,
    titleEn: 'Roots and traditions',
    titleVi: 'Cội nguồn và truyền thống',
    summaryEn: 'The families, holidays and habits that shaped you.',
    summaryVi: 'Gia đình, ngày lễ và thói quen đã làm nên mỗi người.',
    steps: [
      _S(
        'Tell a story about a grandparent or an elder you admire.',
        'Kể một câu chuyện về ông bà hoặc một người lớn bạn kính trọng.',
      ),
      _S(
        'Which holiday from childhood do you remember best?',
        'Ngày lễ nào thời thơ ấu bạn nhớ nhất?',
      ),
      _S(
        'Share a family dish and who taught it.',
        'Chia sẻ một món ăn gia đình và ai đã dạy bạn nấu.',
      ),
      _S(
        'Which traditions do you want to keep, and which to change?',
        'Truyền thống nào bạn muốn giữ, và điều gì bạn muốn đổi khác?',
      ),
      _S(
        'Plan your next shared holiday or family gathering.',
        'Lên kế hoạch cho dịp lễ hay buổi họp mặt gia đình tiếp theo.',
        link: _calendar,
      ),
    ],
  ),
];
