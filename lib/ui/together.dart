import 'package:material_ui/material_ui.dart';

import 'daily_question.dart';
import 'date_planner.dart';
import 'coupons.dart';
import 'design.dart';
import 'doodle.dart';
import 'fortune_cookie.dart';
import 'today_mood.dart';
import 'plans.dart';
import 'playlist.dart';
import 'post.dart';
import 'virtual_gifts.dart';
import 'voice.dart';
import 'challenges.dart';

class TogetherDirectory extends StatelessWidget {
  const TogetherDirectory({super.key});

  @override
  Widget build(BuildContext context) {
    // Three shelves: the little things for every day, planning, and gifts
    // and play. Profile and keepsakes live in Us.
    return const Frame(
      title: 'Together',
      localizeTitle: true,
      children: [
        Section('Every day', localize: true),
        FeatureGrid([
          (
            'Question of the day',
            Icons.chat_bubble_rounded,
            DailyQuestion(),
            CandyTone.lavender,
          ),
          ('Today’s mood', Icons.mood_rounded, MoodPage(), CandyTone.mint),
          ('Love Ping', Icons.favorite_rounded, LovePing(), CandyTone.rose),
        ]),
        Section('Plan together', localize: true),
        FeatureGrid([
          (
            'Date Planner',
            Icons.local_cafe_rounded,
            DatePlannerPage(),
            CandyTone.butter,
          ),
          ('Bucket list', Icons.flag_rounded, Goals(), CandyTone.rose),
        ]),
        Section('Gifts and play', localize: true),
        FeatureGrid([
          ('Love letters', Icons.mail_rounded, Letters(), CandyTone.rose),
          (
            'Love Coupons',
            Icons.local_activity_rounded,
            LoveCoupons(),
            CandyTone.butter,
          ),
          (
            'Virtual Gifts',
            Icons.redeem_rounded,
            VirtualGifts(),
            CandyTone.rose,
          ),
          (
            'Love Fortune Cookie',
            Icons.bakery_dining_rounded,
            LoveFortuneCookie(),
            CandyTone.butter,
          ),
          ('Love Doodle', Icons.draw_rounded, DoodleEditor(), CandyTone.sky),
          (
            'Voice of Love',
            Icons.mic_rounded,
            VoiceOfLovePage(),
            CandyTone.lavender,
          ),
          (
            'Couple Playlist',
            Icons.library_music_rounded,
            CouplePlaylists(),
            CandyTone.lavender,
          ),
          (
            'Challenges and Journeys',
            Icons.explore_outlined,
            Challenges(),
            CandyTone.mint,
          ),
        ]),
      ],
    );
  }
}
