import 'package:material_ui/material_ui.dart';

import 'daily_question.dart';
import 'date_planner.dart';
import 'coupons.dart';
import 'design.dart';
import 'doodle.dart';
import 'expenses.dart';
import 'firsts.dart';
import 'fortune_cookie.dart';
import 'journal.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'plans.dart';
import 'playlist.dart';
import 'post.dart';
import 'shared_notes.dart';
import 'strings.dart';
import 'virtual_gifts.dart';
import 'voice.dart';
import 'challenges.dart';
import 'relationship_book.dart';
import 'scrapbook.dart';
import 'wallpaper.dart';
import 'wrapped.dart';
import 'wishlist.dart';

class TogetherDirectory extends StatelessWidget {
  const TogetherDirectory({super.key});

  @override
  Widget build(BuildContext context) {
    return Frame(
      title: 'Together',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.lavender,
          stitched: true,
          padding: const EdgeInsets.all(22),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LocalizedText(
                      'Question of the day',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            color: CandyColors.of(
                              context,
                              tone: CandyTone.lavender,
                            ).onTone,
                          ),
                    ),
                    const SizedBox(height: 8),
                    const LocalizedText(
                      'Make a little time to listen to each other.',
                    ),
                    const SizedBox(height: Content.blockSpacing),
                    CandyButton(
                      compact: true,
                      icon: const Icon(Icons.chat_bubble_rounded),
                      label: const LocalizedText('Open today’s question'),
                      onPressed: () => page(context, const DailyQuestion()),
                    ),
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => page(context, const PartnerCare()),
                child: Tooltip(
                  message: context.miyoriLabel('Partner profile'),
                  child: const PartnerProfileAvatar(size: 78),
                ),
              ),
            ],
          ),
        ),
        const Section('Plan together', localize: true),
        const FeatureGrid([
          (
            'Date Planner',
            Icons.local_cafe_rounded,
            DatePlannerPage(),
            CandyTone.butter,
          ),
          ('Bucket list', Icons.flag_rounded, Goals(), CandyTone.rose),
          (
            'Love Wishlist',
            Icons.card_giftcard_rounded,
            WishlistView(),
            CandyTone.primary,
          ),
          (
            'Shared notes',
            Icons.sticky_note_2_rounded,
            SharedNotes(),
            CandyTone.mint,
          ),
          ('Calendar', Icons.event_rounded, CalendarView(), CandyTone.sky),
          (
            'Couple Expenses',
            Icons.receipt_long_rounded,
            CoupleExpenses(),
            CandyTone.butter,
          ),
          (
            'Challenges and Journeys',
            Icons.flag_outlined,
            Challenges(),
            CandyTone.mint,
          ),
        ]),
        const Section('Stay close', localize: true),
        const FeatureGrid([
          ('Daily check-in', Icons.spa_rounded, Checkins(), CandyTone.mint),
          ('Love Ping', Icons.favorite_rounded, LovePing(), CandyTone.rose),
          ('Love Doodle', Icons.draw_rounded, DoodleEditor(), CandyTone.sky),
          (
            'Photo Scrapbook',
            Icons.photo_album_rounded,
            ScrapbookLibrary(),
            CandyTone.butter,
          ),
          (
            'Couple Wallpapers',
            Icons.wallpaper_rounded,
            CoupleWallpapers(),
            CandyTone.sky,
          ),
          (
            'Voice of Love',
            Icons.mic_rounded,
            VoiceOfLovePage(),
            CandyTone.lavender,
          ),
          (
            'Love Wrapped',
            Icons.auto_awesome_rounded,
            LoveWrapped(),
            CandyTone.lavender,
          ),
          (
            'Relationship Book',
            Icons.auto_stories_rounded,
            RelationshipBookPage(),
            CandyTone.rose,
          ),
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
            'Love Languages and Profile',
            Icons.volunteer_activism_rounded,
            PartnerCare(),
            CandyTone.primary,
          ),
          (
            'Love Fortune Cookie',
            Icons.bakery_dining_rounded,
            LoveFortuneCookie(),
            CandyTone.butter,
          ),
          (
            'Couple Passport',
            Icons.local_post_office_rounded,
            CouplePassport(),
            CandyTone.sky,
          ),
          (
            'Our Firsts',
            Icons.collections_bookmark_rounded,
            OurFirsts(),
            CandyTone.lavender,
          ),
          (
            'Couple Playlist',
            Icons.library_music_rounded,
            CouplePlaylists(),
            CandyTone.lavender,
          ),
          ('Love letters', Icons.mail_rounded, Letters(), CandyTone.rose),
        ]),
      ],
    );
  }
}
