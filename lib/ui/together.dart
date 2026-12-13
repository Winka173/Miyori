import 'package:material_ui/material_ui.dart';

import 'daily_question.dart';
import 'date_planner.dart';
import 'coupons.dart';
import 'thumb_kiss.dart';
import 'design.dart';
import 'doodle.dart';
import 'expenses.dart';
import 'fortune_cookie.dart';
import 'journal.dart';
import 'plans.dart';
import 'playlist.dart';
import 'post.dart';
import 'shared_notes.dart';
import 'virtual_gifts.dart';
import 'voice.dart';
import 'challenges.dart';
import 'wishlist.dart';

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
          ('Daily check-in', Icons.spa_rounded, Checkins(), CandyTone.mint),
          ('Love Ping', Icons.favorite_rounded, LovePing(), CandyTone.rose),
          (
            'Thumb kiss',
            Icons.touch_app_rounded,
            ThumbKissPage(),
            CandyTone.rose,
          ),
        ]),
        Section('Plan together', localize: true),
        FeatureGrid([
          (
            'Date Planner',
            Icons.local_cafe_rounded,
            DatePlannerPage(),
            CandyTone.butter,
          ),
          ('Calendar', Icons.event_rounded, CalendarView(), CandyTone.sky),
          ('Bucket list', Icons.flag_rounded, Goals(), CandyTone.rose),
          (
            'Love Wishlist',
            Icons.card_giftcard_rounded,
            WishlistView(),
            CandyTone.primary,
          ),
          (
            'Couple Expenses',
            Icons.receipt_long_rounded,
            CoupleExpenses(),
            CandyTone.butter,
          ),
          (
            'Shared notes',
            Icons.sticky_note_2_rounded,
            SharedNotes(),
            CandyTone.mint,
          ),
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
