import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:in_app_review/in_app_review.dart';

import 'storage.dart';

/// Asks for a store rating with the store's own sheet (Google Play, the App
/// Store, the Microsoft Store) right after something good: today's question
/// answered, a memory or a diary page kept. Never from a button, never on the
/// first day, never often, never for a reward, and with no question of our
/// own before it. The store decides whether the sheet shows.
abstract final class ReviewPrompt {
  /// Good moments, and days since the first one, before the first ask.
  static const minMoments = 3, minDays = 2;

  /// Days between two asks; fewer when the Microsoft Store was out of reach.
  static const gapDays = 120, offlineDays = 7;

  /// The device's own count in the vault; it is not part of a backup.
  static const key = 'reviewPrompt';
  static const _store = MethodChannel('miyori/store');
  static bool _busy = false;

  static bool due({
    required DateTime now,
    required DateTime first,
    required int moments,
    DateTime? lastAsk,
  }) =>
      moments >= minMoments &&
      now.difference(first).inDays >= minDays &&
      (lastAsk == null || now.difference(lastAsk).inDays >= gapDays);

  /// Records one good moment and asks when [due]. Safe to call without
  /// awaiting; it never throws.
  static Future<void> moment(Vault vault, {DateTime? now}) async {
    final windows = defaultTargetPlatform == TargetPlatform.windows;
    if (kIsWeb ||
        _busy ||
        !(windows ||
            defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      return;
    }
    _busy = true;
    try {
      final at = now ?? DateTime.now();
      final saved = await vault.setting<Map<String, dynamic>>(key, {});
      final first = DateTime.tryParse('${saved['first']}') ?? at;
      final last = DateTime.tryParse('${saved['last']}');
      final moments = (saved['count'] as int? ?? 0) + 1;
      final ask = due(now: at, first: first, moments: moments, lastAsk: last);
      Future<void> keep(DateTime? asked) => vault.commit(
        settings: {
          key: {
            'first': first.toIso8601String(),
            'count': moments,
            'last': ?asked?.toIso8601String(),
          },
        },
      );
      // Counted as asked even if the store holds the sheet back.
      await keep(ask ? at : last);
      if (!ask) return;
      if (windows) {
        if (await _store.invokeMethod<String>('review') == 'offline') {
          await keep(at.subtract(const Duration(days: gapDays - offlineDays)));
        }
        return;
      }
      final review = InAppReview.instance;
      if (await review.isAvailable()) await review.requestReview();
    } on Object {
      // A rating prompt is never worth an error.
    } finally {
      _busy = false;
    }
  }
}
