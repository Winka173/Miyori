import 'cloud_account.dart';
import 'cloud_love.dart' show LovePingRecord;
import 'domain.dart';
import 'widget_snapshot.dart';

/// Collects the paired cloud state a home screen widget may show (V3 §13).
/// Returns null outside a paired cloud space so the snapshot falls back to
/// local data. Every value is already on this device; nothing is fetched.
CloudWidgetFeed? cloudWidgetFeed(CloudAccount? account) {
  final plans = account?.plans;
  if (account == null || plans == null || plans.closed) return null;
  final received = account.love.available
      ? account.love.recent
            .where((ping) => !ping.mine)
            .fold<LovePingRecord?>(
              null,
              (best, ping) => best == null || ping.instant.isAfter(best.instant)
                  ? ping
                  : best,
            )
      : null;
  final mine = account.distance.mine, partner = account.distance.partner;
  final shared = account.distance.available && mine != null && partner != null;
  final today = account.questions.available ? account.questions.today : null;
  return CloudWidgetFeed(
    synced: account.lastSync,
    partnerStatus: account.presence.ready
        ? account.presence.partner?.name
        : null,
    partnerPing: received?.signal.name,
    partnerPingAt: received?.instant,
    distanceKm: shared
        ? distanceKm(mine.lat, mine.lon, partner.lat, partner.lon)
        : null,
    distanceStale: shared && (mine.stale || partner.stale),
    questionDay: today?.date,
    questionAnswered: today?.mine != null,
    partnerAnswered: today?.partnerSubmitted == true,
  );
}
